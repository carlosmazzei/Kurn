import Foundation

public enum ChatSourcePresentation {
    /// Chat needs semantic search enabled (its search tool reads the index) and a provider with
    /// agent support.
    public static func canChat(enabled: Bool, usesHarness: Bool) -> Bool {
        enabled && usesHarness
    }

    public static func effectiveScope(_ scope: ChatSourceScope, knowledgeEnabled: Bool = true) -> ChatSourceScope {
        guard !knowledgeEnabled else { return scope }
        var effective = scope
        effective.parts.remove(.knowledge)
        effective.partOverrides = effective.partOverrides.mapValues { $0.subtracting([.knowledge]) }
        return effective
    }

    public static func validation(_ scope: ChatSourceScope, resolvedMeetingIDs: Set<UUID>,
                                  knowledgeEnabled: Bool = true) -> ChatSourceScopeEditor.Validation? {
        ChatSourceScopeEditor(scope: effectiveScope(scope, knowledgeEnabled: knowledgeEnabled))
            .validation(resolvedMeetingIDs: resolvedMeetingIDs)
    }

    public static func validationKey(_ validation: ChatSourceScopeEditor.Validation) -> String {
        switch validation {
        case .noMeetings: "chat.sources.validation.meetings"
        case .noParts: "chat.sources.validation.parts"
        }
    }

    public static func partKey(_ part: ChatSourcePart) -> String { "chat.sources.part.\(part.rawValue)" }
    public static func modeKey(_ kind: ChatSourceScope.Kind) -> String { "chat.sources.mode.\(kind.rawValue)" }

    public static func matchesSearch(_ query: String, title: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || title.localizedCaseInsensitiveContains(query)
    }

    public static func summary(_ scope: ChatSourceScope, resolvedMeetingIDs: Set<UUID>, knowledgeEnabled: Bool = true,
                               localize: (String) -> String) -> String {
        let effective = effectiveScope(scope, knowledgeEnabled: knowledgeEnabled)
        let selected = scope.kind == .meetings ? resolvedMeetingIDs.intersection(scope.selectedIDs) : resolvedMeetingIDs
        let parts = selected.reduce(into: Set<ChatSourcePart>()) { $0.formUnion(effective.parts(for: $1)) }
        let labels = ChatSourcePart.allCases.filter { parts.contains($0) }.map { localize(partKey($0)) }
        let label = labels.isEmpty ? localize("chat.sources.parts.none") : labels.joined(separator: ", ")
        let summary = selected.count == 1
            ? String(format: localize("chat.sources.summary.one"), label)
            : String(format: localize("chat.sources.summary"), selected.count, label)
        return selected.contains { scope.partOverrides[$0] != nil }
            ? summary + " · " + localize("chat.sources.custom") : summary
    }
}
