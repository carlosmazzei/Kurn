import AgentHarness
import Foundation

/// The closed activity block's one line: what the run is doing while it works, and what it did once
/// it is done ("Searched 2× · Read 3 transcripts · 12 s").
extension ChatActivityPresentation {
    /// What a finished run did, in at most two kinds of action; nil when it neither reasoned nor
    /// called a tool. A call that failed is not counted as done, it is said to have failed.
    /// `duration` is how long the reply took.
    func summary(duration: TimeInterval?, documentTitles: [UUID: String] = [:], localize: (String) -> String) -> String? {
        let steps = toolSteps
        guard !steps.isEmpty else { return reasoningSummary(localize: localize) }
        var categories: [String] = []
        var targets: [String: Set<String>] = [:]
        for step in steps where step.status != .failed {
            let category = Self.category(step.toolName ?? "")
            if targets[category] == nil { categories.append(category) }
            targets[category, default: []].insert(Self.target(of: step, documentTitles: documentTitles))
        }
        var parts = categories.prefix(Self.summaryCategoryLimit).map {
            Self.counted("chat.activity.summary.\($0)", targets[$0]?.count ?? 0, localize: localize)
        }
        if categories.count > Self.summaryCategoryLimit { parts.append("+\(categories.count - Self.summaryCategoryLimit)") }
        let failed = steps.filter { $0.status == .failed }.count
        if failed > 0 { parts.append(Self.counted("chat.activity.summary.failed", failed, localize: localize)) }
        if let duration { parts.append(String(format: localize("chat.activity.summary.seconds"), max(1, Int(duration.rounded())))) }
        return parts.joined(separator: " · ")
    }

    static let summaryCategoryLimit = 2

    /// Tool calls in all entries, grouped or not, in the order shown.
    var toolSteps: [AgentRunStep] {
        entries.flatMap { entry -> [AgentRunStep] in
            switch entry {
            case .tool(_, let step, _): [step]
            case .toolGroup(_, _, let steps): steps
            default: []
            }
        }
    }

    private func reasoningSummary(localize: (String) -> String) -> String? {
        var thoughts = 0
        var seconds: Int?
        for case .thinking(_, _, let timed, _) in entries {
            thoughts += 1
            if let timed { seconds = (seconds ?? 0) + timed }
        }
        guard thoughts > 0 else { return nil }
        return Self.thinkingLabel(seconds: seconds, isRunning: false, localize: localize)
    }

    private static func counted(_ key: String, _ count: Int, localize: (String) -> String) -> String {
        count == 1 ? localize(key + ".one") : String(format: localize(key + ".many"), count)
    }

    /// Tools that look something up by a query or a name.
    static let searchTools: Set<String> = ["search", "search_knowledge", "search_library", "search_communities", "resolve_entity"]
    private static let writingTools: Set<String> = ["create_document", "update_document", "append_to_document"]

    static func category(_ name: String) -> String {
        if searchTools.contains(name) { return "search" }
        if writingTools.contains(name) { return "documents_written" }
        if ChatStepPresentation.knowledgeTools.contains(name) { return "knowledge" }
        switch name {
        case "read_transcript": return "transcripts"
        case "read_summary": return "summaries"
        case "read_attachment": return "attachments"
        case "read_document": return "documents_read"
        case "list_sources": return "sources"
        default: return "other"
        }
    }

    /// What a call is about, so the pages of one transcript count as one; a call that names nothing
    /// counts by itself.
    static func target(of step: AgentRunStep, documentTitles: [UUID: String]) -> String {
        let name = step.toolName ?? ""
        if ["read_transcript", "read_summary", "read_attachment", "read_wiki"].contains(name),
           case .object(let arguments) = step.arguments, case .string(let meeting)? = arguments["meetingID"] {
            return meeting.lowercased()
        }
        if name == "read_document" || writingTools.contains(name),
           let title = ChatStepPresentation(step: step, documentTitles: documentTitles).parameter {
            return title
        }
        return step.id.uuidString
    }

    /// The running block's line: the call under way, else what the run is doing. nil leaves the
    /// phase's own wording (`ChatRunPhase.statusText`: compaction, retry and stop).
    static func liveTitle(phase: ChatRunPhase, steps: [AgentRunStep], meetingTitles: [UUID: String],
                          documentTitles: [UUID: String], localize: (String) -> String) -> String? {
        guard let key = statusKey(phase: phase, steps: steps) else { return nil }
        if let call = steps.last(where: { $0.kind == .tool && $0.status == .running }) {
            return ChatStepPresentation(step: call, meetingTitles: meetingTitles, documentTitles: documentTitles)
                .title(localize: localize)
        }
        return localize(key)
    }

    /// Tools whose groups have their own wording; searches share one.
    static let groupedTools: Set<String> = ["search", "read_transcript", "read_summary", "read_wiki", "read_attachment",
                                            "read_document", "list_sources"]

    static func groupTitle(name: String, count: Int, localize: (String) -> String) -> String {
        let family = searchTools.contains(name) ? "search" : name
        if groupedTools.contains(family) { return String(format: localize("chat.activity.group.\(family)"), count) }
        if ChatStepPresentation.knowledgeTools.contains(name) { return "\(localize("chat.step.\(name)")) · \(count)×" }
        return String(format: localize("chat.activity.group.other"), count)
    }
}
