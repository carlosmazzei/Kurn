import Foundation
import KurnCore
import KurnKnowledge

/// What `KnowledgeBackgroundScheduler`'s window runs, through the protocol it declares: a confirmed backfill first
/// (with its cloud provider, under the automatic grant the batch was confirmed with), then the queue's on-device work.
/// An expired window interrupts the meeting in progress; the batch resends it once at the next opportunity.
@MainActor
final class KnowledgeBackgroundWorkRunner: BackgroundKnowledgeWork {
    let queue: KnowledgeJobQueue
    let backfill: KnowledgeSettingsCoordinator

    init(queue: KnowledgeJobQueue, backfill: KnowledgeSettingsCoordinator) {
        self.queue = queue
        self.backfill = backfill
    }

    func beginBackgroundOpportunity() async {
        queue.openBackgroundOpportunity()
        await backfill.runInBackground()
        await queue.waitUntilIdle()
    }

    func endBackgroundOpportunity() { queue.endBackgroundOpportunity() }

    func backgroundDemand() async -> KnowledgeBackgroundDemand {
        await backfill.loadIfNeeded()
        if let batch = backfill.batch, batch.next != nil { return batch.usesNetwork ? .network : .onDevice }
        return await queue.hasLocalWork() ? .onDevice : .none
    }
}
