import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
@testable import Kurn

/// K7.0: everything a run pays for, one JSON line each: the answers, the judge's verdicts, the summaries and the
/// extractions, plus each question's scores for `Tools/evaluation/ask_report.py`. A later run reads them back
/// (`KURN_ASK_EVAL_REPLAY`), so a run cut off by a timeout resumes, and a change to the grading or the report is measured on
/// the same answers without paying for them again. A saved answer says nothing about the app's code that produced it:
/// replaying is asked for, never automatic, and a change to the prompt, the tools or the search needs new answers.
/// Only synthetic meetings are ever asked about, so the file holds no real content; it holds no key either.
@MainActor
final class KnowledgeAskEvalRecords {
    struct Entry: Codable {
        let key: String
        var answer: KnowledgeAskEvalRunner.Answer?
        var verdict: KnowledgeAskEvalRunner.Verdict?
        var usage: AgentUsage?
        var summary: [SummarySection]?
        var extraction: KnowledgeAskEvalExtraction.Saved?
        var result: Result?
    }

    /// One scored question, flat, as the report reads it.
    struct Result: Codable, Equatable {
        let variant: String, question: String, fixture: String, language: String, kind: String
        let traits: [String]
        let model: String, judge: String, gradedBy: String
        let correct: Bool, claimsCited: Bool, refusalHonoured: Bool
        let precision: Double, recall: Double
        let forbiddenStated: Int, toolCalls: Int, inputTokens: Int, outputTokens: Int
        let costUSD: Double?
        let failureClass: String?
        /// Documents written, for a question that asked for one.
        let documents: Int?

        init(_ observation: KnowledgeAskEvalRunner.Observation, question: KnowledgeAskEvalFiles.Question, model: String, judge: String) {
            variant = observation.variant.rawValue
            self.question = question.id
            fixture = question.fixture
            language = question.language
            kind = question.kind
            traits = question.traits ?? []
            self.model = model
            self.judge = judge
            gradedBy = observation.gradedBy.rawValue
            correct = observation.score.isCorrect
            claimsCited = observation.score.claimsCited
            refusalHonoured = observation.score.refusalHonoured
            precision = observation.score.precision
            recall = observation.score.recall
            forbiddenStated = observation.score.forbiddenStated
            toolCalls = observation.toolCalls
            inputTokens = observation.answerTokens.inputTokens
            outputTokens = observation.answerTokens.outputTokens
            costUSD = observation.estimatedCostUSD
            failureClass = observation.failureClass?.rawValue
            documents = observation.documents
        }
    }

    private var saved: [String: Entry] = [:]
    private let output: FileHandle?
    /// Nothing may be paid for: a step with no record is `EvalError.notRecorded`.
    let isReplayOnly: Bool
    /// How many steps came from the records and how many were paid for.
    private(set) var replayed = 0
    private(set) var paid = 0

    /// Keeps nothing and finds nothing.
    init() {
        output = nil
        isReplayOnly = false
    }

    init(replaying: [URL], writingTo destination: URL?, isReplayOnly: Bool = false) throws {
        for url in replaying {
            // A run killed while writing leaves half a line: what is whole before and after it still counts.
            for line in try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")) {
                if let entry = try? JSONDecoder().decode(Entry.self, from: line), entry.result == nil { saved[entry.key] = entry }
            }
        }
        if let destination {
            guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
                throw KnowledgeAskEvalRunner.EvalError.invalidInput("output")
            }
            output = try FileHandle(forWritingTo: destination)
        } else {
            output = nil
        }
        self.isReplayOnly = isReplayOnly
    }

    /// One identity from everything the step's result depends on, however long its parts are.
    static func key(_ step: String, _ parts: [String]) -> String {
        let text = parts.map { "\($0.utf8.count):\($0)" }.joined(separator: "|")
        return "\(step)-\(KnowledgeAskEvalFixture.digest(Data(text.utf8)).prefix(32))"
    }

    private func write(_ entry: Entry) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let output, let line = try? encoder.encode(entry) else { return }
        do {
            try output.write(contentsOf: line + Data("\n".utf8))
        } catch {
            print("[ask-eval] records_write_failed=\(error.publicLogCode)")
        }
    }

    /// The saved value for `key`, else what `make` pays for, written before it is returned. A replayed one is written too, so
    /// the new file is complete on its own.
    private func value<T>(_ key: String, read: (Entry) -> T?, entry: (T) -> Entry, make: () async throws -> T) async throws -> T {
        if let found = saved[key].flatMap(read) {
            replayed += 1
            write(entry(found))
            return found
        }
        guard !isReplayOnly else { throw KnowledgeAskEvalRunner.EvalError.notRecorded }
        let made = try await make()
        paid += 1
        saved[key] = entry(made)
        write(entry(made))
        return made
    }

    func answer(_ key: String, make: () async throws -> KnowledgeAskEvalRunner.Answer) async throws -> KnowledgeAskEvalRunner.Answer {
        try await value(key, read: \.answer, entry: { Entry(key: key, answer: $0) }, make: make)
    }

    func verdict(_ key: String, make: () async throws -> (verdict: KnowledgeAskEvalRunner.Verdict, usage: AgentUsage))
        async throws -> (verdict: KnowledgeAskEvalRunner.Verdict, usage: AgentUsage) {
        try await value(key, read: { entry in entry.verdict.map { (verdict: $0, usage: entry.usage ?? AgentUsage()) } },
                        entry: { Entry(key: key, verdict: $0.verdict, usage: $0.usage) }, make: make)
    }

    func summary(_ key: String, make: () async throws -> [SummarySection]) async throws -> [SummarySection] {
        try await value(key, read: \.summary, entry: { Entry(key: key, summary: $0) }, make: make)
    }

    func extraction(_ key: String, make: () async throws -> KnowledgeAskEvalExtraction.Saved) async throws -> KnowledgeAskEvalExtraction.Saved {
        try await value(key, read: \.extraction, entry: { Entry(key: key, extraction: $0) }, make: make)
    }

    func save(result: Result) {
        write(Entry(key: "result-\(result.variant)-\(result.question)", result: result))
    }
}
