import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

/// K7.0: the evaluation around the model, end to end with scripted replies: answer keys, saved records, replay, the balanced
/// limit and the extracted knowledge. No provider is called.
@MainActor
struct KnowledgeAskEvalRunTests {
    private static let keyed = #","answerKeys":{"a1":["approved"]}"#
    private static let verdict = #"{"stated":["a1"],"contradicted":[],"declined":false}"#

    private func records(replaying: [URL] = [], to url: URL? = nil, only: Bool = false) throws -> KnowledgeAskEvalRecords {
        try KnowledgeAskEvalRecords(replaying: replaying, writingTo: url, isReplayOnly: only)
    }

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ask-eval-\(UUID().uuidString).jsonl")
    }

    @Test func aKeyedAnswerIsScoredWithoutTheJudgeAndCitedFromItsText() async throws {
        let fixture = try KnowledgeAskEvalTests.plantedFixture(meetings: 1, filler: 10)
        let question = try KnowledgeAskEvalTests.plantedQuestion(citable: ["m1/s2"], keys: Self.keyed)
        let judge = ChatAgentModel([AgentTurnResponse(text: Self.verdict)])
        var runner = KnowledgeAskEvalRunner(model: ChatAgentModel([AgentTurnResponse(text: "It was approved (m1, [0:01]).")]), judge: judge)
        let keyed = try await runner.run(question, variant: .closedBook, fixture: fixture)
        #expect(keyed.gradedBy == .key && keyed.score.isCorrectAndCited && keyed.score.citationsGrounded)
        #expect(await judge.requests.isEmpty)
        // Asked to, the judge grades it too, so the two can be compared.
        runner = KnowledgeAskEvalRunner(model: ChatAgentModel([AgentTurnResponse(text: "It was approved.")]), judge: judge)
        runner.usesAnswerKeys = false
        let judged = try await runner.run(question, variant: .closedBook, fixture: fixture)
        #expect(judged.gradedBy == .judge && judged.score.isCorrect && !judged.score.claimsCited)
        #expect(await judge.requests.count == 1)
    }

    @Test func aSavedRunIsReplayedWithoutAskingAnythingAgain() async throws {
        let first = temporaryFile(), second = temporaryFile()
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0) } }
        let fixture = try KnowledgeAskEvalTests.plantedFixture(meetings: 1, filler: 10)
        let question = try KnowledgeAskEvalTests.plantedQuestion(citable: ["m1/s2"])
        var runner = KnowledgeAskEvalRunner(model: ChatAgentModel([AgentTurnResponse(text: "Approved, m1/s2.")]),
                                            judge: ChatAgentModel([AgentTurnResponse(text: Self.verdict)]))
        runner.records = try records(to: first)
        let live = try await runner.run(question, variant: .closedBook, fixture: fixture)
        #expect(runner.records.paid == 2 && runner.records.replayed == 0)
        // A killed run leaves half a line; the whole ones still count.
        let handle = try FileHandle(forWritingTo: first)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"key":"answer-"#.utf8))
        try handle.close()

        let silent = ChatAgentModel()
        runner = KnowledgeAskEvalRunner(model: silent, judge: silent)
        runner.records = try records(replaying: [first], to: second, only: true)
        let again = try await runner.run(question, variant: .closedBook, fixture: fixture)
        #expect(again == live && runner.records.replayed == 2 && runner.records.paid == 0)
        #expect(await silent.requests.isEmpty)
        // The new file stands on its own.
        let copied = try records(replaying: [second], only: true)
        runner.records = copied
        #expect(try await runner.run(question, variant: .closedBook, fixture: fixture) == live)
        // Another variant was never asked, and a replay may not pay for it.
        await #expect(throws: KnowledgeAskEvalRunner.EvalError.notRecorded) {
            try await runner.run(question, variant: .fullTranscript, fixture: fixture)
        }
        let results = try String(contentsOf: second, encoding: .utf8).split(separator: "\n")
            .compactMap { try JSONDecoder().decode(KnowledgeAskEvalRecords.Entry.self, from: Data($0.utf8)).result }
        #expect(results.map(\.question) == ["q"] && results.first?.correct == true && results.first?.gradedBy == "judge")
    }

    @Test func aFollowUpIsAskedAfterItsEarlierExchangeAndJudgedWithIt() async throws {
        let question = try #require(try KnowledgeAskEvalFiles.questions(in: KnowledgeAskEvalFiles.corpus("written"))
            .first { $0.id == "en-game-patch-f-boat" })
        let earlier = try #require(question.earlier)
        #expect(KnowledgeAskEvalRunner.history(before: question).map(\.content) == [earlier.question, earlier.answer])
        let fixture = try KnowledgeAskEvalFiles.fixture(question.fixture, in: KnowledgeAskEvalFiles.corpus("written"))
        #expect(KnowledgeAskEvalRunner.judgePrompt(question, answer: "Marco.", fixture: fixture).contains(earlier.answer))
        let model = ChatAgentModel([AgentTurnResponse(text: "Marco did.")])
        let runner = KnowledgeAskEvalRunner(model: model, judge: ChatAgentModel())
        let library = try KnowledgeAskEvalLibrary(fixture)
        let observation = try await runner.run(question, variant: .knowledge, fixture: fixture, library: library)
        #expect(observation.gradedBy == .key && observation.score.isCorrect && observation.documents == nil)
        #expect(await model.requests.first?.messages.count == 3)
        let alone = try #require(try KnowledgeAskEvalFiles.questions().first)
        #expect(KnowledgeAskEvalRunner.history(before: alone).isEmpty)
    }

    @Test func aRequestedDocumentIsGradedByWhatTheRunWrote() async throws {
        let corpus = KnowledgeAskEvalFiles.corpus("written")
        let question = try #require(try KnowledgeAskEvalFiles.questions(in: corpus).first { $0.id == "en-night-bus-report" })
        let fixture = try KnowledgeAskEvalFiles.fixture(question.fixture, in: corpus)
        let arguments: JSONValue = .object(["title": .string("Night line trial"), "markdown": .string("Written only in the document: heron.")])
        let model = ChatAgentModel([
            AgentTurnResponse(text: "", toolCalls: [AgentToolCall(id: "1", name: "create_document", arguments: arguments,
                                                                    rawArguments: try arguments.encodedString())]),
            AgentTurnResponse(text: "The report is ready."),
        ])
        let judge = ChatAgentModel([AgentTurnResponse(text: #"{"stated":[],"contradicted":[],"declined":false}"#)])
        let observation = try await KnowledgeAskEvalRunner(model: model, judge: judge)
            .run(question, variant: .knowledge, fixture: fixture, library: KnowledgeAskEvalLibrary(fixture))
        #expect(observation.documents == 1 && KnowledgeAskEvalRunner.line(observation).contains(" documents=1"))
        let prompt = try #require(await judge.requests.first?.messages.last)
        #expect("\(prompt)".contains("Written only in the document: heron."), "the judge reads the document, not only the reply")
        #expect(KnowledgeAskEvalRunner.graded(reply: "Only this.", documents: []) == "Only this.")
    }

    @Test func aSavedAnswerIsNotReusedForOtherMeetings() throws {
        let one = try KnowledgeAskEvalTests.plantedFixture(meetings: 1, filler: 10)
        let two = try KnowledgeAskEvalTests.plantedFixture(meetings: 1, filler: 11)
        #expect(one.digest != two.digest && one.digest.count == 64)
        #expect(KnowledgeAskEvalRecords.key("answer", ["a", "bc"]) != KnowledgeAskEvalRecords.key("answer", ["ab", "c"]))
    }

    @Test func aSmallLimitTakesOneQuestionOfEachKindAndLanguageFirst() throws {
        let questions = try KnowledgeAskEvalFiles.questions(in: KnowledgeAskEvalFiles.corpus("written"))
        let groups = Set(questions.map { "\($0.kind)/\($0.language)" })
        let chosen = KnowledgeAskEvalRunner.balanced(questions, limit: groups.count)
        #expect(chosen.count == groups.count && Set(chosen.map { "\($0.kind)/\($0.language)" }) == groups)
        #expect(KnowledgeAskEvalRunner.balanced(questions, limit: nil).map(\.id) == questions.map(\.id))
        #expect(KnowledgeAskEvalRunner.balanced(questions, limit: 1).count == 1)
        #expect(Set(KnowledgeAskEvalRunner.balanced(questions, limit: questions.count - 1).map(\.id)).count == questions.count - 1)
    }

    @Test func theWrittenMeetingsSeedALibraryAndAKnowledgeRead() throws {
        let corpus = KnowledgeAskEvalFiles.corpus("written")
        for name in Set(try KnowledgeAskEvalFiles.questions(in: corpus).map(\.fixture)) {
            let fixture = try KnowledgeAskEvalFiles.fixture(name, in: corpus)
            #expect(!(try fixture.read(selection: nil)).pages.isEmpty)
            let library = try KnowledgeAskEvalLibrary(fixture)
            #expect(try library.context.fetchCount(FetchDescriptor<Meeting>()) == fixture.sources.count)
            #expect(fixture.citationMeetings.allSatisfy { !$0.passages.isEmpty })
        }
    }

    @Test func inputsAreCheckedBeforeAnyClientIsUsedAndAReplayNeedsNoKey() throws {
        #expect(try KnowledgeAskEvalRun(environment: [:]) == nil)
        #expect(throws: KnowledgeAskEvalRunner.EvalError.invalidInput("grading")) {
            try KnowledgeAskEvalRun(environment: ["KURN_ASK_EVAL_GRADING": "maybe"])
        }
        #expect(throws: KnowledgeAskEvalRunner.EvalError.invalidInput("replay")) {
            try KnowledgeAskEvalRun(environment: ["KURN_ASK_EVAL_REPLAY_ONLY": "1"])
        }
        let saved = temporaryFile()
        try Data().write(to: saved)
        defer { try? FileManager.default.removeItem(at: saved) }
        let run = try #require(try KnowledgeAskEvalRun(environment: [
            "KURN_ASK_EVAL_REPLAY_ONLY": "1", "KURN_ASK_EVAL_REPLAY": saved.path, "KURN_ASK_EVAL_CORPUS": "written",
            "KURN_ASK_EVAL_LIMIT": "4", "KURN_ASK_EVAL_VARIANTS": "sources",
        ]))
        #expect(run.questions.count == 4 && run.variants == [.sources] && run.runner.records.isReplayOnly)
    }

    @Test func aWholeRunReportsWhatItScoredAndLeavesAnEmptyVariantOut() async throws {
        let question = try #require(try KnowledgeAskEvalFiles.questions().first { $0.fixture == "en-moved-deadline" && !$0.mustRefuse })
        let reply = #"{"stated":["\#(question.expected.joined(separator: #"",""#))"],"contradicted":[],"declined":false}"#
        let runner = KnowledgeAskEvalRunner(model: ChatAgentModel([AgentTurnResponse(text: "An answer.")]),
                                            judge: ChatAgentModel([AgentTurnResponse(text: reply)]))
        let run = KnowledgeAskEvalRun(runner: runner, summaryClient: ScriptedLLMProvider(), variants: [.closedBook], questions: [question])
        let scored = try await run.run()
        #expect(scored[.closedBook]?.map(\.score.isCorrect) == [true])
    }

    @Test func aRefusedCallSaysItsStatusAndCauseButNotTheProvidersText() {
        func code(_ status: Int, _ message: String) -> String {
            KnowledgeAskEvalRun.code(AppError.apiError(statusCode: status, message: message))
        }
        #expect(code(400, "Your credit balance is too low to use the API.") == "provider_api status=400 cause=no_credit")
        #expect(code(401, "invalid x-api-key") == "provider_api status=401 cause=api_key")
        #expect(code(404, "model: some-model") == "provider_api status=404 cause=model")
        #expect(code(500, "secret text") == "provider_api status=500 cause=other")
        #expect(KnowledgeAskEvalRun.code(KnowledgeAskEvalRunner.EvalError.notRecorded) == "not_recorded")
    }

    // MARK: Extracted knowledge

    /// An extraction of the planted meeting, citing it through the pass's own anchors.
    private func saved(name: String = "Project X", status: String = "approved") throws -> KnowledgeAskEvalExtraction.Saved {
        let json = """
            {"version":1,"entities":[{"ref":"e1","kind":"project","name":"\(name)","aliases":[]}],"assertions":[\
            {"ref":"a1","subject":"e1","predicate":"hasStatus","value":{"type":"enum","value":"\(status)"},"modality":"agreed",\
            "polarity":"positive","claimKind":"internalDecision","authorityStatus":"attributed","confidence":"high",\
            "attributedToSegmentID":"anchor","evidence":[{"segmentIDs":["anchor"],"quote":"approved"}]}],"events":[],\
            "examinedSegmentIDs":["anchor"]}
            """
        return .init(passes: [try JSONDecoder().decode(KnowledgeExtraction.self, from: Data(json.utf8))],
                     segments: ["anchor": "s2"], inputTokens: 10, outputTokens: 5)
    }

    private func compiled(_ fixture: KnowledgeAskEvalFixture, _ saved: KnowledgeAskEvalExtraction.Saved) -> KnowledgeAskEvalExtraction.Compiled {
        let rows = KnowledgeAskEvalExtraction.rows(saved, source: fixture.sources[0], fixture: fixture)
        return KnowledgeAskEvalExtraction.compiled(fixture, snapshot: .init(revision: 1, entities: rows.entities, facts: rows.facts))
    }

    @Test func anExtractedClaimIsReadInPlaceOfTheGoldenOneAndMatchedToIt() throws {
        var fixture = try KnowledgeAskEvalTests.plantedFixture(meetings: 1, filler: 10)
        let found = compiled(fixture, try saved())
        #expect(found.report.recall == 1 && found.report.unmatched == 0)
        fixture.extracted = found
        let read = try fixture.read(selection: nil)
        let entry = try #require(read.pages.first?.sections.first?.entries.first)
        #expect(found.matches["a1"] == [entry.fact.id])
        #expect(entry.fact.source.evidence.first?.segmentIDs == [fixture.segmentID("m1", "s2")]
            && entry.fact.source.evidence.first?.startMs == 1_400)
        #expect(fixture.compiledRefs(among: ["a1"]) == ["a1"])
        #expect(fixture.retrievedRefs(in: "claim \(entry.fact.id.uuidString)", among: ["a1"]) == ["a1"])
        #expect(found.lines(fixture: "planted").first?.contains("golden=1 found=1 recall=1.00") == true)
    }

    @Test func aClaimTheExtractionMissedIsAnExtractionFailure() throws {
        var fixture = try KnowledgeAskEvalTests.plantedFixture(meetings: 1, filler: 10)
        fixture.extracted = compiled(fixture, try saved(status: "deferred"))
        let question = try KnowledgeAskEvalTests.plantedQuestion(citable: ["m1/s2"])
        let diagnosis = KnowledgeAskEvalRunner.diagnosis(for: question, fixture: fixture, toolOutput: "")
        #expect(diagnosis.compiled.isEmpty)
        let expectation = KnowledgeAnswerScorer.Expectation(expected: ["a1"], forbidden: [], mustRefuse: false, citable: [])
        let missed = KnowledgeAnswerScorer.score(.init(stated: [], refused: true, cited: []), against: expectation, resolvable: [])
        #expect(KnowledgeAskFailureClassifier.classify(missed, expectation: expectation, diagnosis: diagnosis) == .extraction)
    }

    @Test func entitiesOfLaterMeetingsAreLinkedByTheAppsOwnRules() {
        func entity(_ name: String, _ kind: KnowledgeEntityKind = .project) -> KnowledgeWikiSnapshot.Entity {
            .init(id: UUID(), kind: kind, name: name)
        }
        let first = entity("Kestrel Lagoon"), again = entity("Kestrel Lagoon"), person = entity("Ana Reis", .person)
        let linked = KnowledgeAskEvalExtraction.linked(new: [again, entity("Ana Reis", .person)], existing: [first, person])
        #expect(linked.count == 4 && linked[2].targetID == first.id)
        #expect(linked[3].targetID == nil, "people are left to a person's review, as in the app")
    }

    @Test func aReplayedExtractionIsCompiledWithoutTheModel() async throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let fixture = try KnowledgeAskEvalTests.plantedFixture(meetings: 1, filler: 10)
        let key = KnowledgeAskEvalRecords.key("extraction", [AIProvider.openAI.id, "gpt-4o", fixture.digest, "m1", ""])
        _ = try await records(to: url).extraction(key) { try self.saved() }
        let result = try await KnowledgeAskEvalExtraction.compile(fixture, llm: ScriptedLLMProvider(), provider: .openAI, model: "gpt-4o",
                                                                  records: try records(replaying: [url], only: true))
        #expect(result.report.found == 1 && result.inputTokens == 10 && result.failedMeetings.isEmpty)
    }

    // MARK: Reading a long meeting

    /// What the transcript tool costs for an hour of talk, with ten passages a page (its old default) and with the page the
    /// text bound decides: the calls are counted through the app's own tool, so no model is needed.
    @Test func anHourOfTalkIsReadInFewerCallsThanTenPassagesAPage() async throws {
        let segments = (0..<600).map { index in
            """
            {"id":"s\(index + 1)","speaker":"Speaker \(index % 4 + 1)","startMs":\(index * 6_000),"endMs":\(index * 6_000 + 5_000),\
            "text":"This is a sentence of about fifteen words, which is five or six seconds of talk."}
            """
        }.joined(separator: ",")
        let json = """
            {"id":"hour","language":"en","sources":[{"id":"m1","context":"internalMeeting","organization":null,\
            "recordedAt":"2026-06-01T14:00:00Z","ingestedAt":"2026-06-01T15:00:00Z","segments":[\(segments)]}],\
            "expected":{"entities":[],"assertions":[],"mustNotAssert":[]}}
            """
        let fixture = try KnowledgeAskEvalFixture(data: Data(json.utf8))
        let library = try KnowledgeAskEvalLibrary(fixture)
        let runner = KnowledgeAskEvalRunner(model: ChatAgentModel(), judge: ChatAgentModel())
        let scope = try #require(KnowledgeAskEvalRunner.scope(for: .sources, meetings: fixture.meetingIDs))
        let run = try await runner.harnessService(fixture: fixture).prepare(
            model: runner.model, provider: .openAI, modelIdentifier: "gpt-4o", context: library.context, scope: scope,
            workspace: ChatDocumentWorkspace(), history: [], question: "Read it.")
        let tool = try #require(run.tools.first { $0.spec.name == "read_transcript" })
        let meeting = try #require(fixture.meetingIDs.first)
        func calls(limit: Int?) async throws -> Int {
            var arguments: [String: JSONValue] = ["meetingID": .string(meeting.uuidString)]
            if let limit { arguments["limit"] = .number(Double(limit)) }
            for call in 1...200 {
                let page = try await tool.execute(.object(arguments))
                #expect(!page.isError)
                let footer = page.content.split(separator: "\n").last { $0.hasPrefix("page:") } ?? ""
                guard let offset = footer.firstMatch(of: #/next offset: ([0-9]+)/#).flatMap({ Int($0.1) }) else { return call }
                arguments["offset"] = .number(Double(offset))
                arguments["textOffset"] = footer.firstMatch(of: #/textOffset: ([0-9]+)/#).flatMap { Int($0.1) }.map { .number(Double($0)) }
            }
            return 200
        }
        let ten = try await calls(limit: 10), page = try await calls(limit: nil)
        print("[ask-read] segments=600 calls_at_10_passages=\(ten) calls_at_default=\(page)")
        #expect(page * 3 < ten)
    }
}
