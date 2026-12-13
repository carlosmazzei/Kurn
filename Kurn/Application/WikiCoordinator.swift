//
//  WikiCoordinator.swift
//  Kurn
//
//  Observable facade and article producer for the durable KnowledgeJobQueue.
//  Single, automatic and bulk requests share admission, resource reservations,
//  checkpoint/retry semantics and recording/scene lifecycle handling. Existing
//  wiki consent stays independent of the disabled-by-default canonical engine.
//  Reads and article publication use the UI context; job persistence uses the
//  queue's one writer. Recovery recognizes a saved article before any paid retry.
//

import Foundation
import CryptoKit
import KurnCore
import Observation
import SwiftData

@MainActor
@Observable
final class WikiCoordinator {
    /// How one `generate` call ended (OF0). `skipped` used to cover four different
    /// things; the closed cases say whether nothing was needed, nothing was
    /// eligible, the queue held the work, or it failed.
    enum GenerationOutcome: Equatable {
        case generated
        /// The article already matches its transcript and generator.
        case upToDate
        case notEligible(OperationSkipReason)
        /// The queue holds the work for a closed reason (`KnowledgeJobDeferred.Reason`).
        case deferred(code: String)
        case failed(code: String)

        /// The enrichment line's result for this outcome (OF2.3).
        var postTranscriptionResult: PostTranscriptionResult {
            switch self {
            case .generated: .done
            case .upToDate: .upToDate
            case .notEligible(let reason): .skipped(code: reason.code)
            case .deferred(let code): .skipped(code: code)
            case .failed(let code): .failed(code: code)
            }
        }

        var isFailure: Bool {
            if case .failed = self { return true }
            return false
        }

        /// The person-facing result, for the presentation layer.
        func operationOutcome(operation: String, operationID: OperationID? = nil, at date: Date = Date()) -> OperationOutcome {
            switch self {
            case .generated: OperationOutcome(operation: operation, state: .succeeded, operationID: operationID, finishedAt: date)
            case .upToDate: OperationOutcome(operation: operation, state: .upToDate, operationID: operationID, finishedAt: date)
            case .notEligible(let reason):
                OperationOutcome.skipped(operation, reason: reason, operationID: operationID, finishedAt: date)
            case .deferred(let code): OperationOutcome(operation: operation, state: .skipped(code: code), operationID: operationID, finishedAt: date)
            case .failed(let code): OperationOutcome(operation: operation, state: .failed(code: code), operationID: operationID, finishedAt: date)
            }
        }
    }

    /// Operation name shared by the log scope and the outcome shown for it.
    nonisolated static let operationName = "wiki_generation"

    /// Which bulk operation `bulkOperation` is currently tracking, so the
    /// Settings screen can label its progress correctly — the two differ only
    /// in which meetings are selected and whether an up-to-date article is
    /// force-regenerated, but the UI needs to say which one is running.
    enum BulkOperationKind: Equatable {
        case missingOnly
        case rebuildAll
    }

    let jobQueue: KnowledgeJobQueue
    private var clearedGeneration = ""
    private let modelContext: ModelContext
    private let wikiService: WikiService
    private let isProviderUsable: ProviderFactory.UsabilityCheck
    private let providerCircuitBreaker: ProviderCircuitBreaker

    /// App-wide settings, injected at construction; the coordinator respects
    /// the `wikiEnabled` toggle and reads the configured provider/model without
    /// threading settings through callers. `nil` (tests) reads as the feature
    /// being off.
    let appSettings: AppSettings?

    /// Meetings whose article is being generated, so the UI can reflect progress
    /// and repeat requests for the same meeting coalesce instead of racing.
    private(set) var generatingMeetingIDs: Set<UUID> = []

    /// Most recent failure from an *explicit* run (a per-meeting menu tap, a
    /// bulk Settings run), for a view to surface via `.errorAlert`. Never set
    /// by an automatic background failure — see `generate`'s catch block.
    var lastError: AppError?
    /// Meeting an explicit `lastError` belongs to, so a tab only shows its own
    /// failure. Cleared when a new explicit attempt starts.
    private(set) var lastErrorMeetingID: UUID?

    private func recordExplicitError(_ error: AppError, meetingID: UUID) {
        lastError = error
        lastErrorMeetingID = meetingID
    }
    /// The latest outcome per meeting: running (with its step) while the article
    /// is written, then how it ended. Only an explicit run, or an automatic one
    /// that wrote a page or failed, publishes one; a silent skip never does.
    private(set) var outcomes: [UUID: OperationOutcome] = [:]

    /// Forgets a finished outcome once the person has seen it.
    func dismissOutcome(for meetingID: UUID) {
        guard let outcome = outcomes[meetingID], !outcome.isRunning else { return }
        outcomes[meetingID] = nil
    }

    private func publishRunning(_ meetingID: UUID, step: String, completed: Int? = nil, total: Int? = nil) {
        outcomes[meetingID] = OperationOutcome(operation: Self.operationName,
            state: .running(step: step, completed: completed, total: total))
    }

    private func publish(_ outcome: GenerationOutcome, meetingID: UUID, trigger: ProviderAutomationTrigger) {
        if case .notEligible(.alreadyRunning) = outcome { return }
        switch outcome {
        case .generated, .failed: break
        default: guard trigger == .explicit else { return }
        }
        outcomes[meetingID] = outcome.operationOutcome(operation: Self.operationName)
    }

    /// True while a backfill sweep is running, so it never overlaps itself.
    private(set) var isBackfilling = false

    /// Progress of an explicit, user-triggered bulk run (Settings → Wiki),
    /// as (kind, meetings completed so far, meetings selected for this run).
    /// `nil` when no bulk run is in flight. Unlike `isBackfilling`, this is
    /// read directly by the Settings view to show real "N of M" progress
    /// instead of a plain spinner.
    private(set) var bulkOperation: (kind: BulkOperationKind, completed: Int, total: Int)?

    /// What the last bulk run did, item by item, kept until dismissed so it
    /// outlives the Settings screen that started it. Titles are shown on screen
    /// only; they never reach a log.
    struct BulkRun: Equatable {
        let kind: BulkOperationKind
        let force: Bool
        let report: OperationBatchReport
        let titles: [UUID: String]
        let finishedAt: Date
    }

    private(set) var lastBulkRun: BulkRun?
    nonisolated static let bulkOperationName = "wiki_bulk"

    /// Meetings generated per foreground backfill, bounding the number of paid
    /// LLM calls per activation. The rest are picked up on later activations.
    static let backfillBatchLimit = 5

    /// Bump the suffix to force every article to regenerate when the generation
    /// prompt/format changes.
    private static let promptVersion = "wiki-v1"

    /// `wikiService` and `isProviderUsable` are the LLM call and the
    /// Keychain/on-device check; tests replace both so a run needs neither a
    /// key nor a network.
    init(
        modelContext: ModelContext,
        appSettings: AppSettings? = nil,
        providerCircuitBreaker: ProviderCircuitBreaker = .shared,
        wikiService: WikiService = WikiService(),
        isProviderUsable: @escaping ProviderFactory.UsabilityCheck = ProviderFactory.liveUsability,
        jobQueue: KnowledgeJobQueue? = nil
    ) {
        self.modelContext = modelContext
        self.appSettings = appSettings
        self.providerCircuitBreaker = providerCircuitBreaker
        self.wikiService = wikiService
        self.isProviderUsable = isProviderUsable
        let queue = jobQueue ?? KnowledgeJobQueue(container: modelContext.container)
        self.jobQueue = queue
        queue.register(kind: .meetingArticle, recovery: { [weak self] work in
            try self?.hasCommitted(work) ?? false
        }, handler: { [weak self] handle in
            guard let self else { throw CancellationError() }
            try await self.performQueued(handle)
        })
    }

    // MARK: - Single meeting

    /// Build (or rebuild) `meeting`'s wiki article. Skips the LLM call when the
    /// transcript and generator both match the existing article, so a redundant
    /// trigger is cheap. Best-effort: an offline/no-key/transient failure leaves
    /// any existing article in place and is retried on a later pass.
    @discardableResult
    func generate(
        _ meeting: Meeting,
        trigger: ProviderAutomationTrigger = .automatic,
        force: Bool = false,
        localOnly: Bool = false
    ) async -> GenerationOutcome {
        let outcome = await performGenerate(meeting, trigger: trigger, force: force, localOnly: localOnly)
        publish(outcome, meetingID: meeting.id, trigger: trigger)
        return outcome
    }

    private func performGenerate(
        _ meeting: Meeting, trigger: ProviderAutomationTrigger, force: Bool, localOnly: Bool
    ) async -> GenerationOutcome {
        let meetingID = meeting.id
        if trigger == .explicit { lastError = nil; lastErrorMeetingID = nil }
        guard !generatingMeetingIDs.contains(meetingID) else { return .notEligible(.alreadyRunning) }
        guard let settings = appSettings, settings.wikiEnabled || trigger == .explicit else { return .notEligible(.featureOff) }
        let provider = settings.wikiGenerationProvider
        guard !localOnly || provider.kind == .appleOnDevice else { return .notEligible(.localOnlyMismatch) }
        guard settings.allowsCloudSend(to: provider, trigger: trigger) else {
            if trigger == .explicit { recordExplicitError(.wikiGenerationDeferred(reason: "cloud_review_required"), meetingID: meetingID) }
            return .notEligible(.cloudReviewRequired)
        }
        let model = settings.wikiGenerationModel
        let generator = Self.generatorIdentifier(provider: provider, model: model)
        let text = meeting.assembledContextText()
        guard !text.isEmpty else {
            if trigger == .explicit {
                recordExplicitError(.wikiGenerationDeferred(reason: "no_transcript"), meetingID: meetingID)
            }
            return .notEligible(.noTranscript)
        }
        let hash = Self.contentHash(text)
        if !force, let article = meeting.wikiArticle,
           article.sourceContentHash == hash, article.generatorModelIdentifier == generator { return .upToDate }
        generatingMeetingIDs.insert(meetingID)
        defer { generatingMeetingIDs.remove(meetingID) }
        let ref = OperationLogStore.reference(for: meetingID)
        do {
            let work = try KnowledgeQueuedWork.article(meetingID: meetingID, generator: generator, provider: provider,
                model: model, fingerprint: hash, force: force, explicit: trigger == .explicit, generation: clearedGeneration,
                priorArticleVersion: meeting.wikiArticle.map(Self.articleVersion))
            AppLog.wiki.atNotice.notice("wiki generate submitted meeting=\(ref, privacy: .public) provider=\(provider.id, privacy: .public) model=\(model, privacy: .public) explicit=\(trigger == .explicit, privacy: .public)")
            OperationLogStore.note("Wiki", "generate submitted meeting=\(ref) provider=\(provider.id) explicit=\(trigger == .explicit)")
            let result = try await jobQueue.submit(work, explicit: trigger == .explicit, restartCompleted: true)
            switch result.outcome {
            case .completed:
                OperationLogStore.note("Wiki", "generate completed meeting=\(ref)")
                return .generated
            case .deferred:
                OperationLogStore.note("Wiki", "generate deferred meeting=\(ref) reason=\(result.code ?? "unknown")")
                AppLog.wiki.atNotice.notice("wiki generate deferred meeting=\(ref, privacy: .public) reason=\(result.code ?? "unknown", privacy: .public)")
                if trigger == .explicit {
                    recordExplicitError(.wikiGenerationDeferred(reason: result.code ?? "unknown"), meetingID: meetingID)
                }
                return .deferred(code: result.code ?? "unknown")
            case .failed:
                OperationLogStore.note("Wiki", "generate failed meeting=\(ref) code=\(result.code ?? "unknown")", level: .error)
                AppLog.wiki.atError.error("wiki generate failed meeting=\(ref, privacy: .public) code=\(result.code ?? "unknown", privacy: .public)")
                if trigger == .explicit, lastError == nil {
                    recordExplicitError(.wikiGenerationDeferred(reason: "last_attempt_failed"), meetingID: meetingID)
                }
                return .failed(code: result.code ?? "last_attempt_failed")
            }
        } catch {
            let code = (error as? AppError)?.logCode ?? "unexpected"
            OperationLogStore.note("Wiki", "generate failed meeting=\(ref) code=\(code)", level: .error)
            AppLog.wiki.atError.error("wiki generate failed meeting=\(ref, privacy: .public) code=\(code, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
            if trigger == .explicit, lastError == nil {
                recordExplicitError((error as? AppError) ?? .wikiGenerationFailed(error.localizedDescription), meetingID: meetingID)
            }
            return .failed(code: code)
        }
    }

    private func performQueued(_ handle: KnowledgeJobHandle) async throws {
        let work = handle.work
        guard let settings = appSettings, settings.wikiEnabled || work.explicitlyRequested else {
            throw KnowledgeJobDeferred(reason: .featureDisabled)
        }
        guard settings.wikiGenerationProvider == work.provider, settings.wikiGenerationModel == work.model else {
            throw KnowledgeWorkObsolete.providerChanged
        }
        let requestedMeetingID = work.meetingID
        guard let meeting = try modelContext.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.id == requestedMeetingID })).first else {
            throw KnowledgeWorkObsolete.sourceDeleted
        }
        let text = meeting.assembledContextText()
        guard Self.contentHash(text) == work.sourceFingerprint else { throw KnowledgeWorkObsolete.sourceChanged }
        guard jobQueue.mayPublish(handle) else { throw CancellationError() }
        if !work.force, let article = meeting.wikiArticle,
           article.sourceContentHash == work.sourceFingerprint, article.generatorModelIdentifier == work.pipelineVersion { return }
        guard await providerCircuitBreaker.allows(providerID: work.provider.id, trigger: handle.isExplicit ? .explicit : .automatic) else {
            throw KnowledgeJobDeferred(reason: .providerBlocked)
        }
        guard handle.isExplicit || isProviderUsable(work.provider) else { throw KnowledgeJobDeferred(reason: .providerUnavailable) }
        let data = try await jobQueue.progress(handle)
        let checkpoint: SummaryMapCheckpoint?
        if let data {
            let decoded = JSONStorage.decodeAuthoritative(SummaryMapCheckpoint.self, from: data)
            guard let progress = decoded.decodedValue, progress.isStructurallyValid else { throw KnowledgeQueueError.unreadableCheckpoint }
            checkpoint = progress
        } else {
            checkpoint = meeting.summaryMapCheckpoint.flatMap { $0.isStructurallyValid ? $0 : nil }
        }
        // Checked last, where the request starts; a build already sending finishes under the grant it started with.
        let trigger: ProviderAutomationTrigger = handle.isExplicit || work.explicitlyRequested ? .explicit : .automatic
        guard settings.allowsCloudSend(to: work.provider, trigger: trigger) else {
            throw KnowledgeJobDeferred(reason: .cloudReviewRequired)
        }
        let meetingID = meeting.id
        generatingMeetingIDs.insert(meetingID)
        defer {
            generatingMeetingIDs.remove(meetingID)
            // A run that ends outside `generate` (recovery, the queue's own retry) must not leave "running" behind.
            if outcomes[meetingID]?.isRunning == true { outcomes[meetingID] = nil }
        }
        publishRunning(meetingID, step: "reading_transcript")
        let scope = OperationScope.begin(Self.operationName, subject: OperationLogStore.reference(for: meetingID))
        do {
            let markdown = try await wikiService.generate(transcriptText: text, meetingTitle: meeting.aiTitle ?? meeting.title,
                provider: work.provider, model: work.model, resume: checkpoint, onMapStageCompleted: { [weak self] checkpoint in
                    guard let self else { throw CancellationError() }
                    scope.step("map_stage_completed")
                    await self.publishRunning(meetingID, step: "condensing", completed: checkpoint.completedNotes.count, total: checkpoint.totalBlocks)
                    let bytes = try KnowledgeStoreRows.authoritativeData(checkpoint)
                    try await self.jobQueue.checkpoint(bytes, for: handle)
                })
            try Task.checkCancellation()
            guard jobQueue.mayPublish(handle) else { throw CancellationError() }
            guard settings.wikiGenerationProvider == work.provider, settings.wikiGenerationModel == work.model else {
                throw KnowledgeWorkObsolete.providerChanged
            }
            guard settings.wikiEnabled || work.explicitlyRequested else { throw KnowledgeJobDeferred(reason: .featureDisabled) }
            let currentMeeting = try modelContext.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.id == requestedMeetingID })).first
            guard let currentMeeting, Self.contentHash(currentMeeting.assembledContextText()) == work.sourceFingerprint else {
                throw KnowledgeWorkObsolete.sourceChanged
            }
            publishRunning(meetingID, step: "writing_page")
            guard !markdown.isEmpty else { throw AppError.wikiGenerationFailed(NSLocalizedString("error.provider_response_empty", comment: "Empty provider response")) }
            try replaceArticle(of: currentMeeting, markdown: markdown, hash: work.sourceFingerprint, generator: work.pipelineVersion,
                title: currentMeeting.aiTitle ?? currentMeeting.title, date: currentMeeting.createdAt)
            await providerCircuitBreaker.recordSuccess(providerID: work.provider.id)
            scope.succeed()
        } catch is CancellationError {
            scope.cancel()
            // A stop or the app leaving the foreground is local: it says nothing about the provider, so
            // the circuit stays closed. The job itself still requires an explicit retry (queue rule).
            throw CancellationError()
        } catch KnowledgeQueueError.staleLease {
            scope.skip(code: KnowledgeWorkObsolete.sourceDeleted.rawValue)
            throw KnowledgeWorkObsolete.sourceDeleted
        } catch let obsolete as KnowledgeWorkObsolete {
            scope.skip(code: obsolete.rawValue)
            AppLog.wiki.atNotice.notice("wiki generation obsolete reason=\(obsolete.rawValue, privacy: .public)")
            throw obsolete
        } catch let deferred as KnowledgeJobDeferred {
            scope.skip(code: deferred.reason.rawValue)
            AppLog.wiki.atNotice.notice("wiki generation deferred reason=\(deferred.reason.rawValue, privacy: .public)")
            throw deferred
        } catch {
            if case AppError.persistenceFailed = error {} else {
                await providerCircuitBreaker.recordFailure(providerID: work.provider.id, failure: ProviderCircuitFailure(error: error))
            }
            let code = (error as? AppError)?.logCode ?? "unexpected"
            AppLog.wiki.atError.error("wiki generation failed code=\(code, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
            scope.fail(code: code)
            if handle.isExplicit {
                recordExplicitError((error as? AppError) ?? .wikiGenerationFailed(error.localizedDescription), meetingID: work.meetingID)
            }
            throw error
        }
    }

    /// The article is read-only outside generation. Capture its exact previous
    /// revision rather than comparing wall clocks (which can move backwards).
    private static func articleVersion(_ article: WikiArticle) -> String {
        let identity = article.id.uuidString + ":" + String(article.updatedAt.timeIntervalSinceReferenceDate.bitPattern) + ":" + article.bodyMarkdown
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func hasCommitted(_ work: KnowledgeQueuedWork) throws -> Bool {
        let context = ModelContext(modelContext.container)
        let meetingID = work.meetingID
        guard let meeting = try context.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.id == meetingID })).first,
              let article = meeting.wikiArticle else { return false }
        return (!work.force || Self.articleVersion(article) != work.priorArticleVersion)
            && !article.bodyMarkdown.isEmpty && article.sourceContentHash == work.sourceFingerprint
            && article.generatorModelIdentifier == work.pipelineVersion
            && Self.contentHash(meeting.assembledContextText()) == work.sourceFingerprint
    }

    // MARK: - Backfill / maintenance

    /// Generate articles for meetings that have a transcript but no up-to-date
    /// article, at most `backfillBatchLimit` per call to bound cost. Skipped when
    /// the feature is off or no API key is available. Low priority, cancellable.
    func backfill() async {
        guard appSettings?.wikiEnabled ?? false, !isBackfilling,
              let settings = appSettings, hasProviderKey,
              settings.allowsCloudSend(to: settings.wikiGenerationProvider, trigger: .automatic) else { return }
        isBackfilling = true
        defer { isBackfilling = false }

        let generator = Self.generatorIdentifier(
            provider: settings.wikiGenerationProvider, model: settings.wikiGenerationModel
        )
        // Meetings the queue holds for an explicit retry would only be refused again; skip them so they do
        // not use the batch or log a deferral on every activation.
        let held = await jobQueue.heldArticles(provider: settings.wikiGenerationProvider,
            model: settings.wikiGenerationModel, generation: clearedGeneration)
        let stale = ((try? modelContext.fetch(FetchDescriptor<Meeting>())) ?? [])
            .filter { needsWiki($0, generator: generator) && !isHeld($0, in: held) }
            .prefix(Self.backfillBatchLimit)
        guard !stale.isEmpty else { return }
        AppLog.transcription.atNotice.notice("wiki: backfill \(stale.count, privacy: .public) meeting(s)")
        var generated = 0, skipped = 0
        defer {
            AppLog.transcription.atNotice.notice("wiki: backfill done generated=\(generated, privacy: .public) skipped_or_deferred=\(skipped, privacy: .public) requested=\(stale.count, privacy: .public)")
        }
        for meeting in stale {
            if Task.isCancelled { return }
            switch await generate(meeting) {
            case .generated: generated += 1
            case .upToDate, .notEligible, .deferred: skipped += 1
            case .failed: return
            }
        }
    }

    /// Delete every wiki article (Settings → Clear wiki).
    func clearWiki() {
        clearedGeneration = UUID().uuidString
        jobQueue.cancel(kind: .meetingArticle)
        let all = (try? modelContext.fetch(FetchDescriptor<WikiArticle>())) ?? []
        for article in all {
            article.meeting?.wikiArticle = nil
            article.meeting = nil
            modelContext.delete(article)
        }
        persist()
    }

    /// Regenerate the wiki for every transcribed meeting, even ones already
    /// up to date (Settings → Wiki → Rebuild All). Each existing article is
    /// replaced only after its new version is ready, so cancellation or
    /// provider failure never destroys the last copy. This is the expensive
    /// option — every meeting re-pays for a fresh LLM call — kept distinct
    /// from `generateMissing()` because "the wiki looks wrong, redo
    /// everything" and "I only opted in after some meetings already
    /// happened" are different requests with very different costs.
    func rebuildWiki() async {
        guard hasProviderKey else { return }
        let meetings = ((try? modelContext.fetch(FetchDescriptor<Meeting>())) ?? [])
            .filter(\.hasAnyTranscript)
        await runBulkGeneration(.rebuildAll, over: meetings, force: true)
    }

    /// Generate articles only for meetings that don't have an up-to-date one
    /// yet (Settings → Wiki → Generate Missing) — meetings whose article
    /// already matches the current generator are skipped entirely rather
    /// than re-paying for them, unlike `rebuildWiki()`. Unlike the
    /// background `backfill()`, this is explicit and unbounded: the user
    /// asked for every missing article now, not up to `backfillBatchLimit`
    /// per foreground activation.
    func generateMissing() async {
        guard hasProviderKey, let settings = appSettings else { return }
        let generator = Self.generatorIdentifier(
            provider: settings.wikiGenerationProvider, model: settings.wikiGenerationModel
        )
        let meetings = ((try? modelContext.fetch(FetchDescriptor<Meeting>())) ?? [])
            .filter { needsWiki($0, generator: generator) }
        await runBulkGeneration(.missingOnly, over: meetings, force: false)
    }

    /// Shared loop behind `rebuildWiki()`/`generateMissing()`: runs `generate`
    /// over `meetings` in order, publishing `bulkOperation` after each one so
    /// the Settings screen can show real progress instead of a plain spinner.
    /// Bails at the first outright failure (a provider error, not a skip) the
    /// same way `backfill()` does, rather than burning through the rest of a
    /// list against a provider that just started failing.
    private func runBulkGeneration(_ kind: BulkOperationKind, over meetings: [Meeting], force: Bool) async {
        guard bulkOperation == nil, !meetings.isEmpty else { return }
        lastBulkRun = nil
        let scope = OperationScope.begin(Self.bulkOperationName)
        var report = OperationBatchReport(operation: Self.bulkOperationName, planned: meetings.map(\.id))
        let titles = Dictionary(meetings.map { ($0.id, $0.aiTitle ?? $0.title) }, uniquingKeysWith: { first, _ in first })
        bulkOperation = (kind, 0, meetings.count)
        defer { bulkOperation = nil }
        for (index, meeting) in meetings.enumerated() {
            if Task.isCancelled { report.stop(.cancelled); break }
            let outcome = await generate(meeting, trigger: .explicit, force: force)
            report.record(Self.batchResult(outcome), for: meeting.id)
            if case .failed(let code) = outcome { report.stop(.failure(code: code)); break }
            bulkOperation = (kind, index + 1, meetings.count)
        }
        if report.processed < meetings.count, report.stop == nil { report.stop(.cancelled) }
        lastBulkRun = BulkRun(kind: kind, force: force, report: report, titles: titles, finishedAt: Date())
        let tally = report.tally
        OperationLogStore.note("Wiki", "bulk finished kind=\(kind == .missingOnly ? "missing" : "rebuild") planned=\(meetings.count) done=\(report.doneCount) up_to_date=\(report.upToDateCount) skipped=\(tally.skipped) failed=\(tally.failed)",
            level: tally.failed > 0 ? .error : .notice, run: scope.id.value)
        var stopCode = "items_not_done"
        if case .failure(let code)? = report.stop { stopCode = code } else if report.stop != nil { stopCode = "stopped" }
        switch report.outcome().state {
        case .succeeded, .upToDate: scope.succeed(stage: "batch")
        case .cancelled: scope.cancel(stage: "batch")
        case .failed(let code): scope.fail(code: code, stage: "batch")
        case .partial, .skipped: scope.fail(code: stopCode, stage: "batch")
        case .running: break
        }
    }

    /// Runs again over what the last bulk run failed, left for an actionable
    /// reason or never reached, in the same mode.
    func retryLastBulkRun() async {
        guard let last = lastBulkRun, bulkOperation == nil else { return }
        let wanted = Set(last.report.retryIDs)
        let meetings = ((try? modelContext.fetch(FetchDescriptor<Meeting>())) ?? [])
            .filter { wanted.contains($0.id) && $0.hasAnyTranscript }
        guard !meetings.isEmpty else { lastBulkRun = nil; return }
        await runBulkGeneration(last.kind, over: meetings, force: last.force)
    }

    func dismissBulkRun() { lastBulkRun = nil }

    private static func batchResult(_ outcome: GenerationOutcome) -> OperationBatchReport.Result {
        switch outcome {
        case .generated: .done
        case .upToDate: .upToDate
        case .notEligible(let reason): .skipped(code: reason.code)
        case .deferred(let code): .skipped(code: code)
        case .failed(let code): .failed(code: code)
        }
    }

    /// Number of stored articles, for the Settings status row.
    func articleCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<WikiArticle>())) ?? 0
    }

    // MARK: - Helpers

    /// A meeting needs a (re)build when it has transcript text but no article, or
    /// its article was produced by a different provider/model/prompt version.
    /// Content drift (re-transcription) is caught by the completion path, which
    /// runs `generate` and compares the transcript hash there.
    private func isHeld(_ meeting: Meeting, in held: [UUID: Set<String>]) -> Bool {
        guard let fingerprints = held[meeting.id] else { return false }
        return fingerprints.contains(Self.contentHash(meeting.assembledContextText()))
    }

    private func needsWiki(_ meeting: Meeting, generator: String) -> Bool {
        guard meeting.hasAnyTranscript else { return false }
        guard let article = meeting.wikiArticle else { return true }
        return article.generatorModelIdentifier != generator
    }

    /// Whether the configured summary provider is usable right now (a Keychain
    /// key for a cloud vendor, or a runnable model for the on-device provider).
    private var hasProviderKey: Bool {
        guard let settings = appSettings else { return false }
        return isProviderUsable(settings.wikiGenerationProvider)
    }

    private static func generatorIdentifier(provider: AIProvider, model: String) -> String {
        "\(provider.rawValue):\(model):\(promptVersion)"
    }

    private static func contentHash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Replace a meeting's article contents. Keep the existing model instance
    /// when present because `Meeting.wikiArticle` is a one-to-one relationship;
    /// deleting and inserting a second article for the same meeting in one
    /// context turn can trip SwiftData's relationship target check.
    private func replaceArticle(
        of meeting: Meeting, markdown: String, hash: String, generator: String, title: String, date: Date
    ) throws {
        if let existing = meeting.wikiArticle {
            let oldMarkdown = existing.bodyMarkdown
            let oldTitle = existing.meetingTitleSnapshot
            let oldDate = existing.meetingDate
            let oldHash = existing.sourceContentHash
            let oldGenerator = existing.generatorModelIdentifier
            let oldUpdatedAt = existing.updatedAt
            existing.bodyMarkdown = markdown
            existing.meetingTitleSnapshot = title
            existing.meetingDate = date
            existing.sourceContentHash = hash
            existing.generatorModelIdentifier = generator
            existing.updatedAt = Date()
            do { try modelContext.save() } catch {
                existing.bodyMarkdown = oldMarkdown
                existing.meetingTitleSnapshot = oldTitle
                existing.meetingDate = oldDate
                existing.sourceContentHash = oldHash
                existing.generatorModelIdentifier = oldGenerator
                existing.updatedAt = oldUpdatedAt
                throw AppError.persistenceFailed(error.localizedDescription)
            }
            return
        }
        let article = WikiArticle(meeting: meeting, bodyMarkdown: markdown, meetingTitleSnapshot: title,
            meetingDate: date, sourceContentHash: hash, generatorModelIdentifier: generator)
        modelContext.insert(article)
        do { try modelContext.save() } catch {
            meeting.wikiArticle = nil
            article.meeting = nil
            modelContext.delete(article)
            throw AppError.persistenceFailed(error.localizedDescription)
        }
    }

    private func persist() {
        do {
            try modelContext.save()
        } catch {
            lastError = .persistenceFailed(error.localizedDescription)
            AppLog.persistence.atError.error("wiki: persist failed code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
        }
    }

}
