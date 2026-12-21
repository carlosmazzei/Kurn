import AgentHarness
import Foundation
import KurnCore
import SwiftData

/// Reads saved conversations for the chat: which ones a scope lists, and what reopening one restores.
/// The view model applies the result; nothing here holds or changes its state.
@MainActor
enum ChatConversationLibrary {
    /// What reopening a saved conversation shows and continues from.
    struct Restored {
        let turns: [PersistedChatTurn]
        let scope: ChatSourceScope?
        let artifacts: [ChatDocumentArtifact]
        let workspace: ChatDocumentWorkspace
        /// Question turns whose runs a dead process left interrupted (`ChatRunRecovery`).
        let interrupted: Set<UUID>
        /// The interrupted question reopening resumes once, if it may be (`ChatRunRecovery.resumableInterruptedRun`).
        let resume: MeetingChatViewModel.InterruptedResume?
    }

    /// Saved conversations of one scope (nil meeting: the library), most recently active first.
    /// Fetches every `ChatSession` and filters in memory rather than with a predicate over the
    /// optional `meeting` relationship, which is cheap for a fetch this infrequent.
    static func sessions(in context: ModelContext, meetingID: UUID?) -> [ChatSession] {
        let all = (try? context.fetch(FetchDescriptor<ChatSession>())) ?? []
        return all
            .filter { $0.meeting?.id == meetingID }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// A new conversation under `id`, titled from its first question, inserted into `context`.
    static func newSession(id: UUID, meeting: Meeting?, firstQuestion: String, in context: ModelContext) -> ChatSession {
        let session = ChatSession(meeting: meeting, title: ChatSession.title(from: firstQuestion))
        session.id = id
        context.insert(session)
        return session
    }

    /// Writes `turns`, `scope` and `artifacts` as the presentation of `session` and returns the
    /// documents it now holds (committed ones a run already saved are kept).
    static func write(_ turns: [PersistedChatTurn], into session: ChatSession, scope: ChatSourceScope,
                      artifacts: [ChatDocumentArtifact], context: ModelContext) throws -> [ChatDocumentArtifact] {
        try SwiftDataAgentSessionStore(context: context).writePresentation(
            session, turns: turns, scope: scope, artifacts: artifacts, preserveCommittedArtifacts: true)
        return try session.harnessSnapshot().artifacts
    }

    /// Migrates `session` to the session log if needed and reads it back: its turns (an interrupted
    /// run's recorded steps under the question it left unanswered), sources and documents. Without a
    /// store it reads the session as it is and finds no interruption.
    static func restore(_ session: ChatSession, context: ModelContext?) throws -> Restored {
        if let context { try SwiftDataAgentSessionStore(context: context).migrate(session) }
        let snapshot = try session.harnessSnapshot()
        let workspace = try ChatDocumentWorkspace(artifacts: snapshot.artifacts)
        let recovered = context.map {
            ChatRunRecovery.restoringInterruptedRun(in: snapshot.turns, session: session, context: $0)
        } ?? (turns: snapshot.turns, interrupted: [])
        let resume = context.flatMap { context in
            ChatRunRecovery.resumableInterruptedRun(in: recovered.turns, session: session, context: context)
        }.flatMap { runID in
            recovered.turns.last.map { MeetingChatViewModel.InterruptedResume(question: $0.text, runID: runID) }
        }
        return Restored(turns: recovered.turns, scope: snapshot.scope, artifacts: snapshot.artifacts,
                        workspace: workspace, interrupted: recovered.interrupted, resume: resume)
    }
}
