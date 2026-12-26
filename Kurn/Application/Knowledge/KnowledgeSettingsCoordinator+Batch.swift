import Foundation
import KurnCore
import KurnKnowledge

/// The backfill runner. One meeting at a time it reads the source again, passes over a meeting already current, and
/// submits the rest through the normal explicit compile path (every authorization check included), tagged with the
/// batch so its work may run in a background window. After each meeting the batch is saved before anything claims it
/// done, so a killed process resumes where it was; `KnowledgeBackfillBatch` decides what each attempt means.
extension KnowledgeSettingsCoordinator {
    /// The operation every batch's report and scope name (`KnowledgeBackfillBatch.operation`).
    nonisolated static let operationName = "knowledge_backfill"

    /// How the last batch ended, in the shared vocabulary; nil before any batch.
    var outcome: OperationOutcome? { report.map { $0.outcome() } }

    /// Starts the previewed batch (K2.7).
    func start(_ plan: KnowledgeBackfillPlan) {
        guard task == nil, batch?.isActive != true else { return }
        let ids = plan.pending.map(\.id)
        guard !ids.isEmpty else { return }
        begin(mode: .selected, meetingIDs: ids, rebuildGeneration: plan.rebuild ? plan.id : nil, controls: plan.controls,
              refusal: plan.requiresRebuild ? "recompile_required" : nil)
    }

    /// Every meeting of `meetingIDs` the Knowledge controls allow, in that order; those already current are passed over
    /// as the runner reaches them, so the preview of a whole library costs nothing up front.
    func startAllMissing(meetingIDs: [UUID]) {
        guard task == nil, batch?.isActive != true, let controls = settings.knowledgeControls else { return }
        let ids = Array(meetingIDs.filter { controls.allows($0) }.prefix(KnowledgeBackfillBatch.maximumMeetings))
        guard !ids.isEmpty else { return }
        begin(mode: .allMissing, meetingIDs: ids, rebuildGeneration: nil, controls: controls, refusal: nil)
    }

    /// A new batch with only the meetings the finished one left undone.
    func retryNotDone() {
        guard task == nil, let finished = batch, let controls = settings.knowledgeControls else { return }
        let ids = finished.retryIDs.filter { controls.allows($0) }
        guard !ids.isEmpty else { return }
        begin(mode: finished.mode, meetingIDs: ids, rebuildGeneration: finished.rebuildGeneration, controls: controls, refusal: nil)
    }

    /// The queue tries a failed meeting again on its own, so one the batch reported may have its Knowledge by now. A
    /// recompile is left as reported: its meetings already had Knowledge, which says nothing about the new one.
    func settleFinishedLater() async {
        guard let finished = batch, finished.rebuildGeneration == nil else { return }
        var settled = finished
        for id in finished.retryIDs {
            guard let source = try? await read(meetingIDs: [id]).sources.first, source.isCurrent else { continue }
            settled.settle(id)
        }
        guard settled != finished, batch == finished else { return }
        await persist(settled)
    }

    private func begin(mode: KnowledgeBackfillBatch.Selection, meetingIDs: [UUID], rebuildGeneration: UUID?,
                       controls: KnowledgeControls, refusal: String?) {
        let usesNetwork = settings.knowledgeProvider.map { $0.kind != .appleOnDevice } ?? false
        guard var created = try? KnowledgeBackfillBatch(mode: mode, meetingIDs: meetingIDs, rebuildGeneration: rebuildGeneration,
                                                        controls: controls, usesNetwork: usesNetwork) else { return }
        if let reason = refusal ?? stopReason(for: created) { created.stop(code: reason) }
        if created.isActive { alerts?.prepare() }
        loaded = true
        pace = KnowledgeBatchPace()
        task = Task { [weak self] in
            guard let self else { return }
            if await self.persist(created, reveal: .afterSave) {
                OperationLogStore.note("Knowledge", "backfill confirmed total=\(created.total) mode=\(mode.rawValue) network=\(usesNetwork)")
                if created.isActive { await self.runBatch() }
            }
            self.task = nil
        }
    }

    /// Continues a stored batch, or brings a finished one up to date: at launch, on returning to the foreground, after
    /// the person resumes it.
    func resumeBatch() {
        guard task == nil else { return }
        task = Task { [weak self] in
            guard let self else { return }
            await self.loadIfNeeded()
            if self.batch?.next != nil { await self.runBatch() } else { await self.settleFinishedLater() }
            self.task = nil
        }
    }

    /// A background window: runs the batch while the window lasts.
    func runInBackground() async {
        resumeBatch()
        await waitUntilIdle()
    }

    func waitUntilIdle() async {
        while let task { await task.value }
    }

    func loadIfNeeded() async {
        guard !loaded else { return }
        loaded = true
        do {
            if batch == nil { batch = try await storage.load() }
        } catch {
            batchStorageFailed = true
            AppLog.knowledge.atError.error("knowledge backfill could not be read code=\(error.publicLogCode, privacy: .public)")
        }
    }

    /// Stops taking meetings once the one being compiled ends; nothing in flight is cut short.
    func pauseBatch() {
        guard var paused = batch, paused.phase == .running else { return }
        paused.pause()
        update(paused)
    }

    func continueBatch() {
        guard var resumed = batch, resumed.phase == .paused else { return }
        resumed.resume()
        update(resumed)
        resumeBatch()
    }

    /// Ends the batch now: the meeting being compiled is stopped and publishes nothing; the meetings already done keep
    /// their Knowledge.
    func cancelBatch() {
        guard var cancelled = batch, cancelled.isActive else { return }
        task?.cancel()
        if let running = cancelled.next { compilation.stopUpdate(meetingID: running) }
        cancelled.cancel()
        update(cancelled)
    }

    /// Forgets a finished batch, or one that cannot be read, so its result leaves the screen.
    func dismissBatch() async {
        guard batch?.isActive != true || batchStorageFailed else { return }
        do {
            try await storage.clear()
            batch = nil
            batchStorageFailed = false
        } catch {
            batchStorageFailed = true
        }
    }

    func runBatch() async {
        let scope = OperationScope.begin(Self.operationName)
        while !Task.isCancelled, let current = batch, let meetingID = current.next {
            if let reason = stopReason(for: current) {
                var stopped = current
                stopped.stop(code: reason)
                if await persist(stopped) { finish(stopped, scope: scope) }
                return
            }
            guard settings.knowledgeControls?.isPaused != true, compilation.jobQueue.acceptsBatchWork else {
                scope.skip(code: "waiting", stage: "batch")
                return
            }
            pace.begin(at: Date())
            let attempt = await self.attempt(meetingID, in: current)
            pace.end(attempt, at: Date())
            guard !Task.isCancelled, var latest = batch, latest.id == current.id else {
                scope.cancel(stage: "batch")
                return
            }
            let step = latest.apply(attempt, for: meetingID, canContinue: compilation.jobQueue.acceptsBatchWork)
            guard await persist(latest) else {
                scope.fail(code: "backfill_storage_failed", stage: "batch")
                return
            }
            switch step {
            case .next, .retry: continue
            case .suspend:
                scope.skip(code: "waiting", stage: "batch")
                return
            case .finished:
                await settleFinishedLater()
                finish(batch ?? latest, scope: scope)
                return
            }
        }
        scope.skip(code: batch?.phase == .paused ? "paused" : "idle", stage: "batch")
    }

    /// Why the batch cannot go on as the person confirmed it, or nil.
    func stopReason(for batch: KnowledgeBackfillBatch) -> String? {
        guard settings.knowledgeEnabled else { return "feature_disabled" }
        guard let controls = settings.knowledgeControls else { return "controls_unreadable" }
        guard batch.matches(controls) else { return "backfill_changed_or_unavailable" }
        guard let provider = settings.knowledgeProvider, settings.allowsCloud(provider, for: .automatic) else {
            return "cloud_review_required"
        }
        guard compilation.providerIsUsable(provider) else { return "provider_unavailable" }
        return nil
    }

    private func attempt(_ meetingID: UUID, in batch: KnowledgeBackfillBatch) async -> KnowledgeBackfillBatch.Attempt {
        let source: KnowledgeBackfillRead.Source
        let policyKey: String
        do {
            let read = try await read(meetingIDs: [meetingID])
            guard let found = read.sources.first(where: { $0.id == meetingID }) else { return .failed(code: "source_unavailable") }
            source = found
            policyKey = read.policyRevisionKey
        } catch is CancellationError {
            return .deferred(code: "cancelled")
        } catch KnowledgeSettingsError.limitExceeded {
            return .failed(code: "source_too_large")
        } catch {
            return .failed(code: "source_unavailable")
        }
        guard source.segments > 0 else { return .deferred(code: "no_transcript") }
        if batch.rebuildGeneration == nil, source.isCurrent { return .upToDate }
        // A source compiled under the same identity and then changed needs a fresh generation; the batch's own id is
        // kept across its retries, so a resend joins the same job.
        let generation = batch.rebuildGeneration ?? (source.requiresRebuild ? batch.id : nil)
        let outcome = await compilation.compile(meetingID: meetingID, trigger: .explicit, rebuildGeneration: generation,
            expectedSource: .init(fingerprint: source.fingerprint, policyRevisionKey: policyKey), batchID: batch.id)
        let code = compilation.lastExplicitFailure.flatMap { $0.meetingID == meetingID ? $0.code : nil }
        switch outcome {
        case .completed: return .completed
        case .deferred: return .deferred(code: code ?? "deferred")
        case .failed: return .failed(code: code ?? "compilation_failed")
        }
    }

    enum Reveal { case beforeSave, afterSave, alreadyShown }

    /// Saves are chained, so an older state never lands after a newer one. A batch is first shown only once saved, so
    /// the screen never offers a batch the store does not hold (H-I3); after that the runner and the person's actions
    /// show each change at once (the next reader must see it) and a failed save marks the batch unsaved and stops it.
    @discardableResult
    func persist(_ value: KnowledgeBackfillBatch, reveal: Reveal = .beforeSave) async -> Bool {
        if reveal == .beforeSave { batch = value }
        let previous = saveTask
        let storage = storage
        let save = Task { () -> Bool in
            _ = await previous?.value
            do {
                try await storage.save(value)
                return true
            } catch {
                AppLog.knowledge.atError.error("knowledge backfill could not be saved code=\(error.publicLogCode, privacy: .public)")
                return false
            }
        }
        saveTask = save
        let saved = await save.value
        if saved, reveal == .afterSave { batch = value }
        batchStorageFailed = !saved
        return saved
    }

    /// A person's pause, resume or cancel shows at once, so a runner reading the batch next sees it, then is saved.
    private func update(_ value: KnowledgeBackfillBatch) {
        batch = value
        Task { [weak self] in await self?.persist(value, reveal: .alreadyShown) }
    }

    private func finish(_ finished: KnowledgeBackfillBatch, scope: OperationScope) {
        let report = finished.report
        let notUpdated = report.skipped.count + report.failures.count + report.notReached.count
        let counts = "done=\(report.doneCount) current=\(report.upToDateCount) skipped=\(report.skipped.count) failed=\(report.failures.count)"
        OperationLogStore.note("Knowledge", "backfill finished total=\(finished.total) \(counts)", run: scope.id.value)
        if case .failure(let code)? = report.stop {
            scope.fail(code: code, stage: "batch")
        } else if report.failures.isEmpty {
            scope.succeed(stage: "batch")
        } else {
            scope.fail(code: "items_failed", stage: "batch")
        }
        // Out of sight, the person learns it from the notification; on screen the result rows say it.
        if !compilation.jobQueue.isForeground {
            alerts?.post(KnowledgeBatchAlert(updated: report.doneCount + report.upToDateCount, notUpdated: notUpdated))
        }
    }
}
