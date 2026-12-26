import Foundation
import KurnCore
import Testing
@testable import KurnKnowledge

struct KnowledgeBackfillBatchTests {
    private let ids = (0..<4).map { _ in UUID() }

    private func batch(_ ids: [UUID]? = nil, controls: KnowledgeControls = KnowledgeControls(), cloud: Bool = false) throws -> KnowledgeBackfillBatch {
        try KnowledgeBackfillBatch(mode: .allMissing, meetingIDs: ids ?? self.ids, rebuildGeneration: nil, controls: controls,
                                   usesNetwork: cloud, createdAt: Date(timeIntervalSince1970: 0))
    }

    @Test func meetingsAreTakenInOrderAndTheBatchFinishesWithEveryResult() throws {
        var run = try batch()
        #expect(run.next == ids[0] && run.isActive)
        #expect(run.apply(.completed, for: ids[0], canContinue: true) == .next)
        #expect(run.apply(.upToDate, for: ids[1], canContinue: true) == .next)
        #expect(run.apply(.failed(code: "work_failed"), for: ids[2], canContinue: true) == .next)
        #expect(run.apply(.deferred(code: "no_transcript"), for: ids[3], canContinue: true) == .finished)
        #expect(run.phase == .finished && run.next == nil && run.processed == 4)
        #expect(run.report.doneCount == 1 && run.report.upToDateCount == 1 && run.report.failures.count == 1)
        #expect(run.apply(.completed, for: ids[0], canContinue: true) == .finished)
    }

    @Test func aMeetingFinishedLaterLeavesTheOnesToRetry() throws {
        var run = try batch()
        _ = run.apply(.completed, for: ids[0], canContinue: true)
        _ = run.apply(.failed(code: "invalid_evidence"), for: ids[1], canContinue: true)
        _ = run.apply(.failed(code: "invalid_evidence"), for: ids[2], canContinue: true)
        run.settle(ids[1])
        #expect(run.retryIDs.isEmpty && run.report.failures.count == 2, "A running batch is not settled")
        _ = run.apply(.upToDate, for: ids[3], canContinue: true)
        #expect(run.retryIDs == [ids[1], ids[2]])
        run.settle(ids[1])
        run.settle(ids[0])
        #expect(run.retryIDs == [ids[2]] && run.report.doneCount == 2 && run.processed == 4)
        #expect(try run.validated() == run)
    }

    @Test func anInterruptedCloudRequestIsSentAgainOnceThenWaitsForRetry() throws {
        var run = try batch(cloud: true)
        #expect(run.apply(.deferred(code: "explicit_retry_required"), for: ids[0], canContinue: true) == .retry)
        #expect(run.next == ids[0] && run.interruptions[ids[0]] == 1)
        #expect(run.apply(.deferred(code: "explicit_retry_required"), for: ids[0], canContinue: true) == .next)
        #expect(run.report.skipped.map(\.id) == [ids[0]] && run.next == ids[1])
        #expect(run.report.retryIDs.contains(ids[0]))
    }

    @Test func anInterruptionInTheBackgroundIsResumedAtTheNextOpportunityAndCounts() throws {
        var run = try batch(cloud: true)
        #expect(run.apply(.deferred(code: "explicit_retry_required"), for: ids[0], canContinue: false) == .suspend)
        #expect(run.next == ids[0] && run.processed == 0)
        // The background window expired again in the middle of the same meeting: it now waits for Retry.
        #expect(run.apply(.deferred(code: "explicit_retry_required"), for: ids[0], canContinue: false) == .next)
        #expect(run.next == ids[1])
    }

    @Test func onDeviceInterruptionsAreResumedMoreOftenButStillBounded() throws {
        var run = try batch()
        for _ in 0..<KnowledgeBackfillBatch.automaticLocalRetries {
            #expect(run.apply(.deferred(code: "interrupted"), for: ids[0], canContinue: true) == .retry)
        }
        #expect(run.apply(.deferred(code: "interrupted"), for: ids[0], canContinue: true) == .next)
    }

    @Test func notNowIsNotASkip() throws {
        var run = try batch()
        for code in KnowledgeBackfillBatch.waitingCodes {
            #expect(run.apply(.deferred(code: code), for: ids[0], canContinue: true) == .suspend)
        }
        #expect(run.apply(.deferred(code: "policy_denied"), for: ids[0], canContinue: false) == .suspend)
        #expect(run.processed == 0 && run.interruptions.isEmpty)
    }

    @Test func pauseResumeStopAndCancel() throws {
        var run = try batch()
        run.pause()
        #expect(run.phase == .paused && run.next == nil && run.isActive)
        run.resume()
        #expect(run.next == ids[0])
        _ = run.apply(.completed, for: ids[0], canContinue: true)
        run.stop(code: "provider_changed")
        #expect(run.phase == .finished && run.report.stop == .failure(code: "provider_changed"))
        #expect(run.report.stoppedAfter?.processed == 1)
        var other = try batch()
        other.cancel()
        #expect(other.report.outcome().state == .cancelled)
        other.stop(code: "late")
        #expect(other.report.stop == .cancelled)
    }

    @Test func theConfirmedScopeIgnoresPauseAndAutomationButNotProviderOrMeetings() throws {
        var controls = KnowledgeControls()
        let run = try batch(controls: controls)
        controls.isPaused = true
        controls.automaticCompilation = true
        controls.revision += 1
        #expect(run.matches(controls))
        controls.excludedMeetingIDs = [ids[0]]
        #expect(!run.matches(controls))
        controls.excludedMeetingIDs = []
        controls.providerID = "openai"
        #expect(!run.matches(controls))
    }

    @Test func storedBatchesRoundTripAndBrokenOnesAreRefused() throws {
        var run = try batch()
        _ = run.apply(.completed, for: ids[0], canContinue: true)
        _ = run.apply(.deferred(code: "explicit_retry_required"), for: ids[1], canContinue: false)
        let data = try JSONEncoder().encode(run)
        #expect(try JSONDecoder().decode(KnowledgeBackfillBatch.self, from: data).validated() == run)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let future = try JSONDecoder().decode(KnowledgeBackfillBatch.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(throws: KnowledgeBackfillBatch.Failure.unsupportedVersion) { try future.validated() }
        #expect(throws: KnowledgeBackfillBatch.Failure.empty) { try batch([]) }
        #expect(throws: KnowledgeBackfillBatch.Failure.duplicate) { try batch([ids[0], ids[0]]) }
        let many = (0...KnowledgeBackfillBatch.maximumMeetings).map { _ in UUID() }
        #expect(throws: KnowledgeBackfillBatch.Failure.tooLarge) { try batch(many) }
    }
}
