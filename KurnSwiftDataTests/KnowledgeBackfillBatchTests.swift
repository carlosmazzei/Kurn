import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

/// The durable Knowledge backfill: it survives a new process, continues in a background window (cloud included, for a
/// batch the person confirmed), resends an interrupted cloud request once, saves before it claims progress, and tells
/// the person when it finishes out of sight. Synthetic meetings and fake providers only.
extension SwiftDataConcurrencySensitiveTests {
@MainActor
struct KnowledgeBackfillBatchTests {
    private actor Gate {
        var started = false
        private var released = false
        private var continuations: [CheckedContinuation<Void, Never>] = []
        func wait() async { started = true; if !released { await withCheckedContinuation { continuations.append($0) } } }
        func release() { released = true; continuations.forEach { $0.resume() }; continuations = [] }
    }

    /// Answers every extraction with one fact quoting the first segment; the first call can be held at a gate.
    private actor Provider: LLMProvider {
        let provider: AIProvider
        let gate: Gate?
        var calls = 0
        /// Quotes words nobody said while set, as a model that paraphrases does.
        private var paraphrases = false
        func setParaphrases(_ value: Bool) { paraphrases = value }
        init(_ provider: AIProvider, gate: Gate? = nil) { self.provider = provider; self.gate = gate }
        func summarize(systemPrompt: String, userPrompt: String) async throws -> SummaryResult { SummaryResult(sections: []) }
        func chat(systemPrompt: String, messages: [ChatMessage], options: TextGenerationOptions) async throws -> String {
            calls += 1
            if calls == 1 { await gate?.wait() }
            try Task.checkCancellation()
            let data = try #require(messages.first?.content.data(using: .utf8))
            let input = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let segments = try #require(input["segments"] as? [[String: Any]])
            let segment = try #require(segments.first)
            let id = try #require(segment["id"] as? String), spoken = try #require(segment["text"] as? String)
            let quote = paraphrases ? "Words nobody said" : spoken
            let wire: [String: Any] = ["version": 1,
                "entities": [["ref": "e1", "kind": "topic", "name": "Example topic", "aliases": []]],
                "assertions": [["ref": "a1", "subject": "e1", "predicate": "hasStatus", "value": ["type": "enum", "value": "open"],
                    "modality": "reported", "polarity": "positive", "claimKind": "internalStatusReport", "authorityStatus": "attributed",
                    "confidence": "low", "attributedToSegmentID": id, "evidence": [["segmentIDs": [id], "quote": quote]]]],
                "events": [], "examinedSegmentIDs": segments.compactMap { $0["id"] as? String }]
            return String(decoding: try JSONSerialization.data(withJSONObject: wire), as: UTF8.self)
        }
    }

    @MainActor private final class Alerts: KnowledgeBatchAlertPosting {
        var prepared = 0
        var posted: [KnowledgeBatchAlert] = []
        func prepare() { prepared += 1 }
        func post(_ alert: KnowledgeBatchAlert) { posted.append(alert) }
    }

    /// Saves to the real store unless told to fail, so a fault can be injected at any point.
    private final class FlakyStorage: @unchecked Sendable {
        private let lock = NSLock()
        private var failing = false
        func setFailing(_ value: Bool) { lock.lock(); failing = value; lock.unlock() }
        var isFailing: Bool { lock.lock(); defer { lock.unlock() }; return failing }
        func storage(_ host: KnowledgeStoreHost) -> KnowledgeBackfillBatchStorage {
            let real = KnowledgeBackfillBatchStorage.store(host)
            return KnowledgeBackfillBatchStorage(load: real.load, save: { [self] batch in
                if isFailing { throw KnowledgeQueueError.persistenceFailed }
                try await real.save(batch)
            }, clear: real.clear)
        }
    }

    @MainActor private struct Fixture {
        let container: ModelContainer
        let meetings: [Meeting]
        let settings: AppSettings
        let queue: KnowledgeJobQueue
        let compiler: KnowledgeCompilationCoordinator
        let provider: Provider
        var ids: [UUID] { meetings.map(\.id) }

        func coordinator(storage: KnowledgeBackfillBatchStorage? = nil, alerts: Alerts? = nil) -> KnowledgeSettingsCoordinator {
            KnowledgeSettingsCoordinator(compilation: compiler, storage: storage, alerts: alerts)
        }
    }

    private func fixture(meetings count: Int = 2, cloud: Bool = false, gate: Gate? = nil, foreground: Bool = true) throws -> Fixture {
        let schema = KurnModelGraph.schema
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        context.autosaveEnabled = false
        var meetings: [Meeting] = []
        for index in 0..<count {
            let meeting = Meeting(title: "Synthetic backfill \(index)")
            context.insert(meeting)
            let recording = Recording(meeting: meeting, fileName: "synthetic-backfill-\(index).m4a", duration: 2, transcriptionStatus: .done)
            context.insert(recording)
            let transcript = Transcript(recording: recording,
                segments: [.init(speakerLabel: "Speaker 1", startTime: 0, endTime: 2, text: "Example topic \(index) is open.")], language: "en")
            context.insert(transcript); recording.transcript = transcript
            meetings.append(meeting)
        }
        try context.save()
        let defaults = try #require(UserDefaults(suiteName: "knowledge-backfill-batch-\(UUID())"))
        let settings = AppSettings(defaults: defaults)
        settings.knowledgeEnabled = true
        let selected: AIProvider = cloud ? .openAI : .appleOnDevice
        if cloud {
            settings.grantCloudConsent(.openAI, for: .onRequest)
            settings.grantCloudConsent(.openAI, for: .automatic)
            var controls = try #require(settings.knowledgeControls)
            controls.providerID = AIProvider.openAI.id
            try settings.saveKnowledgeControls(controls)
        }
        let queue = KnowledgeJobQueue(container: container, foreground: foreground)
        let provider = Provider(selected, gate: gate)
        let compiler = KnowledgeCompilationCoordinator(queue: queue, settings: settings, resolveProvider: { requested, _ in
            #expect(requested == selected); return provider
        }, isProviderUsable: { _ in true })
        return Fixture(container: container, meetings: meetings, settings: settings, queue: queue, compiler: compiler, provider: provider)
    }

    private func wait(_ gate: Gate) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while !(await gate.started) {
            guard ContinuousClock.now < deadline else { throw KnowledgeQueueError.workFailed }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func stored(_ f: Fixture) async throws -> KnowledgeBackfillBatch? {
        try await f.queue.writer().backfillBatch()
    }

    @Test func aBatchStartedOutOfSightIsStoredAndANewProcessFinishesIt() async throws {
        let f = try fixture(foreground: false)
        let first = f.coordinator()
        first.startAllMissing(meetingIDs: f.ids)
        await first.waitUntilIdle()
        // Nothing may run while the app is in the background without a window: the batch waits, saved.
        #expect(await f.provider.calls == 0)
        #expect(try await stored(f)?.next == f.ids[0])
        // A new process (another coordinator over the same store) reads it back and finishes it once in the foreground.
        let relaunched = f.coordinator()
        f.queue.setForeground(true)
        relaunched.resumeBatch()
        await relaunched.waitUntilIdle()
        #expect(await f.provider.calls == 2)
        let batch = try #require(try await stored(f))
        #expect(batch.phase == .finished && batch.report.doneCount == 2)
        #expect(relaunched.progress?.completed == 2 && relaunched.progress?.isRunning == false)
        #expect(KnowledgeBackfillBatchStatus(batch: relaunched.batch, storageFailed: false)?.actions == [.dismiss])
        await relaunched.dismissBatch()
        #expect(try await stored(f) == nil && relaunched.batch == nil)
    }

    @Test func aBackgroundWindowRunsACloudBatchAndNotifiesWhenItFinishes() async throws {
        let f = try fixture(cloud: true, foreground: false)
        let alerts = Alerts()
        let coordinator = f.coordinator(alerts: alerts)
        let runner = KnowledgeBackgroundWorkRunner(queue: f.queue, backfill: coordinator)
        #expect(await runner.backgroundDemand() == .none)
        coordinator.startAllMissing(meetingIDs: f.ids)
        await coordinator.waitUntilIdle()
        #expect(alerts.prepared == 1)
        #expect(await runner.backgroundDemand() == .network)
        // Automatic cloud work outside the batch still waits for the foreground.
        #expect(await f.compiler.compile(meetingID: f.ids[0]) == .deferred)
        await runner.beginBackgroundOpportunity()
        runner.endBackgroundOpportunity()
        #expect(await f.provider.calls == 2)
        #expect(coordinator.batch?.phase == .finished && coordinator.batch?.report.doneCount == 2)
        #expect(alerts.posted == [KnowledgeBatchAlert(updated: 2, notUpdated: 0)])
        #expect(await runner.backgroundDemand() == .none)
    }

    @Test func anInterruptedCloudMeetingIsResentOnceAtTheNextOpportunity() async throws {
        let gate = Gate()
        let f = try fixture(meetings: 1, cloud: true, gate: gate)
        let coordinator = f.coordinator()
        coordinator.startAllMissing(meetingIDs: f.ids)
        try await wait(gate)
        // The app leaves while the request is out: the meeting is cut short and the batch waits.
        f.queue.setForeground(false)
        await gate.release()
        await coordinator.waitUntilIdle()
        let waiting = try #require(try await stored(f))
        #expect(waiting.next == f.ids[0] && waiting.interruptions[f.ids[0]] == 1 && waiting.processed == 0)
        f.queue.setForeground(true)
        coordinator.resumeBatch()
        await coordinator.waitUntilIdle()
        #expect(await f.provider.calls == 2)
        #expect(coordinator.batch?.report.doneCount == 1 && coordinator.batch?.phase == .finished)
    }

    @Test func meetingsAlreadyCurrentArePassedOverWithoutACall() async throws {
        let f = try fixture()
        #expect(await f.compiler.compile(meetingID: f.ids[0], trigger: .explicit) == .completed)
        let coordinator = f.coordinator()
        coordinator.startAllMissing(meetingIDs: f.ids)
        await coordinator.waitUntilIdle()
        #expect(await f.provider.calls == 2)
        let report = try #require(coordinator.report)
        #expect(report.upToDateCount == 1 && report.doneCount == 1)
        #expect(coordinator.outcome?.state == .succeeded)
    }

    @Test func aFailedSaveStopsTheRunnerBeforeItClaimsProgress() async throws {
        let f = try fixture()
        let flaky = FlakyStorage()
        flaky.setFailing(true)
        let coordinator = f.coordinator(storage: flaky.storage(f.queue.storeHost))
        coordinator.startAllMissing(meetingIDs: f.ids)
        await coordinator.waitUntilIdle()
        #expect(coordinator.batchStorageFailed && coordinator.batch == nil)
        #expect(await f.provider.calls == 0)
        #expect(KnowledgeBackfillBatchStatus(batch: nil, storageFailed: true)?.state == .unreadable)
        // Saving works again: the batch starts, and a failure after the first meeting leaves it resumable.
        flaky.setFailing(false)
        coordinator.startAllMissing(meetingIDs: f.ids)
        await coordinator.waitUntilIdle()
        #expect(coordinator.batch?.phase == .finished && !coordinator.batchStorageFailed)
    }

    @Test func pauseWaitsForTheMeetingInProgressAndCancelEndsTheBatch() async throws {
        let gate = Gate()
        let f = try fixture(gate: gate)
        let coordinator = f.coordinator()
        coordinator.startAllMissing(meetingIDs: f.ids)
        try await wait(gate)
        #expect(coordinator.pace.meetingStartedAt != nil)
        coordinator.pauseBatch()
        #expect(coordinator.batch?.phase == .paused)
        await gate.release()
        await coordinator.waitUntilIdle()
        #expect(coordinator.pace.meetingStartedAt == nil)
        let paused = try #require(try await stored(f))
        #expect(paused.phase == .paused && paused.report.doneCount == 1 && paused.next == nil)
        #expect(KnowledgeBackfillBatchStatus(batch: paused, storageFailed: false)?.actions == [.resume, .cancel])
        coordinator.cancelBatch()
        await coordinator.waitUntilIdle()
        try await Task.sleep(for: .milliseconds(20))
        #expect(coordinator.batch?.report.stop == .cancelled && coordinator.batch?.isActive == false)
        #expect(await f.provider.calls == 1)
        // A cancelled batch never blocks the next one.
        coordinator.continueBatch()
        #expect(coordinator.batch?.isActive == false)
    }

    @Test func anotherScopeEndsTheBatchInsteadOfSkippingEveryMeeting() async throws {
        let f = try fixture()
        let coordinator = f.coordinator()
        var controls = try #require(f.settings.knowledgeControls)
        coordinator.startAllMissing(meetingIDs: f.ids)
        controls.excludedMeetingIDs = [f.ids[1]]
        try f.settings.saveKnowledgeControls(controls)
        await coordinator.waitUntilIdle()
        #expect(coordinator.failed)
        #expect(coordinator.report?.stop == .failure(code: "backfill_changed_or_unavailable"))
    }

    @Test func onlyTheMeetingsLeftUndoneAreTriedAgain() async throws {
        let f = try fixture()
        #expect(await f.compiler.compile(meetingID: f.ids[0], trigger: .explicit) == .completed)
        await f.provider.setParaphrases(true)
        let coordinator = f.coordinator()
        coordinator.startAllMissing(meetingIDs: f.ids)
        await coordinator.waitUntilIdle()
        #expect(coordinator.batch?.retryIDs == [f.ids[1]])
        #expect(KnowledgeBackfillBatchStatus(batch: coordinator.batch, storageFailed: false)?.actions == [.retry, .dismiss])

        await f.provider.setParaphrases(false)
        coordinator.retryNotDone()
        await coordinator.waitUntilIdle()
        #expect(coordinator.batch?.meetingIDs == [f.ids[1]] && coordinator.batch?.retryIDs.isEmpty == true)
        #expect(try await stored(f) == coordinator.batch)
    }

    @Test func aFailedMeetingFinishedAfterTheBatchNoLongerReadsAsFailed() async throws {
        let f = try fixture(meetings: 1)
        await f.provider.setParaphrases(true)
        let coordinator = f.coordinator()
        coordinator.startAllMissing(meetingIDs: f.ids)
        await coordinator.waitUntilIdle()
        #expect(coordinator.batch?.retryIDs == f.ids)
        await f.provider.setParaphrases(false)
        #expect(await f.compiler.compile(meetingID: f.ids[0], trigger: .explicit) == .completed)
        coordinator.resumeBatch()
        await coordinator.waitUntilIdle()
        #expect(coordinator.batch?.retryIDs.isEmpty == true && coordinator.report?.doneCount == 1)
        #expect(try await stored(f)?.report.failures.isEmpty == true)
    }
}
}
