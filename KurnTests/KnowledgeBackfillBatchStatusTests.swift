import Foundation
import KurnKnowledge
import Testing
@testable import Kurn

@MainActor
struct KnowledgeBackfillBatchStatusTests {
    private let ids = [UUID(), UUID(), UUID()]

    private func batch() throws -> KnowledgeBackfillBatch {
        try KnowledgeBackfillBatch(mode: .allMissing, meetingIDs: ids, rebuildGeneration: nil, controls: KnowledgeControls(),
                                   usesNetwork: true)
    }

    private func text(_ key: String) -> String { NSLocalizedString("knowledge.settings." + key, comment: "") }

    @Test func eachPhaseSaysWhereItStandsAndOffersItsOwnActions() throws {
        #expect(KnowledgeBackfillBatchStatus(batch: nil, storageFailed: false) == nil)
        var run = try batch()
        _ = run.apply(.completed, for: ids[0], canContinue: true)
        let running = try #require(KnowledgeBackfillBatchStatus(batch: run, storageFailed: false))
        #expect(running.state == .running && running.actions == [.pause, .cancel])
        #expect(running.headline == String(format: text("batch_running"), 1, 3))
        #expect(running.hint == text("batch_waiting"))
        #expect(abs(running.fraction - 1.0 / 3.0) < 0.0001)
        run.pause()
        let paused = try #require(KnowledgeBackfillBatchStatus(batch: run, storageFailed: false))
        #expect(paused.actions == [.resume, .cancel] && paused.hint == nil)
        #expect(paused.headline == String(format: text("batch_paused"), 1, 3))
        run.cancel()
        let finished = try #require(KnowledgeBackfillBatchStatus(batch: run, storageFailed: false))
        #expect(finished.actions == [.retry, .dismiss] && finished.headline == text("batch_finished"))
        #expect(finished.title(.retry) == String(format: text("batch_retry"), 2), "The two never reached")
        for id in ids.dropFirst() { run.settle(id) }
        #expect(KnowledgeBackfillBatchStatus(batch: run, storageFailed: false)?.actions == [.dismiss])
        // A finished batch whose last save failed still shows its result; an active one cannot go on unsaved.
        #expect(KnowledgeBackfillBatchStatus(batch: run, storageFailed: true)?.state == .finished)
        let unreadable = try #require(KnowledgeBackfillBatchStatus(batch: try batch(), storageFailed: true))
        #expect(unreadable.state == .unreadable && unreadable.actions == [.dismiss] && unreadable.headline == text("batch_unreadable"))
        #expect(KnowledgeBackfillBatchStatus(batch: nil, storageFailed: true)?.fraction == 0)
        for action in [KnowledgeBackfillBatchStatus.Action.pause, .resume, .cancel, .dismiss] {
            #expect(finished.title(action) == text("batch_" + action.rawValue))
        }
    }

    @Test func theTimeCountsTheMeetingAndEstimatesTheRest() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        var run = try batch()
        var pace = KnowledgeBatchPace()
        var status = try #require(KnowledgeBackfillBatchStatus(batch: run, storageFailed: false))
        #expect(status.timing(pace, at: start) == nil)
        pace.begin(at: start)
        let first = String(format: text("batch_elapsed"), "1:12")
        #expect(status.timing(pace, at: start + 72) == first)
        pace.end(.completed, at: start + 120)
        _ = run.apply(.completed, for: ids[0], canContinue: true)
        pace.begin(at: start + 120)
        status = try #require(KnowledgeBackfillBatchStatus(batch: run, storageFailed: false))
        let left = String(format: text("batch_remaining"), KnowledgeBackfillBatchStatus.approximate(168))
        #expect(status.timing(pace, at: start + 192) == first + " · " + left)
        run.pause()
        status = try #require(KnowledgeBackfillBatchStatus(batch: run, storageFailed: false))
        #expect(status.timing(pace, at: start + 192) == first)
        run.cancel()
        status = try #require(KnowledgeBackfillBatchStatus(batch: run, storageFailed: false))
        #expect(status.timing(pace, at: start + 192) == nil)
    }

    @Test func theEstimateIsRoundedUp() {
        func minutes(_ value: Int) -> String {
            Duration.seconds(value * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        }
        #expect(KnowledgeBackfillBatchStatus.approximate(3) == minutes(1))
        #expect(KnowledgeBackfillBatchStatus.approximate(168) == minutes(3))
        #expect(KnowledgeBackfillBatchStatus.approximate(31 * 60) == minutes(35))
        #expect(KnowledgeBackfillBatchStatus.approximate(92 * 60) == minutes(95))
    }

    @Test func theNotificationCountsMeetingsAndNamesNone() {
        let clean = KnowledgeBatchAlert(updated: 4, notUpdated: 0)
        #expect(clean.body == String(format: NSLocalizedString("knowledge.backfill.alert.body", comment: ""), 4))
        let partial = KnowledgeBatchAlert(updated: 3, notUpdated: 2)
        #expect(partial.body == String(format: NSLocalizedString("knowledge.backfill.alert.body_partial", comment: ""), 3, 2))
        #expect(NSLocalizedString(partial.titleKey, comment: "") != partial.titleKey)
        #expect(KnowledgeSettingsCoordinator.operationName == KnowledgeBackfillBatch.operation)
    }
}
