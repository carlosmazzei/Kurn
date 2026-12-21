import Foundation

/// The local notification a Knowledge backfill posts when it finishes while the app is out of sight. Counts only: no
/// meeting title or source text ever reaches the notification centre, which a locked screen shows.
struct KnowledgeBatchAlert: Equatable, Sendable {
    let updated: Int
    let notUpdated: Int

    static let identifier = "ai.kurn.knowledge.backfill.finished"
    var titleKey: String { "knowledge.backfill.alert.title" }

    var body: String {
        let format = NSLocalizedString(notUpdated == 0 ? "knowledge.backfill.alert.body" : "knowledge.backfill.alert.body_partial",
                                       comment: "Body of the notification a finished Knowledge backfill posts")
        return notUpdated == 0 ? String(format: format, updated) : String(format: format, updated, notUpdated)
    }
}

@MainActor
protocol KnowledgeBatchAlertPosting: AnyObject {
    /// Asks, quietly, for permission to post: provisional, so starting a backfill never shows a prompt.
    func prepare()
    func post(_ alert: KnowledgeBatchAlert)
}
