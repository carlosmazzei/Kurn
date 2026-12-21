import Foundation
import KurnCore
import SwiftData

/// The saved conversations of the chat's scope: listing them and deleting one.
extension MeetingChatViewModel {
    /// Saved conversations in the current scope, most-recently-active first.
    /// Fetches every `ChatSession` and filters in memory rather than a
    /// predicate over the optional `meeting` relationship, the same
    /// resolve-scope-in-Swift shape, which is cheap for a fetch this infrequent.
    func pastSessions() -> [ChatSession] {
        guard let modelContext = storeContext else { return [] }
        return ChatConversationLibrary.sessions(in: modelContext, meetingID: scopeMeeting?.id)
    }

    /// Permanently deletes `target`. If it was the open conversation, starts
    /// a fresh one in its place so the view doesn't keep showing turns that
    /// no longer exist on disk.
    /// Returns whether `target` was deleted, so a list can keep a refused row.
    @discardableResult
    func delete(_ target: ChatSession) -> Bool {
        guard let modelContext = storeContext else { return false }
        let wasCurrent = target.id == artifactSession?.id
        // The open conversation's run writes into its session until it settles.
        guard !(wasCurrent && isResponding) else { return false }
        modelContext.delete(target)
        if let saveError = modelContext.saveOrError() {
            self.error = saveError
        }
        if wasCurrent { reset() }
        return true
    }
}
