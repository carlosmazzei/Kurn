import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
@testable import Kurn

struct QuestionFile: Decodable { let questions: [KnowledgeAskEvalFiles.Question] }
struct Given: Decodable { let question: String, variant: String, text: String, tools: [String], input: Int, output: Int, cost: Double?, documents: Int, model: String }

let arguments = CommandLine.arguments, corpus = URL(fileURLWithPath: arguments[2])
let asked = try KnowledgeAskEvalFiles.questions(in: corpus)
func question(_ id: String) -> KnowledgeAskEvalFiles.Question { asked.first { $0.id == id }! }
func fixture(_ name: String) throws -> KnowledgeAskEvalFixture { try KnowledgeAskEvalFiles.fixture(name, in: corpus) }

switch arguments[1] {
case "plan": // corpus limit -> the questions the pipeline would take, and the summary requests of their meetings
    let limit = Int(arguments[3])!
    var groups: [[KnowledgeAskEvalFiles.Question]] = [], positions: [String: Int] = [:]
    for item in asked {
        let key = "\(item.kind)/\(item.language)"
        if let position = positions[key] { groups[position].append(item) } else { positions[key] = groups.count; groups.append([item]) }
    }
    var chosen: [KnowledgeAskEvalFiles.Question] = []
    for round in 0..<(groups.map(\.count).max() ?? 0) { for group in groups where round < group.count && chosen.count < limit { chosen.append(group[round]) } }
    var summaries: [JSONValue] = []
    for name in Set(chosen.map(\.fixture)).sorted() {
        let made = try fixture(name)
        for source in made.sources {
            let title = made.title(of: made.meetingID(of: source.id)!)
            let text = source.segments.map {
                "[\(ChatSourceToolText.duration(Double($0.startMs) / 1_000))] \($0.speaker ?? "Speaker"): \($0.text)"
            }.joined(separator: "\n")
            summaries.append(.object(["fixture": .string(name), "title": .string(name + "/" + title), "system": .string(SummaryPrompt.system(for: .general)),
                                      "user": .string("Meeting title: \(title)\n\nTranscript:\n\(text)")]))
        }
    }
    try write(.object(["questions": .array(chosen.map { .object(["id": .string($0.id), "fixture": .string($0.fixture)]) }), "summaries": .array(summaries)]))
case "extract": // corpus fixture model records -> completion requests, then how much of the golden claims was found
    do {
        let made = try fixture(arguments[3])
        let compiled = try await extracted(made, model: arguments[4], records: arguments[5], isReplayOnly: false)
        try write(.object(["outcome": .object(["lines": .array(compiled.lines(fixture: made.id).map { .string($0) }),
                                               "failed": .array(compiled.failedMeetings.map { .string($0) })])]))
    } catch {
        try write(.object(["failure": .string("\(error)")]))
    }
case "ask": // corpus question variant summaries model [extraction records, their model] -> model requests, then the outcome
    let item = question(arguments[3])
    do {
        var held = try fixture(item.fixture)
        if arguments[4] == "extracted_plus_sources" {
            held.extracted = try await extracted(held, model: arguments[8], records: arguments[7], isReplayOnly: true)
        }
        let made = try await setup(held, variant: arguments[4], summaries: load(arguments[5]))
        try write(.object(["outcome": try await ask(item, made, model: arguments[6])]))
    } catch {
        try write(.object(["failure": .string("\(error)")]))
    }
case "grade": // corpus answers verdicts judge -> a result line, or the judge prompt it still needs
    let judge = arguments[5]
    let verdicts = load(arguments[4])
    for line in try String(contentsOfFile: arguments[3], encoding: .utf8).split(separator: "\n") {
        let given = try JSONDecoder().decode(Given.self, from: Data(line.utf8)), item = question(given.question), made = try fixture(item.fixture)
        var verdict: KnowledgeAskEvalRunner.Verdict, grader = "judge"
        let key = given.variant + "/" + given.question
        if !item.mustRefuse, let keys = item.answerKeys, Set(keys.keys) == Set(item.expected),
           KnowledgeAnswerKey.settles(given.text, expected: keys, tempting: made.temptingKeys(item.forbidden)) {
            verdict = .init(stated: item.expected, unsupported: 0, declined: false)
            grader = "key"
        } else if let reply = verdicts[key], let read = KnowledgeAskEvalRunner.verdict(
            from: reply, transcript: KnowledgeAskEvalRunner.judgedTranscript(for: item, fixture: made).text) {
            verdict = read
        } else {
            try write(.object(["needs": .string(key), "system": .string(KnowledgeAskEvalRunner.judgeInstructions),
                               "prompt": .string(KnowledgeAskEvalRunner.judgePrompt(item, answer: given.text, fixture: made))]))
            continue
        }
        let cited = KnowledgeAnswerCitations.cited(in: given.text, meetings: made.citationMeetings, citable: Set(item.citable))
        let score = KnowledgeAnswerScorer.score(
            .init(stated: Set(verdict.stated), unsupportedClaims: verdict.unsupported, refused: verdict.declined, cited: cited),
            against: .init(expected: Set(item.expected), forbidden: Set(item.forbidden.map { "!\($0)" }), mustRefuse: item.mustRefuse,
                           citable: Set(item.citable), evidence: made.evidenceSegments(for: item.expected)), resolvable: made.segmentKeys)
        try write(.object(["result": .object([
            "variant": .string(given.variant), "question": .string(item.id), "fixture": .string(item.fixture), "language": .string(item.language),
            "kind": .string(item.kind), "traits": .array((item.traits ?? []).map { .string($0) }), "model": .string(given.model), "judge": .string(judge),
            "gradedBy": .string(grader), "correct": .bool(score.isCorrect), "claimsCited": .bool(score.claimsCited),
            "refusalHonoured": .bool(score.refusalHonoured), "precision": .number(score.precision), "recall": .number(score.recall),
            "forbiddenStated": .number(Double(score.forbiddenStated)), "toolCalls": .number(Double(given.tools.count)),
            "inputTokens": .number(Double(given.input)), "outputTokens": .number(Double(given.output)), "costUSD": given.cost.map { .number($0) } ?? .null,
            "documents": item.asksForDocument ? .number(Double(given.documents)) : .null,
        ]), "claims": .string(made.judgeTable(expected: item.expected, forbidden: item.forbidden)), "answer": .string(given.text),
            "stated": .array(verdict.stated.map { .string($0) }), "cited": .array(cited.sorted().map { .string($0) })]))
    }
default: fatalError("unknown command")
}
