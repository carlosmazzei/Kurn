import AgentHarness
import Foundation
import KurnKnowledge
@testable import Kurn

/// K7.0: the content-free `[ask-eval]` lines, and the `[ask-eval-debug]` ones that hold an answer on request.
extension KnowledgeAskEvalRunner {
    // MARK: Report

    /// The corpus a run measured: each fixture the questions use, with its meetings and segments, so a log always says what was read.
    /// Fixture IDs name the generator version and seed, never content.
    static func corpusLine(_ fixtures: [KnowledgeAskEvalFixture]) -> String {
        let parts = fixtures.sorted { $0.id < $1.id }.map { fixture in
            "\(fixture.id)(meetings=\(fixture.sources.count),segments=\(fixture.sources.reduce(0) { $0 + $1.segments.count }))"
        }
        return "[ask-eval] corpus=\(parts.joined(separator: ";"))"
    }

    /// The answer, the claims it was graded against and the verdict, one line each under a prefix that is not
    /// `[ask-eval]`, so no line of an answer can pass for a result line and the summaries read as before.
    static func debugLines(_ observation: Observation, maximumAnswerCharacters: Int = 6_000) -> [String] {
        guard let record = observation.debugRecord else { return [] }
        let prefix = "[ask-eval-debug] variant=\(observation.variant.rawValue) question=\(observation.questionID) | "
        func block(_ title: String, _ text: String) -> [String] {
            ["\(prefix)\(title)"] + text.split(separator: "\n", omittingEmptySubsequences: false).map { "\(prefix)  \($0)" }
        }
        let verdict = record.verdict
        let answer = String(record.answer.prefix(maximumAnswerCharacters))
        return block("answer", answer + (record.answer.count > answer.count ? " …[cut]" : ""))
            + block("claims", record.claims)
            + ["\(prefix)verdict stated=\(verdict.stated.sorted()) unsupported=\(verdict.unsupported) declined=\(verdict.declined)"
               + " cited=\(verdict.cited.sorted())"]
            + verdict.contradictions.flatMap { block("contradicted", $0.claim + "\nby " + $0.quote) }
    }

    /// One content-free line: the question's ID and kind, the scores and the cost in tokens.
    static func line(_ observation: Observation) -> String {
        let score = observation.score
        func number(_ value: Double) -> String { String(format: "%.2f", value) }
        return "[ask-eval] variant=\(observation.variant.rawValue) question=\(observation.questionID) kind=\(observation.kind)"
            + " precision=\(number(score.precision)) recall=\(number(score.recall)) forbidden=\(score.forbiddenStated)"
            + " refusal_ok=\(score.refusalHonoured) cites_resolvable=\(score.citationsResolvable) cites_grounded=\(score.citationsGrounded)"
            + " claims_cited=\(score.claimsCited) correct=\(score.isCorrect) graded_by=\(observation.gradedBy.rawValue)"
            + (observation.documents.map { " documents=\($0)" } ?? "")
            + " tool_calls=\(observation.toolCalls) stop=\(observation.stop)"
            + (observation.toolNames.isEmpty ? "" : " tools=\(observation.toolNames.joined(separator: ","))")
            + " input_tokens=\(observation.answerTokens.inputTokens) output_tokens=\(observation.answerTokens.outputTokens)"
            + cacheMetrics([observation.answerTokens])
            + " judge_input_tokens=\(observation.judgeTokens.inputTokens) judge_output_tokens=\(observation.judgeTokens.outputTokens)"
            + (observation.estimatedCostUSD.map { " cost_usd=\(String(format: "%.4f", $0))" } ?? "")
            + (observation.failureClass.map { " failure_class=\($0.rawValue)" } ?? "")
    }

    static func summaryLine(_ variant: Variant, label: String, attempted: Int? = nil, _ observations: [Observation]) -> String {
        // Nothing scored is not a score of zero: say it, so an all-failed group does not read as 0.00 across the board.
        guard !observations.isEmpty else {
            return "[ask-eval] summary variant=\(variant.rawValue) group=\(label) questions=0"
                + (attempted.map { " attempted=\($0)" } ?? "") + " nothing_scored"
        }
        let summary = KnowledgeAnswerScorer.summary(observations.map(\.score))
        func number(_ value: Double) -> String { String(format: "%.2f", value) }
        return "[ask-eval] summary variant=\(variant.rawValue) group=\(label) questions=\(summary.questions)"
            + (attempted.map { " attempted=\($0)" } ?? "")
            + " precision=\(number(summary.precision)) recall=\(number(summary.recall)) forbidden=\(summary.forbiddenStated)"
            + " refusals_honoured=\(number(summary.refusalsHonoured)) cites_resolvable=\(number(summary.citationsResolvable))"
            + " cites_grounded=\(number(summary.citationsGrounded)) claims_cited=\(number(summary.claimsCited))"
            + efficiency(observations, costIsComplete: attempted.map { $0 == observations.count } ?? true)
    }

    /// What answering cost per question: tokens and tool calls, the estimated cost when every run priced one, and what a
    /// fully correct answer cost on average. Unknown cost is left out, never printed as zero, and so is a total that
    /// would leave out a question whose answer was paid for but never scored (`costIsComplete` false).
    static func efficiency(_ observations: [Observation], costIsComplete: Bool = true) -> String {
        guard !observations.isEmpty else { return "" }
        let count = observations.count
        let input = observations.map(\.answerTokens.inputTokens).reduce(0, +)
        let output = observations.map(\.answerTokens.outputTokens).reduce(0, +)
        let calls = observations.map(\.toolCalls).reduce(0, +)
        var text = " avg_tool_calls=\(String(format: "%.1f", Double(calls) / Double(count)))"
            + " avg_input_tokens=\(input / count) avg_output_tokens=\(output / count)"
            + cacheMetrics(observations.map(\.answerTokens))
        // The answer being right and its citations leading to the evidence are two results: one number for both hid which failed.
        let correct = observations.filter(\.score.isCorrect)
        text += " correct=\(correct.count) correct_cited=\(observations.filter(\.score.isCorrectAndCited).count)"
        let costs = observations.compactMap(\.estimatedCostUSD)
        if costIsComplete && costs.count == count {
            let total = costs.reduce(0, +)
            text += " cost_usd=\(String(format: "%.4f", total))"
            if !correct.isEmpty { text += " cost_per_correct_usd=\(String(format: "%.4f", total / Double(correct.count)))" }
        }
        return text
    }

    private static func cacheMetrics(_ usages: [AgentUsage]) -> String {
        let reads = usages.compactMap(\.cacheReadTokens)
        let writes = usages.compactMap(\.cacheWriteTokens)
        let readInput = usages.filter { $0.cacheReadTokens != nil }.reduce(0) { $0 + $1.inputTokens }
        let read = reads.reduce(0, +)
        var text = ""
        if !reads.isEmpty { text += " cache_read_tokens=\(read) cache_read_reported=\(reads.count)/\(usages.count)" }
        if !writes.isEmpty { text += " cache_write_tokens=\(writes.reduce(0, +)) cache_write_reported=\(writes.count)/\(usages.count)" }
        if readInput > 0 {
            text += " cache_read_ratio=\(String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), Double(read) / Double(readInput)))"
        }
        return text
    }
}
