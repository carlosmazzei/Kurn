import AgentHarness
import Foundation
import Testing
@testable import Kurn

/// The run as the chat shows it: reasoning, narration and tool calls in order, technical steps
/// kept apart, and the live status line's wording.
struct ChatActivityPresentationTests {
    private func step(_ kind: AgentRunStep.Kind, _ status: AgentRunStep.Status = .finished,
                      configure: (inout AgentRunStep) -> Void = { _ in }) -> AgentRunStep {
        var step = AgentRunStep(kind: kind, status: status)
        configure(&step)
        return step
    }

    @Test func entriesFollowTheRunAndTechnicalStepsGoToDetails() {
        let context = step(.context) { $0.contextResolution = AgentContextResolution(contextWindowTokens: 1, source: .fixedFallback,
                                                                                      reason: .unknownModel) }
        let turn = step(.turn)
        let thinking = step(.thinking) {
            $0.text = "Which meetings?"
            $0.startedAt = Date(timeIntervalSince1970: 0)
            $0.finishedAt = Date(timeIntervalSince1970: 11.6)
        }
        let narration = step(.narration) { $0.text = "Searching." }
        let tool = step(.tool) { $0.toolName = "search"; $0.outputSummary = "\n  5 passages\nmore" }
        let empty = step(.narration) { $0.text = "" }
        let stop = step(.stop) { $0.stopReason = .completed }
        let limit = step(.stop) { $0.stopReason = .toolCallLimit }
        let activity = ChatActivityPresentation(steps: [context, turn, thinking, narration, tool, empty, stop, limit])

        #expect(activity.entries == [
            .thinking(id: thinking.id, text: "Which meetings?", seconds: 12, isRunning: false),
            .narration(id: narration.id, text: "Searching."),
            .tool(id: tool.id, step: tool, result: "5 passages"),
            .notice(id: limit.id, step: limit)
        ])
        #expect(activity.details == [context])
        #expect(!activity.isEmpty && ChatActivityPresentation(steps: [turn, stop]).isEmpty)
    }

    @Test func reasoningLabelsAndResultLines() {
        let localize: (String) -> String = { ["chat.activity.thought_for": "Thought for %d s"][$0] ?? $0 }
        #expect(ChatActivityPresentation.thinkingLabel(seconds: nil, isRunning: true, localize: localize) == "chat.activity.thinking")
        #expect(ChatActivityPresentation.thinkingLabel(seconds: 3, isRunning: false, localize: localize) == "Thought for 3 s")
        #expect(ChatActivityPresentation.thinkingLabel(seconds: nil, isRunning: false, localize: localize) == "chat.activity.reasoning")
        // A sub-second block still reads as one second.
        let quick = step(.thinking) { $0.startedAt = Date(timeIntervalSince1970: 0); $0.finishedAt = Date(timeIntervalSince1970: 0.2) }
        #expect(ChatActivityPresentation(steps: [quick]).entries.first == .thinking(id: quick.id, text: "", seconds: 1, isRunning: false))

        #expect(ChatActivityPresentation.resultLine(nil) == nil)
        #expect(ChatActivityPresentation.resultLine("  \n ") == nil)
        let long = String(repeating: "x", count: 200)
        #expect(ChatActivityPresentation.resultLine(long) == String(repeating: "x", count: ChatActivityPresentation.resultLineLimit) + "…")
    }

    @Test func theLiveStatusSaysWhatTheRunIsDoing() {
        let open = step(.thinking, .running)
        #expect(ChatActivityPresentation.statusKey(phase: .streaming, steps: [open]) == "chat.activity.thinking")
        #expect(ChatActivityPresentation.statusKey(phase: .streaming, steps: [step(.thinking)]) == "chat.activity.writing")
        #expect(ChatActivityPresentation.statusKey(phase: .preparing, steps: []) == "chat.activity.preparing")
        #expect(ChatActivityPresentation.statusKey(phase: .executingTools, steps: []) == "chat.activity.using_tools")
        for phase in [ChatRunPhase.compacting, .retryWaiting, .cancelling, .idle] {
            #expect(ChatActivityPresentation.statusKey(phase: phase, steps: [open]) == nil)
        }

        let localize: (String) -> String = { $0 == "chat.activity.tokens" ? "%@ tokens" : $0 }
        #expect(ChatActivityPresentation.tokenText(0, localize: localize) == nil)
        #expect(ChatActivityPresentation.tokenText(950, localize: localize) == "950 tokens")
        let thousands = ChatActivityPresentation.tokenText(1_234, localize: localize)
        #expect(thousands?.hasSuffix("k tokens") == true && thousands?.hasPrefix("1") == true)
    }

    @Test func reasoningAndNarrationStepsHaveTitles() {
        #expect(ChatStepPresentation(step: step(.thinking)).key == "chat.activity.reasoning")
        #expect(ChatStepPresentation(step: step(.narration)).key == "chat.activity.narration")
    }

    @Test func successiveCallsOfOneToolFoldIntoAGroup() {
        let first = UUID(), second = UUID(), third = UUID()
        func read(_ meeting: UUID) -> AgentRunStep {
            step(.tool) { $0.toolName = "read_transcript"; $0.arguments = .object(["meetingID": .string(meeting.uuidString)]) }
        }
        let reads = [read(first), read(second), read(third), read(first)]
        let search = step(.tool) { $0.toolName = "search" }
        let narration = step(.narration) { $0.text = "Now reading." }
        let activity = ChatActivityPresentation(steps: [search, narration] + reads + [search])
        #expect(activity.entries.count == 4 && activity.toolSteps.count == 6)
        guard case .toolGroup(let id, let name, let grouped) = activity.entries[2] else {
            Issue.record("expected a group"); return
        }
        #expect(id == reads[0].id && name == "read_transcript" && grouped == reads)

        let titles = [first: "Budget", second: "Kickoff", third: "Retro"]
        #expect(ChatActivityPresentation.groupResult(reads, meetingTitles: titles, documentTitles: [:]) == "Budget, Kickoff, +1")
        #expect(ChatActivityPresentation.groupResult(Array(reads.prefix(2)), meetingTitles: titles, documentTitles: [:])
                == "Budget, Kickoff")
        let unknown = [step(.tool) { $0.toolName = "x" }, step(.tool) { $0.toolName = "x" }]
        #expect(ChatActivityPresentation.groupResult(unknown, meetingTitles: [:], documentTitles: [:]) == nil)

        let localize: (String) -> String = { $0 == "chat.activity.group.read_transcript" ? "Read %d transcripts" : "%d \($0)" }
        #expect(ChatActivityPresentation.groupTitle(name: "read_transcript", count: 3, localize: localize) == "Read 3 transcripts")
        #expect(ChatActivityPresentation.groupTitle(name: "x", count: 2, localize: localize) == "2 chat.activity.group.other")
        #expect(ChatActivityPresentation.groupTitle(name: "get_entity", count: 2, localize: { $0 })
                == "chat.step.get_entity · 2×")

        #expect(ChatActivityPresentation.groupStatus([read(first), step(.tool, .failed)]) == .failed)
        #expect(ChatActivityPresentation.groupStatus([step(.tool, .failed), step(.tool, .running)]) == .running)
        #expect(ChatActivityPresentation.groupStatus(reads) == .finished)

        // A failure is said in words on the collapsed line, not by colour alone.
        let failing = [read(first), step(.tool, .failed) { $0.toolName = "read_transcript" }]
        #expect(ChatActivityPresentation.groupResultLine(failing, failed: "Failed", meetingTitles: titles, documentTitles: [:])
                == "Failed · Budget")
        #expect(ChatActivityPresentation.groupResultLine(unknown.map { var s = $0; s.status = .failed; return s }, failed: "Failed",
                                                         meetingTitles: [:], documentTitles: [:]) == "Failed")
        #expect(ChatActivityPresentation.groupResultLine(reads, failed: "Failed", meetingTitles: titles, documentTitles: [:])
                == "Budget, Kickoff, +1")
    }

    @Test func reasoningAndCallsFoldWithinAStretchAndNarrationEndsIt() {
        func thought(_ text: String, _ seconds: TimeInterval) -> AgentRunStep {
            step(.thinking) {
                $0.text = text
                $0.startedAt = Date(timeIntervalSince1970: 0)
                $0.finishedAt = Date(timeIntervalSince1970: seconds)
            }
        }
        let search = step(.tool) { $0.toolName = "search" }
        let read = step(.tool) { $0.toolName = "read_transcript" }
        let again = step(.tool) { $0.toolName = "search" }
        let narration = step(.narration) { $0.text = "Comparing." }
        let later = step(.tool) { $0.toolName = "search" }
        let first = thought("a", 2)
        let activity = ChatActivityPresentation(steps: [first, search, thought("b", 3), read, again, narration, later])

        #expect(activity.entries == [
            .thinking(id: first.id, text: "a\n\nb", seconds: 5, isRunning: false),
            .toolGroup(id: search.id, name: "search", steps: [search, again]),
            .tool(id: read.id, step: read, result: nil),
            .narration(id: narration.id, text: "Comparing."),
            .tool(id: later.id, step: later, result: nil)
        ])
        #expect(activity.toolSteps.count == 4)
    }

    private let summaryStrings: (String) -> String = {
        ["chat.activity.thought_for": "Thought for %d s", "chat.activity.reasoning": "Reasoning",
         "chat.activity.summary.search.one": "Searched once", "chat.activity.summary.search.many": "Searched %d×",
         "chat.activity.summary.transcripts.one": "Read 1 transcript",
         "chat.activity.summary.transcripts.many": "Read %d transcripts",
         "chat.activity.summary.documents_written.one": "Wrote 1 document",
         "chat.activity.summary.failed.one": "1 failed", "chat.activity.summary.seconds": "%d s"][$0] ?? $0
    }

    @Test func aFinishedRunSaysWhatItDid() {
        func read(_ meeting: String) -> AgentRunStep {
            step(.tool) { $0.toolName = "read_transcript"; $0.arguments = .object(["meetingID": .string(meeting)]) }
        }
        let search = step(.tool) { $0.toolName = "search" }
        let knowledge = step(.tool) { $0.toolName = "search_knowledge" }
        // Two pages of one transcript are one transcript.
        let steps = [search, read("A"), read("a"), read("b"), knowledge]
        #expect(ChatActivityPresentation(steps: steps).summary(duration: 11.6, localize: summaryStrings)
                == "Searched 2× · Read 2 transcripts · 12 s")

        let entity = step(.tool) { $0.toolName = "get_entity" }
        let failed = step(.tool, .failed) { $0.toolName = "read_transcript" }
        #expect(ChatActivityPresentation(steps: [search, read("a"), entity, failed]).summary(duration: nil, localize: summaryStrings)
                == "Searched once · Read 1 transcript · +1 · 1 failed")
        #expect(ChatActivityPresentation(steps: [failed]).summary(duration: nil, localize: summaryStrings) == "1 failed")

        // A document created and then appended to is one document.
        let document = UUID()
        let create = step(.tool) { $0.toolName = "create_document"; $0.arguments = .object(["title": .string("Minutes")]) }
        let append = step(.tool) {
            $0.toolName = "append_to_document"
            $0.arguments = .object(["document_id": .string(document.uuidString)])
        }
        #expect(ChatActivityPresentation(steps: [create, append])
            .summary(duration: nil, documentTitles: [document: "Minutes"], localize: summaryStrings) == "Wrote 1 document")
    }

    @Test func aRunWithoutCallsSaysItReasonedOrNothing() {
        let timed = step(.thinking) {
            $0.startedAt = Date(timeIntervalSince1970: 0)
            $0.finishedAt = Date(timeIntervalSince1970: 5)
        }
        #expect(ChatActivityPresentation(steps: [timed]).summary(duration: 9, localize: summaryStrings) == "Thought for 5 s")
        #expect(ChatActivityPresentation(steps: [step(.thinking)]).summary(duration: nil, localize: summaryStrings) == "Reasoning")
        #expect(ChatActivityPresentation(steps: [step(.narration) { $0.text = "x" }])
            .summary(duration: 1, localize: summaryStrings) == nil)
    }

    @Test func theLiveLineNamesTheCallUnderWay() {
        let running = step(.tool, .running) { $0.toolName = "search"; $0.arguments = .object(["query": .string("budget")]) }
        let localize: (String) -> String = { $0 == "chat.step.search" ? "Searching %@" : $0 }
        func title(_ phase: ChatRunPhase, _ steps: [AgentRunStep]) -> String? {
            ChatActivityPresentation.liveTitle(phase: phase, steps: steps, meetingTitles: [:], documentTitles: [:], localize: localize)
        }
        #expect(title(.executingTools, [running]) == "Searching budget")
        #expect(title(.executingTools, [step(.tool)]) == "chat.activity.using_tools")
        #expect(title(.cancelling, [running]) == nil)
    }
}
