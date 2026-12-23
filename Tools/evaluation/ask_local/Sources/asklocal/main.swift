import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
@testable import Kurn

/// The meetings of one fixture behind the app's own source tools, as `LibraryChatSourceReader` shows them; search is the
/// lexical half of the hybrid search over `TranscriptChunker` passages, as in the evaluation on a simulator.
struct FixtureReader: ChatSourceReader {
    let fixture: KnowledgeAskEvalFixture
    let summaries: [String: String]
    let chunks: [ChatSourcePassage]

    init(_ fixture: KnowledgeAskEvalFixture, summaries: [String: String]) {
        self.fixture = fixture
        self.summaries = summaries
        chunks = fixture.sources.flatMap { source -> [ChatSourcePassage] in
            guard let id = fixture.meetingID(of: source.id) else { return [] }
            return TranscriptChunker.chunk([.init(recordingID: id, offset: 0, segments: Self.segments(source))]).map {
                ChatSourcePassage(meetingID: id, timestamp: $0.startTime, speaker: $0.speakerLabel, text: $0.text)
            }
        }
    }

    static func segments(_ source: KnowledgeAskEvalFixture.Source) -> [TranscriptSegment] {
        source.segments.map {
            TranscriptSegment(speakerLabel: $0.speaker ?? "Speaker", startTime: Double($0.startMs) / 1_000,
                              endTime: Double($0.endMs) / 1_000, text: $0.text)
        }
    }

    private func source(_ id: UUID) -> KnowledgeAskEvalFixture.Source? { fixture.sources.first { fixture.meetingID(of: $0.id) == id } }

    private func spoken(_ id: UUID) -> [ChatSourcePassage] {
        (source(id)?.segments ?? []).map {
            ChatSourcePassage(meetingID: id, timestamp: Double($0.startMs) / 1_000, speaker: $0.speaker ?? "Speaker", text: $0.text)
        }
    }

    func summary(_ id: UUID) -> String? { summaries[fixture.id + "/" + fixture.title(of: id)].map { text in
        let sections = (try? SummaryMarkdown.sections(from: text)) ?? []
        return sections.map { section in
            ([section.title.isEmpty ? nil : "## \(section.title)", section.body.isEmpty ? nil : section.body].compactMap { $0 }
                + section.items.map { "- \($0)" }).joined(separator: "\n")
        }.joined(separator: "\n\n")
    } }

    func listSources() async throws -> [ChatSource] {
        fixture.sources.compactMap { source in
            guard let id = fixture.meetingID(of: source.id) else { return nil }
            return ChatSource(id: id, title: fixture.title(of: id), date: KnowledgeAskEvalFixture.instant(source.recordedAt) ?? Date(timeIntervalSince1970: 0),
                              duration: Double(source.segments.map(\.endMs).max() ?? 0) / 1_000,
                              availability: .init(summary: summary(id) != nil))
        }
    }

    func search(query: String, meetingIDs: Set<UUID>, limit: Int) async throws -> [ChatSourcePassage] {
        let pool = chunks.filter { meetingIDs.contains($0.meetingID) }
        return HybridSearchRanking.bm25Order(query: query, texts: pool.map(\.text)).prefix(min(max(limit, 1), 100)).map {
            pool[$0].attributingTurns(from: spoken(pool[$0].meetingID))
        }
    }

    func readTranscript(meetingID: UUID, offset: Int, limit: Int) async throws -> ChatTranscriptPage {
        let passages = spoken(meetingID)
        return ChatTranscriptPage(passages: Array(passages.dropFirst(max(0, offset)).prefix(min(max(limit, 0), 50))), total: passages.count)
    }

    func readSummary(meetingID: UUID) async throws -> String? { summary(meetingID) }
    func listAttachments(meetingID: UUID) async throws -> [ChatSourceAttachment] { [] }
    func readAttachment(meetingID: UUID, attachmentID: UUID) async throws -> String? { nil }

    /// `ChatWorkloadEstimator` over the same parts.
    var workload: AgentWorkload {
        var units = 0, pages = 0
        for source in fixture.sources {
            let bytes = source.segments.reduce(0) { $0 + $1.text.utf8.count }
            units += 1
            pages += max(1, max((bytes + 7_999) / 8_000, (source.segments.count + 49) / 50))
            if let id = fixture.meetingID(of: source.id), let text = summary(id) {
                units += 1
                pages += max(1, (text.utf8.count + 7_999) / 8_000)
            }
        }
        return AgentWorkload(sourceCount: fixture.sources.count, readableParts: units, estimatedReadPages: pages)
    }
}

struct Setup {
    let fixture: KnowledgeAskEvalFixture
    let reader: FixtureReader
    let tools: [AgentTool]
    let workspace: ChatDocumentWorkspace
    let system: String
    let limits: AgentLimits
}

@MainActor
func setup(_ fixture: KnowledgeAskEvalFixture, variant: String, summaries: [String: String]) async throws -> Setup {
    let reader = FixtureReader(fixture, summaries: summaries), workspace = ChatDocumentWorkspace(), provider = AIProvider.anthropic
    let offersKnowledge = variant == "knowledge_plus_sources"
    let scope = ChatSourceScope(kind: .meetings, selectedIDs: fixture.meetingIDs,
                                parts: offersKnowledge ? [.transcript, .summary, .attachments, .knowledge] : [.transcript, .summary])
    let today = fixture.today
    var tools = ChatSourceTools.make(reader: reader, allowedMeetingIDs: fixture.meetingIDs, scope: scope) + ChatDocumentTools.make(workspace: workspace)
    var brief: String?
    if offersKnowledge {
        let source = KnowledgeAskEvalRunner.knowledgeSource(fixture: fixture, provider: provider)
        tools += ChatKnowledgeTools.make(source: source, meetings: fixture.meetingIDs, provider: provider, now: { today })
        brief = await ChatKnowledgeBrief.text(source: source, meetings: fixture.meetingIDs, provider: provider)
    }
    let system = try HarnessChatService.system(artifacts: [], knowledge: offersKnowledge, brief: brief, now: today, timeZone: .gmt,
                                               locale: Locale(identifier: "en_US")).text
    return Setup(fixture: fixture, reader: reader, tools: tools, workspace: workspace, system: system,
                 limits: AgentBudgetPlanner.limits(for: reader.workload))
}
func write(_ value: JSONValue) throws { FileHandle.standardOutput.write(Data((try value.encodedString() + "\n").utf8)) }
func load(_ path: String) -> [String: String] {
    (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: URL(fileURLWithPath: path)))) ?? [:]
}

/// A Model Context Protocol server over stdio: the run's tools, each call and result kept in a log.
@MainActor
func serve(_ made: Setup, log: URL) async throws {
    var calls: [JSONValue] = []
    func save() async throws {
        let documents = await made.workspace.snapshot()
        try JSONValue.object(["calls": .array(calls), "documents": .array(documents.map {
            .object(["title": .string($0.title), "markdown": .string($0.markdown)])
        })]).encodedString().write(to: log, atomically: true, encoding: .utf8)
    }
    try await save()
    while let line = readLine() {
        guard case .object(let message)? = try? JSONValue.parse(line), case .string(let method)? = message["method"], let id = message["id"] else { continue }
        var result: JSONValue = .object([:])
        var parameters: [String: JSONValue] = [:]
        if case .object(let given)? = message["params"] { parameters = given }
        switch method {
        case "initialize":
            result = .object(["protocolVersion": parameters["protocolVersion"] ?? .string("2025-06-18"), "capabilities": .object(["tools": .object([:])]),
                              "serverInfo": .object(["name": .string("kurn"), "version": .string("1")])])
        case "tools/list":
            result = .object(["tools": .array(made.tools.map {
                .object(["name": .string($0.spec.name), "description": .string($0.spec.description), "inputSchema": $0.spec.inputSchema])
            })])
        case "tools/call":
            guard case .string(let name)? = parameters["name"], let tool = made.tools.first(where: { $0.spec.name == name }) else { continue }
            let arguments = parameters["arguments"] ?? .object([:])
            var output: AgentToolOutput
            if calls.count >= made.limits.maxToolCalls {
                output = AgentToolOutput(content: "Tool call limit reached. Answer now from what you have gathered.", summary: "limit", isError: true)
            } else if name == "update_document" {
                output = AgentToolOutput(content: "The person declined this change.", summary: "declined", isError: true)
            } else {
                output = try await tool.execute(arguments)
            }
            calls.append(.object(["name": .string(name), "arguments": arguments, "failed": .bool(output.isError), "output": .string(output.content)]))
            try await save()
            result = .object(["content": .array([.object(["type": .string("text"), "text": .string(output.content)])]), "isError": .bool(output.isError)])
        default: break
        }
        try write(.object(["jsonrpc": .string("2.0"), "id": id, "result": result]))
    }
}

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
case "setup": // corpus question variant summaries
    let item = question(arguments[3])
    let made = try await setup(try fixture(item.fixture), variant: arguments[4], summaries: load(arguments[5]))
    let earlier = item.earlier.map { "(Earlier in this conversation the person asked: \($0.question)\nand you answered: \($0.answer))\n\n" } ?? ""
    try write(.object(["system": .string(made.system), "prompt": .string(earlier + item.question), "maxTurns": .number(Double(made.limits.maxTurns)),
                       "maxToolCalls": .number(Double(made.limits.maxToolCalls)), "tools": .array(made.tools.map { .string($0.spec.name) })]))
case "serve": // corpus question variant summaries log
    let made = try await setup(try fixture(question(arguments[3]).fixture), variant: arguments[4], summaries: load(arguments[5]))
    try await serve(made, log: URL(fileURLWithPath: arguments[6]))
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
