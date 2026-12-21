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
        #expect(finished.actions == [.dismiss] && finished.headline == text("batch_finished"))
        // A finished batch whose last save failed still shows its result; an active one cannot go on unsaved.
        #expect(KnowledgeBackfillBatchStatus(batch: run, storageFailed: true)?.state == .finished)
        let unreadable = try #require(KnowledgeBackfillBatchStatus(batch: try batch(), storageFailed: true))
        #expect(unreadable.state == .unreadable && unreadable.actions == [.dismiss] && unreadable.headline == text("batch_unreadable"))
        #expect(KnowledgeBackfillBatchStatus(batch: nil, storageFailed: true)?.fraction == 0)
        for action in [KnowledgeBackfillBatchStatus.Action.pause, .resume, .cancel, .dismiss] {
            #expect(KnowledgeBackfillBatchStatus.title(action) == text("batch_" + action.rawValue))
        }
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
