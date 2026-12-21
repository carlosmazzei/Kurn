import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
@MainActor
struct KnowledgeJobQueueTests {
    @MainActor private final class EraseFailure { var enabled = true }

    private func container() throws -> ModelContainer {
        let schema = Schema([KnowledgeJob.self])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    /// The queue is generic over job kinds; these tests drive it with a synthetic
    /// `projection` work item so they exercise its leases, gates and retries
    /// without the extraction producer's canonical-commit rules.
    private func work(remote: Bool = false) throws -> KnowledgeQueuedWork {
        KnowledgeQueuedWork(key: "test.queue:\(UUID().uuidString)", kind: .projection, meetingID: UUID(),
            pipelineVersion: "test-v1", provider: remote ? .openAI : .appleOnDevice, model: "test-model",
            sourceFingerprint: String(repeating: "a", count: 64), force: false, explicitlyRequested: false, generation: "")
    }

    private func eventually(_ condition: @MainActor () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while !(await condition()) {
            guard ContinuousClock.now < deadline else { throw KnowledgeQueueError.workFailed }
            await Task.yield()
        }
    }

    @Test func durableProgressAndLeaseChecksSurviveANewWriter() async throws {
        let container = try container()
        let store = KnowledgeStore(modelContainer: container)
        let work = try work()
        let first = try await store.enqueue(work, explicitRetry: false)
        let again = try await store.enqueue(work, explicitRetry: false)
        #expect(first.id == again.id)
        let oldValue = try await store.claimJob(id: first.id)
        let old = try #require(oldValue)
        try await store.storeJobProgress(Data("progress".utf8), handle: old)
        let reopened = KnowledgeStore(modelContainer: container)
        try await reopened.recoverJob(id: first.id, outputCommitted: false)
        await #expect(throws: KnowledgeQueueError.staleLease) { try await store.storeJobProgress(Data(), handle: old) }
        let nextValue = try await reopened.claimJob(id: first.id)
        let next = try #require(nextValue)
        #expect(next.leaseID != old.leaseID)
        #expect(try await reopened.jobProgress(next) == Data("progress".utf8))
        try await reopened.finishJob(next)
        await #expect(throws: KnowledgeQueueError.staleLease) { try await reopened.storeJobProgress(Data(), handle: next) }
        #expect(try await reopened.queuedJobs(kinds: ["projection"]).isEmpty)
    }

    @Test func remoteRecoveryRequiresExplicitRetryOnlyAfterTheCallCouldHaveStarted() async throws {
        let container = try container()
        let store = KnowledgeStore(modelContainer: container)
        let work = try work(remote: true)
        let record = try await store.enqueue(work, explicitRetry: false)
        _ = try await store.claimJob(id: record.id)
        try await store.recoverJob(id: record.id, outputCommitted: false)
        let handleValue = try await store.claimJob(id: record.id)
        let handle = try #require(handleValue)
        try await store.markJobStarted(handle)
        try await store.recoverJob(id: record.id, outputCommitted: false)
        #expect(try await store.claimJob(id: record.id) == nil)
        let blocked = try await store.queuedJobs(kinds: ["projection"])
        #expect(blocked.first?.code == "explicit_retry_required")
        let retry = try await store.enqueue(work, explicitRetry: true)
        #expect(retry.id == record.id)
        #expect(retry.code == nil)
        #expect(try await store.claimJob(id: record.id) != nil)
    }

    @Test func realFailuresAreBoundedAndManualRetryPreservesProgress() async throws {
        let container = try container()
        let store = KnowledgeStore(modelContainer: container)
        let work = try work()
        let record = try await store.enqueue(work, explicitRetry: false)
        for _ in 0..<3 {
            let handleValue = try await store.claimJob(id: record.id)
            let handle = try #require(handleValue)
            try await store.storeJobProgress(Data([1, 2]), handle: handle)
            try await store.finishJob(handle, code: "work_failed")
        }
        let failed = try await store.enqueue(work, explicitRetry: false)
        #expect(failed.state == .failed)
        #expect(try await store.claimJob(id: record.id) == nil)
        _ = try await store.enqueue(work, explicitRetry: true)
        let nextValue = try await store.claimJob(id: record.id)
        let next = try #require(nextValue)
        #expect(try await store.jobProgress(next) == Data([1, 2]))
    }

    @Test func futureCheckpointBytesArePreservedAndCancelInvalidatesTheLease() async throws {
        let container = try container()
        let store = KnowledgeStore(modelContainer: container)
        let record = try await store.enqueue(work(), explicitRetry: false)
        let handleValue = try await store.claimJob(id: record.id)
        let handle = try #require(handleValue)
        let context = ModelContext(container)
        let row = try #require(context.fetch(FetchDescriptor<KnowledgeJob>()).first)
        let original = try #require(row.checkpointData)
        var raw = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        raw["version"] = 999
        let future = try JSONSerialization.data(withJSONObject: raw)
        row.checkpointData = future
        try context.save()
        await #expect(throws: KnowledgeQueueError.unsupportedCheckpoint) { try await store.queuedJobs(kinds: ["projection"]) }
        let read = ModelContext(container)
        #expect(try read.fetch(FetchDescriptor<KnowledgeJob>()).first?.checkpointData == future)
        row.checkpointData = original
        row.stateRaw = "future_state"
        try context.save()
        await #expect(throws: KnowledgeQueueError.unsupportedCheckpoint) {
            try await store.enqueue(handle.work, explicitRetry: true)
        }
        row.stateRaw = "running"
        try context.save()
        try await store.cancelJobs(kind: .projection, createdBefore: Date())
        await #expect(throws: KnowledgeQueueError.staleLease) { try await store.storeJobProgress(Data(), handle: handle) }
        try await store.finishJob(handle, interrupted: true)
        let cancelled = try await store.enqueue(handle.work, explicitRetry: true)
        #expect(cancelled.state == .cancelled)
    }

    @Test func completedCanonicalProvenanceIsNeverOverwrittenAsAQueueEnvelope() async throws {
        let container = try container()
        let store = KnowledgeStore(modelContainer: container)
        let record = try await store.enqueue(work(), explicitRetry: false)
        let handleValue = try await store.claimJob(id: record.id)
        let handle = try #require(handleValue)
        let context = ModelContext(container)
        let row = try #require(context.fetch(FetchDescriptor<KnowledgeJob>()).first)
        let bytes = try KnowledgeStoreRows.authoritativeData(["canonical": true])
        row.stateRaw = "succeeded"
        row.checkpointData = bytes
        try context.save()
        try await store.finishJob(handle)
        let read = ModelContext(container)
        #expect(try read.fetch(FetchDescriptor<KnowledgeJob>()).first?.checkpointData == bytes)
        let again = try await store.enqueue(handle.work, explicitRetry: true)
        #expect(again.id == record.id)
        #expect(again.state == .succeeded)
    }

    @Test func recordingAndForegroundGatesDeferWithoutExecuting() async throws {
        let container = try container()
        let queue = KnowledgeJobQueue(container: container, foreground: false)
        var calls = 0
        queue.register(kind: .projection) { _ in calls += 1 }
        _ = try await queue.submit(work(), explicit: false)
        #expect(calls == 0)
        queue.setRecording(true)
        queue.setForeground(true)
        await queue.waitUntilIdle()
        #expect(calls == 0)
        queue.setRecording(false)
        await queue.waitUntilIdle()
        #expect(calls == 1)
    }

    @Test func resourceWaitIsCancelledBeforeRecordingAndTheReservationDoesNotLeak() async throws {
        let container = try container()
        let scheduler = ResourceScheduler(totalWeight: 10)
        try await scheduler.acquire(weight: 10)
        let queue = KnowledgeJobQueue(container: container, scheduler: scheduler)
        var calls = 0
        queue.register(kind: .projection) { _ in calls += 1 }
        let task = Task { try await queue.submit(work(), explicit: false) }
        #if DEBUG
        try await eventually { await scheduler.waiterCountForTesting == 1 }
        #endif
        queue.setRecording(true)
        _ = try await task.value
        #expect(calls == 0)
        await scheduler.release(weight: 10)
        queue.setRecording(false)
        await queue.waitUntilIdle()
        #expect(calls == 1)
        try await scheduler.acquire(weight: 10)
        await scheduler.release(weight: 10)
    }

    @Test func backgroundWindowsRunOnlyLocalWork() async throws {
        let container = try container()
        let queue = KnowledgeJobQueue(container: container, foreground: false)
        var providers: [String] = []
        queue.register(kind: .projection) { providers.append($0.work.provider.id) }
        _ = try await queue.submit(work(remote: true), explicit: false)
        _ = try await queue.submit(work(), explicit: false)
        await queue.beginBackgroundOpportunity()
        queue.endBackgroundOpportunity()
        #expect(providers == [AIProvider.appleOnDevice.id])
        #expect(!(await queue.hasLocalWork()))
        let pending = try await queue.writer().queuedJobs(kinds: ["projection"])
        #expect(pending.count == 1)
        #expect(pending.first?.envelope?.work.provider == .openAI)
    }

    /// A confirmed backfill's work runs in a background window whatever its provider, and a batch adopts the open row
    /// it would otherwise duplicate; other cloud work still waits for the foreground.
    @Test func backgroundWindowsRunConfirmedBatchWorkOnACloudProvider() async throws {
        let container = try container()
        let queue = KnowledgeJobQueue(container: container, foreground: false)
        var providers: [String] = []
        queue.register(kind: .projection) { providers.append($0.work.provider.id) }
        let outside = try work(remote: true)
        _ = try await queue.submit(outside, explicit: false)
        var batched = try work(remote: true)
        _ = try await queue.submit(batched, explicit: false)
        let batchID = UUID()
        batched.batchID = batchID
        let adopted = try await queue.writer().enqueue(batched, explicitRetry: true)
        #expect(adopted.envelope?.work.batchID == batchID)
        #expect(!queue.acceptsBatchWork)
        queue.openBackgroundOpportunity()
        #expect(queue.acceptsBatchWork && !queue.isForeground)
        await queue.waitUntilIdle()
        queue.endBackgroundOpportunity()
        #expect(providers == [AIProvider.openAI.id])
        let pending = try await queue.writer().queuedJobs(kinds: ["projection"])
        #expect(pending.map { $0.envelope?.work.key } == [outside.key])
        queue.setRecording(true)
        queue.setForeground(true)
        #expect(!queue.acceptsBatchWork)
    }

    @Test func foregroundAutomaticBudgetIsNotResetByEverySubmission() async throws {
        let container = try container()
        let queue = KnowledgeJobQueue(container: container, foreground: false)
        var calls = 0
        queue.register(kind: .projection) { _ in calls += 1 }
        let store = await queue.writer()
        for _ in 0..<7 { _ = try await store.enqueue(work(), explicitRetry: false) }
        queue.setForeground(true)
        await queue.waitUntilIdle()
        #expect(calls == 5)
        queue.setForeground(true)
        await queue.waitUntilIdle()
        #expect(calls == 5)
        _ = try await queue.submit(work(), explicit: true)
        #expect(calls == 6)
        queue.setForeground(false)
        queue.setForeground(true)
        await queue.waitUntilIdle()
        #expect(calls == 8)
    }

    @Test func outputAlreadySavedIsRecoveredWithoutRepeatingPaidWork() async throws {
        let container = try container()
        let store = KnowledgeStore(modelContainer: container)
        let record = try await store.enqueue(work(remote: true), explicitRetry: false)
        let handleValue = try await store.claimJob(id: record.id)
        let handle = try #require(handleValue)
        try await store.markJobStarted(handle)
        let queue = KnowledgeJobQueue(container: container, foreground: false)
        var calls = 0
        queue.register(kind: .projection, recovery: { _ in true }) { _ in calls += 1 }
        queue.setForeground(true)
        await queue.waitUntilIdle()
        #expect(calls == 0)
        #expect(try await store.queuedJobs(kinds: ["projection"]).isEmpty)
    }

    @Test func failedClearRetriesOnANewRequestAndKeepsTheOriginalCutoff() async throws {
        let container = try container()
        let fault = EraseFailure()
        let queue = KnowledgeJobQueue(container: container, foreground: false, eraseJobs: { store, kind, cutoff in
            if fault.enabled { throw KnowledgeQueueError.persistenceFailed }
            try await store.eraseJobs(kind: kind, createdBefore: cutoff)
        })
        var calls = 0
        queue.register(kind: .projection) { _ in calls += 1 }
        _ = try await queue.submit(work(), explicit: false)
        queue.cancel(kind: .projection)
        await queue.waitUntilIdle()
        #expect(queue.lastFailureCode == "queue_cancel_failed")
        #expect(calls == 0)
        fault.enabled = false
        _ = try await queue.submit(work(), explicit: true)
        queue.setForeground(true)
        await queue.waitUntilIdle()
        #expect(calls == 1)
        #expect(queue.lastFailureCode == nil)
        let read = ModelContext(container)
        #expect(try read.fetchCount(FetchDescriptor<KnowledgeJob>()) == 1)
    }
}
}
