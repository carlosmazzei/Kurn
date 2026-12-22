import AgentHarness
import Foundation

/// A run as the chat shows it when its activity block is open: the model's reasoning, the narration
/// it wrote beside tool calls and the tool calls, in order. Between two narrations (or notices) the
/// reasoning folds into one entry and the calls of one tool into one group. Context, diagnostic and
/// turn steps are technical detail and stay in `details`. The closed block's one line is in
/// `ChatActivityPresentation+Summary`.
struct ChatActivityPresentation: Equatable {
    enum Entry: Equatable, Identifiable {
        /// Reasoning text (empty when the provider kept it private), its duration when it was
        /// timed live, and whether it is still being written.
        case thinking(id: UUID, text: String, seconds: Int?, isRunning: Bool)
        case narration(id: UUID, text: String)
        case tool(id: UUID, step: AgentRunStep, result: String?)
        /// Consecutive calls of the same tool, shown as one line ("Read 3 transcripts").
        case toolGroup(id: UUID, name: String, steps: [AgentRunStep])
        /// A context compaction or a limit the run reached, in its place in the sequence.
        case notice(id: UUID, step: AgentRunStep)

        var id: UUID {
            switch self {
            case .thinking(let id, _, _, _), .narration(let id, _), .tool(let id, _, _), .toolGroup(let id, _, _),
                 .notice(let id, _): id
            }
        }
    }

    let entries: [Entry]
    /// What stays behind "Details": the context resolution and diagnostics.
    let details: [AgentRunStep]

    /// A tool's result line keeps one line of its summary.
    static let resultLineLimit = 140

    init(steps: [AgentRunStep]) {
        var entries: [Entry] = []
        var details: [AgentRunStep] = []
        // Where the current stretch starts: a narration or a notice ends it, so the order of what
        // the model said and what it then did is kept.
        var stretch = 0
        for step in steps {
            switch step.kind {
            case .thinking:
                Self.addThinking(step, to: &entries, from: stretch)
            case .tool:
                Self.addTool(step, to: &entries, from: stretch)
            case .narration:
                if let text = step.text, !text.isEmpty {
                    entries.append(.narration(id: step.id, text: text))
                    stretch = entries.count
                }
            case .compaction:
                entries.append(.notice(id: step.id, step: step))
                stretch = entries.count
            case .diagnostic where step.diagnostic?.kind == .limitReached:
                entries.append(.notice(id: step.id, step: step))
                stretch = entries.count
            case .stop where step.stopReason != .completed:
                entries.append(.notice(id: step.id, step: step))
                stretch = entries.count
            case .context, .diagnostic:
                details.append(step)
            case .turn, .stop:
                continue
            }
        }
        self.entries = entries
        self.details = details
    }

    private static func addThinking(_ step: AgentRunStep, to entries: inout [Entry], from stretch: Int) {
        let seconds = step.duration.map { max(1, Int($0.rounded())) }
        let text = step.text ?? ""
        let running = step.status == .running
        for index in stretch..<entries.count {
            guard case .thinking(let id, let earlier, let earlierSeconds, let earlierRunning) = entries[index] else { continue }
            let joined = [earlier, text].filter { !$0.isEmpty }.joined(separator: "\n\n")
            let total = earlierSeconds.map { $0 + (seconds ?? 0) } ?? seconds
            entries[index] = .thinking(id: id, text: joined, seconds: total, isRunning: earlierRunning || running)
            return
        }
        entries.append(.thinking(id: step.id, text: text, seconds: seconds, isRunning: running))
    }

    private static func addTool(_ step: AgentRunStep, to entries: inout [Entry], from stretch: Int) {
        let name = step.toolName ?? ""
        for index in stretch..<entries.count {
            switch entries[index] {
            case .tool(let id, let previous, _) where previous.toolName == step.toolName:
                entries[index] = .toolGroup(id: id, name: name, steps: [previous, step])
                return
            case .toolGroup(let id, let groupName, let grouped) where groupName == name:
                entries[index] = .toolGroup(id: id, name: name, steps: grouped + [step])
                return
            default:
                continue
            }
        }
        entries.append(.tool(id: step.id, step: step, result: resultLine(step.outputSummary)))
    }

    var isEmpty: Bool { entries.isEmpty && details.isEmpty }

    /// What a group touched, compact: the first two meetings, queries or documents and how many
    /// more ("Budget review, Kickoff, +2"); nil when the calls name nothing.
    static func groupResult(_ steps: [AgentRunStep], meetingTitles: [UUID: String], documentTitles: [UUID: String]) -> String? {
        var names: [String] = []
        for step in steps {
            let presentation = ChatStepPresentation(step: step, meetingTitles: meetingTitles, documentTitles: documentTitles)
            // An unknown tool's parameter is its own name, which the group title already says.
            guard presentation.parameterKey != "chat.step.tool.unknown", let name = presentation.parameter,
                  !names.contains(name) else { continue }
            names.append(name)
        }
        guard !names.isEmpty else { return nil }
        let shown = names.prefix(2).joined(separator: ", ")
        return names.count > 2 ? "\(shown), +\(names.count - 2)" : shown
    }

    /// The group's collapsed `⎿` line: what it touched, with a failure said in words ahead of it,
    /// never by colour alone.
    static func groupResultLine(_ steps: [AgentRunStep], failed: String, meetingTitles: [UUID: String],
                                documentTitles: [UUID: String]) -> String? {
        let names = groupResult(steps, meetingTitles: meetingTitles, documentTitles: documentTitles)
        guard groupStatus(steps) == .failed else { return names }
        return names.map { "\(failed) · \($0)" } ?? failed
    }

    /// A group is running while any call runs, failed when any failed, otherwise finished.
    static func groupStatus(_ steps: [AgentRunStep]) -> AgentRunStep.Status {
        if steps.contains(where: { $0.status == .running }) { return .running }
        if steps.contains(where: { $0.status == .failed }) { return .failed }
        return .finished
    }

    /// The first non-empty line of a tool's output summary, bounded.
    static func resultLine(_ summary: String?) -> String? {
        guard let line = summary?.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }) else { return nil }
        return line.count > resultLineLimit ? String(line.prefix(resultLineLimit)) + "…" : line
    }

    /// The label of a reasoning entry: "Thinking…" while it runs, "Thought for N s" once timed,
    /// "Reasoning" when it was restored without timing.
    static func thinkingLabel(seconds: Int?, isRunning: Bool, localize: (String) -> String) -> String {
        if isRunning { return localize("chat.activity.thinking") }
        guard let seconds else { return localize("chat.activity.reasoning") }
        return String(format: localize("chat.activity.thought_for"), seconds)
    }

    /// The live status line's activity: reasoning while a reasoning entry is open, otherwise the
    /// phase's own wording (`ChatRunPhase.statusText` keeps compaction, retry and stop).
    static func statusKey(phase: ChatRunPhase, steps: [AgentRunStep]) -> String? {
        switch phase {
        case .compacting, .retryWaiting, .cancelling, .idle: return nil
        case .preparing: return "chat.activity.preparing"
        case .executingTools: return "chat.activity.using_tools"
        case .streaming:
            let reasoning = steps.last(where: { $0.kind == .thinking })?.status == .running
            return reasoning ? "chat.activity.thinking" : "chat.activity.writing"
        }
    }

    /// Output tokens so far, compact ("1.2k tokens"), for the live status line.
    static func tokenText(_ outputTokens: Int, localize: (String) -> String) -> String? {
        guard outputTokens > 0 else { return nil }
        let value = outputTokens >= 1_000
            ? (Double(outputTokens) / 1_000).formatted(.number.precision(.fractionLength(1))) + "k"
            : String(outputTokens)
        return String(format: localize("chat.activity.tokens"), value)
    }
}
