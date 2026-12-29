import AgentHarness
import KurnCore
import SwiftUI

/// A reply's activity as one block, closed by default: a single line that follows the run while it
/// works ("Reading transcript of Kickoff") and says what it did once done ("Searched 2× · Read 3
/// transcripts · 12 s"). Tapping opens the timeline of reasoning, narration and tool calls. The
/// grouping and wording live in `ChatActivityPresentation`.
struct ChatStepTimelineView: View {
    let steps: [AgentRunStep]
    let meetingTitles: [UUID: String]
    let documentTitles: [UUID: String]
    /// Set while the reply is running.
    var live: ChatLiveStatus?
    /// How long the finished reply took.
    var duration: TimeInterval?
    @State private var showsDetails = false
    @State private var expanded = false

    var body: some View {
        let activity = ChatActivityPresentation(steps: steps)
        if live != nil || !activity.isEmpty {
            let summary = activity.summary(duration: duration, documentTitles: documentTitles, localize: localize)
                ?? (activity.entries.isEmpty ? localize("chat.activity.reply") : nil)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if let live {
                    liveHeader(live, activity: activity)
                } else if let summary {
                    summaryButton(summary)
                }
                // Narration without an activity summary stays readable in place.
                if live != nil ? expanded : expanded || summary == nil {
                    timeline(activity)
                }
            }
        }
    }

    private func localize(_ key: String) -> String { NSLocalizedString(key, comment: "Agent activity") }

    private func liveHeader(_ status: ChatLiveStatus, activity: ChatActivityPresentation) -> some View {
        Button {
            expanded.toggle()
        } label: {
            ChatRunStatusLine(status: status, steps: steps, meetingTitles: meetingTitles, documentTitles: documentTitles,
                              isExpanded: activity.entries.isEmpty ? nil : expanded)
                .frame(minHeight: Theme.Metrics.touchTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(activity.entries.isEmpty)
        .accessibilityHint(activity.entries.isEmpty ? "" : localize("chat.activity.summary.hint"))
        .accessibilityIdentifier("chat.activity.live")
    }

    private func summaryButton(_ summary: String) -> some View {
        Button {
            expanded.toggle()
        } label: {
            HStack(spacing: Theme.Spacing.label) {
                Image(systemName: "sparkle")
                    .font(Theme.caption)
                    .accessibilityHidden(true)
                Text(summary)
                    .font(Theme.footnote)
                    .multilineTextAlignment(.leading)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(Theme.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Theme.textSecondary)
            .frame(minHeight: Theme.Metrics.touchTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(localize("chat.activity.summary.hint"))
        .accessibilityIdentifier("chat.activity.summary")
    }

    private func timeline(_ activity: ChatActivityPresentation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            entries(activity)
            if live == nil {
                if steps.last(where: { $0.kind == .stop })?.stopReason == .completed, !activity.entries.isEmpty {
                    Label(localize("chat.step.stop.completed"), systemImage: "checkmark.circle")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(minHeight: 32, alignment: .leading)
                }
                if !activity.details.isEmpty { details(activity) }
            }
        }
        .padding(.leading, Theme.Spacing.m)
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.separator).frame(width: 2).accessibilityHidden(true)
        }
    }

    private func entries(_ activity: ChatActivityPresentation) -> some View {
        ForEach(activity.entries) { entry in
            switch entry {
            case .thinking(_, let text, let seconds, let running):
                ChatThinkingRow(text: text, seconds: seconds, isRunning: running)
            case .narration(_, let text):
                ChatNarrationRow(text: text)
            case .tool(_, let step, let result):
                ChatToolRow(step: step, result: result, meetingTitles: meetingTitles, documentTitles: documentTitles)
            case .toolGroup(_, let name, let grouped):
                ChatToolGroupRow(name: name, steps: grouped, meetingTitles: meetingTitles, documentTitles: documentTitles)
            case .notice(_, let step):
                ChatNoticeRow(step: step, meetingTitles: meetingTitles, documentTitles: documentTitles)
                    .frame(minHeight: 32, alignment: .leading)
            }
        }
    }

    private func details(_ activity: ChatActivityPresentation) -> some View {
        DisclosureGroup(isExpanded: $showsDetails) {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                if !steps.contains(where: { $0.contextResolution != nil }) {
                    Text(NSLocalizedString("chat.context.unknown", comment: "Legacy context origin"))
                        .font(Theme.caption)
                }
                ForEach(activity.details) { step in
                    ChatStepRow(step: step, meetingTitles: meetingTitles, documentTitles: documentTitles)
                }
            }
            .padding(.vertical, Theme.Spacing.xs)
        } label: {
            Text(NSLocalizedString("chat.activity.details", comment: "Technical details of a reply"))
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .frame(minHeight: Theme.Metrics.touchTarget, alignment: .leading)
        }
        // A disclosure label takes the app's tint; technical detail stays neutral.
        .tint(Theme.textTertiary)
        .accessibilityIdentifier("chat.activity.technical")
    }
}

/// One reasoning block: "Thinking…" with the text streaming beneath it, then "Thought for N s",
/// which expands to the full reasoning on tap. Reasoning a provider kept private shows the line alone.
private struct ChatThinkingRow: View {
    let text: String
    let seconds: Int?
    let isRunning: Bool
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var label: String {
        ChatActivityPresentation.thinkingLabel(seconds: seconds, isRunning: isRunning) {
            NSLocalizedString($0, comment: "Model reasoning")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.label) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: Theme.Spacing.label) {
                    Image(systemName: "sparkle")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .symbolEffect(.pulse, isActive: isRunning && !reduceMotion)
                        .accessibilityHidden(true)
                    Text(label)
                        .font(Theme.footnote.italic())
                        .foregroundStyle(Theme.textSecondary)
                    if !text.isEmpty, !isRunning {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(Theme.caption2)
                            .foregroundStyle(Theme.textTertiary)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: Theme.Metrics.touchTarget, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(text.isEmpty || isRunning)
            .accessibilityHint(text.isEmpty || isRunning ? ""
                               : NSLocalizedString("chat.activity.reasoning.hint", comment: "Shows or hides the reasoning"))
            if !text.isEmpty, isRunning || expanded {
                // While it streams, only the newest lines; expanded, all of it.
                Text(text)
                    .font(Theme.footnote.italic())
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(isRunning ? 2 : nil)
                    .truncationMode(.head)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, Theme.Spacing.group)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Theme.separator).frame(width: 2).accessibilityHidden(true)
                    }
            }
        }
        .accessibilityIdentifier("chat.activity.thinking")
    }
}

/// What the model said beside its tool calls ("I'll search the budget meetings").
private struct ChatNarrationRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Image(systemName: "text.bubble")
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.subheadline)
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Theme.Spacing.label)
        .accessibilityIdentifier("chat.activity.narration")
    }
}

/// A tool call on one line: its icon, what it did and its result beside it. Tapping shows the
/// arguments and the full result.
struct ChatToolRow: View {
    let step: AgentRunStep
    let result: String?
    let meetingTitles: [UUID: String]
    let documentTitles: [UUID: String]
    @State private var expanded = false

    private var presentation: ChatStepPresentation {
        ChatStepPresentation(step: step, meetingTitles: meetingTitles, documentTitles: documentTitles)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Button {
                expanded.toggle()
            } label: {
                ChatToolLine(symbol: presentation.symbol,
                             title: presentation.title { NSLocalizedString($0, comment: "Agent step") },
                             result: step.status == .failed ? NSLocalizedString("chat.step.failed", comment: "Tool failed") : result,
                             status: step.status)
            }
            .buttonStyle(.plain)
            .accessibilityHint(NSLocalizedString("chat.activity.tool.hint", comment: "Shows the tool's arguments and result"))
            if expanded {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    if let arguments = step.argumentsSummary { ChatStepDetail(key: "chat.steps.arguments", text: arguments) }
                    if let output = step.outputSummary { ChatStepDetail(key: "chat.steps.output", text: output) }
                }
                .padding(.leading, 26)
            }
        }
        .accessibilityIdentifier("chat.activity.tool")
    }
}

/// The one line of a call or a group of calls. A failure is said in words, not by colour alone.
struct ChatToolLine: View {
    let symbol: String
    let title: String
    let result: String?
    let status: AgentRunStep.Status

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Image(systemName: status == .failed ? "exclamationmark.circle" : symbol)
                .font(Theme.caption)
                .foregroundStyle(status == .failed ? Theme.destructive : Theme.textSecondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(title)
                .font(Theme.subheadline)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .layoutPriority(1)
            if let result {
                Text(result)
                    .font(Theme.caption)
                    .foregroundStyle(status == .failed ? Theme.destructive : Theme.textSecondary)
                    .lineLimit(1)
            }
            if status == .running {
                ProgressView()
                    .controlSize(.mini)
                    .accessibilityLabel(NSLocalizedString("chat.step.running", comment: "Running"))
            }
        }
        .frame(maxWidth: .infinity, minHeight: Theme.Metrics.touchTarget, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A compaction, or a limit the run reached, in its place in the sequence.
private struct ChatNoticeRow: View {
    let step: AgentRunStep
    let meetingTitles: [UUID: String]
    let documentTitles: [UUID: String]

    var body: some View {
        let presentation = ChatStepPresentation(step: step, meetingTitles: meetingTitles, documentTitles: documentTitles)
        Label(presentation.title { NSLocalizedString($0, comment: "Agent step") }, systemImage: presentation.symbol)
            .font(Theme.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A labelled, monospaced preview of a step's arguments or output.
private struct ChatStepDetail: View {
    let key: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(NSLocalizedString(key, comment: "Step detail")).font(Theme.captionEmphasized)
            Text(ChatStepPresentation.preview(text))
                .font(Theme.captionMonospaced)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ChatStepRow: View {
    let step: AgentRunStep
    let meetingTitles: [UUID: String]
    let documentTitles: [UUID: String]

    private var presentation: ChatStepPresentation {
        ChatStepPresentation(step: step, meetingTitles: meetingTitles, documentTitles: documentTitles)
    }

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if let resolution = step.contextResolution {
                    contextDetails(resolution)
                }
                if let diagnostic = step.diagnostic {
                    Text(ChatContextPresentation.diagnosticDetails(diagnostic) { NSLocalizedString($0, comment: "Harness metric") })
                        .font(Theme.caption)
                        .textSelection(.enabled)
                }
                if let arguments = step.argumentsSummary {
                    detail("chat.steps.arguments", text: arguments)
                }
                if let output = step.outputSummary { detail("chat.steps.output", text: output) }
                if let before = step.beforeTokens, let after = step.afterTokens {
                    Text(String(format: NSLocalizedString("chat.steps.compaction.detail", comment: "Context tokens"), before, after))
                        .font(Theme.caption)
                }
            }
            .padding(.leading, Theme.Spacing.xxl)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Image(systemName: step.status == .failed ? "exclamationmark.circle" : presentation.symbol)
                    .foregroundStyle(step.status == .failed ? Theme.destructive : Theme.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(presentation.title { NSLocalizedString($0, comment: "Agent step") })
                        .fixedSize(horizontal: false, vertical: true)
                    if step.status == .failed {
                        Text(NSLocalizedString("chat.step.failed", comment: "Tool failed"))
                            .font(Theme.captionEmphasized)
                            .foregroundStyle(Theme.textPrimary)
                    }
                }
                if step.status == .running {
                    ProgressView().accessibilityLabel(NSLocalizedString("chat.step.running", comment: "Running"))
                }
            }
            .font(Theme.subheadline)
            .foregroundStyle(Theme.textSecondary)
            .frame(minHeight: Theme.Metrics.touchTarget, alignment: .leading)
        }
        .tint(Theme.textSecondary)
        .accessibilityIdentifier("chat.step.\(step.id.uuidString)")
    }

    private func contextDetails(_ resolution: AgentHarness.AgentContextResolution) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(NSLocalizedString(ChatContextPresentation.sourceKey(resolution), comment: "Context origin"))
            if let refresh = resolution.metadataRefresh {
                Text(NSLocalizedString("chat.context.refresh.\(refresh.rawValue)", comment: "Metadata refresh outcome"))
            }
            Text(String(format: NSLocalizedString("chat.context.tokens", comment: "Context capacity"), resolution.contextWindowTokens))
            Text(NSLocalizedString("chat.context.kind.\(resolution.limitKind.rawValue)", comment: "Context limit kind"))
            if let fetchedAt = resolution.fetchedAt {
                Text(fetchedAt, format: .dateTime.year().month().day().hour().minute())
            }
            if let version = resolution.catalogVersion {
                Text(String(format: NSLocalizedString("chat.context.catalog_version", comment: "Catalog version"), version))
            }
            if let capabilities = resolution.capabilities {
                ForEach(ChatContextPresentation.capabilityLines(capabilities) {
                    NSLocalizedString($0, comment: "Model capability")
                }, id: \.self) { Text($0) }
            }
        }
        .font(Theme.caption)
        .textSelection(.enabled)
    }

    private func detail(_ key: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(NSLocalizedString(key, comment: "Step detail")).font(Theme.captionEmphasized)
            Text(ChatStepPresentation.preview(text))
                .font(Theme.captionMonospaced)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
