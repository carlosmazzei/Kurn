import Foundation
import KurnCore
import KurnKnowledge
import Observation

/// Owns the confirmed Knowledge backfill (`KnowledgeBackfillBatch`) beyond the Settings view and the process: the
/// batch is stored, and its runner (`+Batch`) resumes it at launch, on returning to the foreground and in a background
/// window. Individual extraction jobs and their checkpoints remain owned by the shared queue.
@MainActor @Observable
final class KnowledgeSettingsCoordinator {
    let compilation: KnowledgeCompilationCoordinator
    /// The stored batch, running, paused or finished; nil before any batch or once dismissed.
    var batch: KnowledgeBackfillBatch?
    /// How long the batch spends on its meetings, for the time shown while it runs.
    var pace = KnowledgeBatchPace()
    /// Titles of the batch's meetings, for the screen only: never stored or logged. A relaunched batch looks them up again.
    var reportTitles: [UUID: String] = [:]
    /// The batch could not be read or saved: it is not advanced, and the person can cancel it.
    var batchStorageFailed = false

    /// The counts Settings → Knowledge leads with while a batch is active.
    var progress: KnowledgeBackfillProgress? {
        guard let batch else { return nil }
        let report = batch.report
        return KnowledgeBackfillProgress(total: batch.total, completed: report.doneCount + report.upToDateCount,
            deferred: report.skipped.count, failed: report.failures.count, isRunning: batch.isActive)
    }

    /// Item by item, what the batch did (OF2): which meetings were written, left current, deferred or failed and why.
    var report: OperationBatchReport? { batch?.report }
    /// The batch ended on a failure: the scope it was confirmed for changed, or Knowledge became unavailable.
    var failed: Bool { if case .failure? = batch?.report.stop { true } else { false } }
    @ObservationIgnored var task: Task<Void, Never>?
    @ObservationIgnored let storage: KnowledgeBackfillBatchStorage
    /// Posts the "finished" notification; nil (tests, previews) posts nothing.
    @ObservationIgnored let alerts: (any KnowledgeBatchAlertPosting)?
    @ObservationIgnored var loaded = false
    /// The latest save; the next one waits for it.
    @ObservationIgnored var saveTask: Task<Bool, Never>?
    var settings: AppSettings { compilation.settings }

    init(compilation: KnowledgeCompilationCoordinator, storage: KnowledgeBackfillBatchStorage? = nil,
         alerts: (any KnowledgeBatchAlertPosting)? = nil) {
        self.compilation = compilation
        self.storage = storage ?? .store(compilation.jobQueue.storeHost)
        self.alerts = alerts
    }

    /// On-device needs the model; a cloud provider needs its key and the automatic grant (CLAUDE.md, "Cloud consent").
    var canCompile: Bool {
        guard let provider = settings.knowledgeProvider else { return false }
        return settings.allowsCloud(provider, for: .automatic) && ProviderFactory.liveUsability(provider)
    }

    func preview(meetingIDs: Set<UUID>, rebuild: Bool) async throws -> KnowledgeBackfillPlan {
        guard settings.knowledgeEnabled, let controls = settings.knowledgeControls, let provider = settings.knowledgeProvider,
              settings.allowsCloud(provider, for: .automatic) else { throw KnowledgeSettingsError.unavailable }
        let read = try await read(meetingIDs: meetingIDs)
        guard settings.knowledgeControls == controls, settings.knowledgeEnabled else { throw KnowledgeSettingsError.stalePreview }
        return KnowledgeBackfillPlan(id: UUID(), controls: controls, read: read, rebuild: rebuild)
    }

    func coverage(meetingIDs: Set<UUID>) async throws -> KnowledgeScopedMaintenanceReport {
        let store = await compilation.jobQueue.writer()
        return try await store.maintenanceReport(meetingIDs: meetingIDs, scope: "workspace", authorization: { [weak self] in
            await self?.compilation.browserReadAuthorization(meetingIDs: meetingIDs)
                ?? KnowledgeSourceAuthorization(featureEnabled: false, meetingIDs: [], policies: [], sourceClassifications: [])
        })
    }

    func rebuildPages(meetingIDs: Set<UUID>) async throws {
        let store = await compilation.jobQueue.writer()
        let authorization: @Sendable () async -> KnowledgeSourceAuthorization = { [weak self] in
            await self?.compilation.browserReadAuthorization(meetingIDs: meetingIDs)
                ?? KnowledgeSourceAuthorization(featureEnabled: false, meetingIDs: [], policies: [], sourceClassifications: [])
        }
        let snapshot = try await store.wikiProjectionSnapshot(meetingIDs: meetingIDs, scope: "workspace", authorization: authorization)
        let classifications = try await store.browserRead(meetingIDs: meetingIDs, authorization: authorization).sourceClassifications
        let narratives = await pageNarratives(snapshot.wiki, classifications: classifications)
        let previous = await store.storedCommunityNarratives(meetingIDs: meetingIDs, scope: "workspace", authorization: authorization)
        let communities = await communityNarratives(snapshot.wiki, previous: previous, classifications: classifications)
        _ = try await store.publishWikiProjection(snapshot, narratives: narratives, communityNarratives: communities,
                                                  authorization: authorization)
    }

    /// Communities that get a generated overview per rebuild, the ones with the most claims first.
    static let communityNarrativeLimit = 12
    /// A pair of identities is not a theme worth a model call.
    static let communityNarrativeMinimumMembers = 3

    /// Cost scales with the change: narratives still current for their community are kept, and only a new or changed one
    /// (or one that lost a cited claim) is generated, up to the limit. Without a usable model, what is current is kept.
    /// Best effort like the page narratives: a community whose generation fails or cites none of its claims has none.
    private func communityNarratives(_ wiki: KnowledgeWikiSnapshot, previous: [KnowledgeCommunityNarrative.Narrative],
                                     classifications: [KnowledgeClassification]) async -> [KnowledgeCommunityNarrative.Narrative] {
        guard let pages = try? KnowledgeWikiProjector.project(wiki), let partition = try? KnowledgeCommunities.detect(pages: pages) else {
            return []
        }
        let plan = KnowledgeCommunityNarrative.plan(stored: previous, partition: partition)
        guard compilation.narrativeModel(classifications: classifications) != nil else { return plan.keep }
        let due = plan.regenerate.filter { $0.members.count >= Self.communityNarrativeMinimumMembers }
            .sorted { $0.claimIDs.count != $1.claimIDs.count ? $0.claimIDs.count > $1.claimIDs.count : $0.memberHash < $1.memberHash }
        var narratives = plan.keep
        for community in due.prefix(Self.communityNarrativeLimit) {
            guard !Task.isCancelled else { break }
            // The provider, its consent and the policy are evaluated again before every request, so a grant withdrawn
            // while a rebuild runs stops what is sent from then on.
            guard let request = KnowledgeCommunityNarrative.request(for: community, pages: pages),
                  let text = await generate(system: KnowledgeCommunityNarrative.systemPrompt, prompt: request.userPrompt,
                                            classifications: classifications),
                  let narrative = KnowledgeCommunityNarrative.parse(text, memberHash: community.memberHash, references: request.references)
            else { continue }
            narratives.append(narrative)
        }
        return narratives
    }

    /// Pages that get a generated narrative per rebuild, the ones with the most claims first.
    static let narrativePageLimit = 24

    /// Best effort: a page whose generation fails or cites none of its claims keeps its claims alone.
    private func pageNarratives(_ wiki: KnowledgeWikiSnapshot, classifications: [KnowledgeClassification]) async -> [KnowledgeWikiNarrative] {
        guard compilation.narrativeModel(classifications: classifications) != nil,
              let pages = try? KnowledgeWikiProjector.project(wiki) else { return [] }
        let ranked = pages.sorted { $0.sections.flatMap(\.entries).count > $1.sections.flatMap(\.entries).count }
        var narratives: [KnowledgeWikiNarrative] = []
        for page in ranked.prefix(Self.narrativePageLimit) {
            guard !Task.isCancelled else { break }
            guard let request = KnowledgeNarrativePrompt.request(page),
                  let text = await generate(system: KnowledgeNarrativePrompt.systemPrompt, prompt: request.userPrompt,
                                            classifications: classifications),
                  let narrative = KnowledgeNarrativePrompt.parse(text, entityID: page.entity.id, references: request.references) else { continue }
            narratives.append(narrative)
        }
        return narratives
    }

    /// One narrative request. The provider, its consent and the policy are evaluated before the work waits for the
    /// scheduler and again once it is admitted, since a held request can wait long enough for a grant to be withdrawn;
    /// a request that is no longer allowed sends nothing. Nil on any failure: generation is best effort.
    private func generate(system: String, prompt: String, classifications: [KnowledgeClassification]) async -> String? {
        guard let llm = compilation.narrativeModel(classifications: classifications) else { return nil }
        return try? await withResourceReservation(.knowledgeGeneration(onDevice: llm.provider.kind == .appleOnDevice), {
            guard let live = compilation.narrativeModel(classifications: classifications), live.provider == llm.provider else {
                throw CancellationError()
            }
            return try await live.chat(systemPrompt: system, messages: [ChatMessage(role: .user, content: prompt)])
        })
    }

    func read(meetingIDs: Set<UUID>) async throws -> KnowledgeBackfillRead {
        guard let provider = settings.knowledgeProvider else { throw KnowledgeSettingsError.unavailable }
        let store = await compilation.jobQueue.writer()
        return try await store.backfillRead(meetingIDs: meetingIDs, provider: provider, model: settings.knowledgeModel(for: provider),
                                            authorization: { [weak self] in
            await self?.compilation.browserReadAuthorization(meetingIDs: meetingIDs)
                ?? KnowledgeSourceAuthorization(featureEnabled: false, meetingIDs: [], policies: [], sourceClassifications: [])
        })
    }
}
