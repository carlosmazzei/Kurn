import AgentHarness
import Foundation
import KurnCore

/// What one run may read of the compiled knowledge, decided once by `ChatKnowledgeGate` before anything is offered.
struct ChatKnowledgeRun: Sendable {
    var access = ChatKnowledgeAccess.none
    var source: ChatKnowledgeSource?
    var meetings: Set<UUID> = []
    /// What the transcript search adds under its passages, for `.search`.
    var facts: ChatKnowledgeFacts?
    /// Knowledge's own tools, for `.tools` and `.library`.
    var tools: [AgentTool] = []

    /// Knowledge is a source part (K5.3): only meetings whose parts select it reach the gate. It joins the transcript
    /// search whenever the run has one; a run that may read no transcript queries it through its own tools.
    @MainActor
    static func resolve(source: ChatKnowledgeSource?, sources: [ChatSource], scope: ChatSourceScope, provider: AIProvider,
                        now: @escaping @Sendable () -> Date) -> ChatKnowledgeRun {
        let ids = Set(sources.map(\.id))
        let selected = ids.filter { scope.parts(for: $0).contains(.knowledge) }
        guard let source, !selected.isEmpty else { return ChatKnowledgeRun() }
        if let meetings = ChatKnowledgeGate.meetings(selected, source: source, provider: provider) {
            guard ids.contains(where: { scope.parts(for: $0).contains(.transcript) }) else {
                return ChatKnowledgeRun(access: .tools, source: source, meetings: meetings,
                                        tools: ChatKnowledgeTools.make(source: source, meetings: meetings, provider: provider, now: now))
            }
            return ChatKnowledgeRun(access: .search, source: source, meetings: meetings,
                                    facts: ChatKnowledgeFacts(source: source, meetings: meetings, provider: provider))
        }
        // K8.4: past the scoped reads' bound the run reads the newest meetings' stored pages instead.
        guard selected.count > ChatKnowledgeGate.meetingLimit, source.library != nil,
              let meetings = ChatKnowledgeGate.libraryMeetings(ChatKnowledgeGate.newest(selected, in: sources), source: source,
                                                               provider: provider) else { return ChatKnowledgeRun() }
        return ChatKnowledgeRun(access: .library, source: source, meetings: meetings,
                                tools: ChatKnowledgeLibraryTools.make(source: source, meetings: meetings, provider: provider))
    }

    /// The `knowledge_brief` of a run that queries knowledge by ID; the search finds its facts by words and needs no map.
    func brief(_ provider: AIProvider) async -> String? {
        guard let source else { return nil }
        return switch access {
        case .none, .search: nil
        case .tools: await ChatKnowledgeBrief.text(source: source, meetings: meetings, provider: provider)
        case .library: await ChatKnowledgeLibraryBrief.text(source: source, meetings: meetings, provider: provider)
        }
    }
}
