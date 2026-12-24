#if DEBUG
import AgentHarness
import Foundation
import KurnCore
import SwiftData

@MainActor
enum AskReviewSeed {
    static func seed(in context: ModelContext) throws {
        let meetings = try context.fetch(FetchDescriptor<Meeting>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
        guard let meeting = meetings.first(where: \.hasAnyTranscript) else { return }
        let session = ChatSession(meeting: nil, title: "Saved planning conversation")
        let artifact = ChatDocumentArtifact(
            id: UUID(), title: "Planning notes", markdown: "Review the rollout plan on Friday.", version: 1
        )
        session.scopeData = JSONStorage.encodeAuthoritative(ChatSourceScope(kind: .meetings, selectedIDs: [meeting.id]))
        session.artifactsData = JSONStorage.encodeAuthoritative([artifact])
        let question = MeetingChatViewModel.Turn(role: .user, text: "Write planning notes")
        var reply = MeetingChatViewModel.Turn(role: .assistant, text: "Here are the planning notes.")
        reply.steps = [AgentRunStep(kind: .context, status: .finished)]
        reply.artifacts = [ChatArtifactReference(artifact)]
        session.turns = [PersistedChatTurn(question), PersistedChatTurn(reply)]
        context.insert(session)
        try context.save()
    }
}
#endif
