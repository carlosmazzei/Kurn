import AgentHarness
import SwiftUI

/// The calls of one tool in a stretch as one line ("Read 3 transcripts · Budget review, Kickoff,
/// +1"). Tapping lists each call as its own row.
struct ChatToolGroupRow: View {
    let name: String
    let steps: [AgentRunStep]
    let meetingTitles: [UUID: String]
    let documentTitles: [UUID: String]
    @State private var expanded = false

    var body: some View {
        let status = ChatActivityPresentation.groupStatus(steps)
        let symbol = ChatStepPresentation(step: steps[0], meetingTitles: meetingTitles, documentTitles: documentTitles).symbol
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Button {
                expanded.toggle()
            } label: {
                ChatToolLine(symbol: symbol, title: title,
                             result: ChatActivityPresentation.groupResultLine(
                                steps, failed: NSLocalizedString("chat.step.failed", comment: "Tool failed"),
                                meetingTitles: meetingTitles, documentTitles: documentTitles),
                             status: status)
            }
            .buttonStyle(.plain)
            .accessibilityHint(NSLocalizedString("chat.activity.group.hint", comment: "Shows each call of the group"))
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(steps) { step in
                        ChatToolRow(step: step, result: ChatActivityPresentation.resultLine(step.outputSummary),
                                    meetingTitles: meetingTitles, documentTitles: documentTitles)
                    }
                }
                .padding(.leading, 26)
            }
        }
        .accessibilityIdentifier("chat.activity.tool_group")
    }

    /// Reads are counted by what was read, so the pages of one transcript are one transcript.
    private var title: String {
        let count = name.hasPrefix("read_")
            ? Set(steps.map { ChatActivityPresentation.target(of: $0, documentTitles: documentTitles) }).count
            : steps.count
        return ChatActivityPresentation.groupTitle(name: name, count: count) {
            NSLocalizedString($0, comment: "Grouped tool calls")
        }
    }
}
