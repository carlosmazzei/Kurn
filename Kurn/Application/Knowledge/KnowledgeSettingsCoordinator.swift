import Foundation
import KurnCore
import KurnKnowledge
import Observation

/// Retains an explicitly confirmed batch beyond the Settings view lifetime.
/// Individual extraction jobs/checkpoints remain owned by the shared queue.
@MainActor @Observable
final class KnowledgeSettingsCoordinator {
    let compilation: KnowledgeCompilationCoordinator
    private(set) var progress: KnowledgeBackfillProgress?
    private(set) var progressControls: KnowledgeControls?
    private(set) var progressMeetingIDs: Set<UUID> = []
    private(set) var failed = false
    /// Item by item, what the last batch did (OF2): which meetings were written, left current, deferred or failed and why.
    /// Titles are for the screen only and never logged.
    private(set) var report: OperationBatchReport?
    private(set) var reportTitles: [UUID: String] = [:]
    nonisolated static let operationName = "knowledge_backfill"

    /// How the last batch ended, in the shared vocabulary; nil before any batch.
    var outcome: OperationOutcome? { report.map { $0.outcome() } }
    @ObservationIgnored private var task: Task<Void, Never>?
    private var settings: AppSettings { compilation.settings }

    init(compilation: KnowledgeCompilationCoordinator) { self.compilation = compilation }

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

    func start(_ plan: KnowledgeBackfillPlan) {
        guard task == nil else { return }
        failed = false
        progressControls = plan.controls
        progressMeetingIDs = plan.read.meetingIDs
        progress = KnowledgeBackfillProgress(total: plan.pending.count)
        report = OperationBatchReport(operation: Self.operationName, planned: plan.pending.map(\.id))
        reportTitles = Dictionary(plan.pending.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let scope = OperationScope.begin(Self.operationName)
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                // Counts only: which meeting failed is in its own `knowledge_compilation` run.
                let counts = self.progress.map { "total=\($0.total) completed=\($0.completed) deferred=\($0.deferred) failed=\($0.failed)" } ?? "total=0"
                OperationLogStore.note("Knowledge", "backfill finished \(counts)", run: scope.id.value)
                self.progress?.isRunning = false
                self.task = nil
            }
            do {
                guard !plan.requiresRebuild else { throw KnowledgeSettingsError.recompileRequired }
                for source in plan.pending {
                    try Task.checkCancellation()
                    guard self.settings.knowledgeEnabled, self.settings.knowledgeControls == plan.controls,
                          !plan.controls.isPaused else { throw KnowledgeSettingsError.stalePreview }
                    let fresh = try await self.read(meetingIDs: plan.read.meetingIDs)
                    guard plan.read.sameSources(as: fresh), self.settings.knowledgeEnabled,
                          self.settings.knowledgeControls == plan.controls else { throw KnowledgeSettingsError.stalePreview }
                    // Another approved compilation may have filled a gap since
                    // preview. Missing-only mode never rebuilds that output.
                    if !plan.rebuild, fresh.sources.first(where: { $0.id == source.id })?.isCurrent == true {
                        self.progress?.completed += 1
                        self.report?.record(.upToDate, for: source.id)
                        continue
                    }
                    let outcome = await self.compilation.compile(meetingID: source.id, trigger: .explicit,
                        rebuildGeneration: plan.rebuild ? plan.id : nil,
                        expectedSource: .init(fingerprint: source.fingerprint, policyRevisionKey: plan.read.policyRevisionKey))
                    let code = self.compilation.lastExplicitFailure.flatMap { $0.meetingID == source.id ? $0.code : nil }
                    switch outcome {
                    case .completed:
                        self.progress?.completed += 1
                        self.report?.record(.done, for: source.id)
                    case .deferred:
                        self.progress?.deferred += 1
                        self.report?.record(.skipped(code: code ?? "deferred"), for: source.id)
                    case .failed:
                        self.progress?.failed += 1
                        self.report?.record(.failed(code: code ?? "compilation_failed"), for: source.id)
                    }
                }
                if (self.progress?.failed ?? 0) > 0 { scope.fail(code: "items_failed", stage: "batch") } else { scope.succeed(stage: "batch") }
            } catch {
                self.failed = !(error is CancellationError)
                self.report?.stop(self.failed ? .failure(code: "backfill_changed_or_unavailable") : .cancelled)
                if self.failed {
                    scope.fail(code: "backfill_changed_or_unavailable", stage: "batch")
                } else {
                    scope.cancel(stage: "batch")
                }
            }
        }
    }

    func waitUntilIdle() async { await task?.value }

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

    private func read(meetingIDs: Set<UUID>) async throws -> KnowledgeBackfillRead {
        guard settings.knowledgeProvider?.kind == .appleOnDevice else { throw KnowledgeSettingsError.unavailable }
        let store = await compilation.jobQueue.writer()
        return try await store.backfillRead(meetingIDs: meetingIDs, model: settings.summaryModel(for: .appleOnDevice), authorization: { [weak self] in
            await self?.compilation.browserReadAuthorization(meetingIDs: meetingIDs)
                ?? KnowledgeSourceAuthorization(featureEnabled: false, meetingIDs: [], policies: [], sourceClassifications: [])
        })
    }
}
