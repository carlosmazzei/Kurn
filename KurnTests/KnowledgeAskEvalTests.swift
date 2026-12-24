import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

/// K7.0: the Ask evaluation over the synthetic golden fixtures. The offline tests check the harness around
/// the model (fixtures to a read, the prompts, the judge's verdict and the report lines) and always run. The
/// live run asks the real model every golden question under each variant and prints `[ask-eval]` lines; it is
/// skipped unless `KURN_ASK_EVAL=1` (the `Knowledge Ask evaluation` workflow sets it with the OpenAI key), so
/// CI never calls a provider. There is no pass/fail threshold: the lines are compared between runs.
@MainActor
struct KnowledgeAskEvalTests {
    nonisolated static let environment = ProcessInfo.processInfo.environment
    nonisolated static let isEnabled = environment["KURN_ASK_EVAL"] == "1"

    private static let fixtureNames = ["en-moved-deadline", "en-ownership-handover", "en-platform-review", "en-three-contexts",
                                       "pt-corrected-transcript", "pt-provisioning-timeline"]

    // MARK: Offline

    @Test func everyFixtureBecomesAnAuthorizedReadWithItsClaims() throws {
        for name in Self.fixtureNames {
            let fixture = try KnowledgeAskEvalFiles.fixture(name)
            let read = try fixture.read(selection: nil)
            #expect(read.meetingIDs == fixture.meetingIDs && !read.meetingIDs.isEmpty)
            let claims = read.pages.flatMap { $0.sections.flatMap(\.entries) }.map(\.fact.id)
            #expect(Set(claims).count >= fixture.expected.assertions.count, "\(name): every assertion is a claim on a page")
        }
    }

    @Test func everyQuestionNamesClaimsItsFixtureHolds() throws {
        let questions = try KnowledgeAskEvalFiles.questions()
        #expect(questions.count >= 30)
        for question in questions {
            let fixture = try KnowledgeAskEvalFiles.fixture(question.fixture)
            let refs = Set(fixture.expected.assertions.map(\.ref))
            #expect(Set(question.expected).isSubset(of: refs), "\(question.id): expected refs exist")
            #expect(question.forbidden.allSatisfy { fixture.expected.mustNotAssert.indices.contains($0) }, "\(question.id): forbidden indexes exist")
            #expect(Set(question.citable).isSubset(of: fixture.segmentKeys), "\(question.id): citable segments exist")
        }
    }

    @Test func identitiesAreStableAcrossLoads() throws {
        let first = try KnowledgeAskEvalFiles.fixture("en-moved-deadline").read(selection: nil)
        let second = try KnowledgeAskEvalFiles.fixture("en-moved-deadline").read(selection: nil)
        #expect(first == second)
    }

    @Test func theKnowledgeToolsAnswerOverAFixtureAndCiteItsEvidence() async throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let tools = KnowledgeAskEvalRunner.tools(for: .knowledge, fixture: fixture)
        let search = try #require(tools.first { $0.spec.name == "search_knowledge" })
        let found = try await search.execute(.object(["query": .string("contract review")]))
        #expect(!found.isError && found.content.contains("Contract review"))
        let read = try fixture.read(selection: nil)
        let entry = try #require(read.pages.flatMap { $0.sections.flatMap(\.entries) }.first)
        let evidence = try #require(entry.fact.source.evidence.first)
        let cite = try #require(tools.first { $0.spec.name == "get_evidence" })
        let cited = try await cite.execute(.object(["assertionID": .string(entry.fact.id.uuidString),
                                                    "evidenceID": .string(evidence.id.uuidString)]))
        #expect(!cited.isError)
    }

    @Test func eachVariantGetsOnlyWhatItIsMeantToSee() throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let segment = try #require(fixture.sources.first?.segments.first?.text)
        let closed = KnowledgeAskEvalRunner.systemPrompt(for: .closedBook, fixture: fixture)
        let full = KnowledgeAskEvalRunner.systemPrompt(for: .fullTranscript, fixture: fixture)
        let knowledge = KnowledgeAskEvalRunner.systemPrompt(for: .knowledge, fixture: fixture)
        #expect(!closed.contains(segment) && full.contains(segment) && !knowledge.contains(segment))
        #expect(knowledge.contains("get_coverage") && !full.contains("get_coverage"))
        #expect(KnowledgeAskEvalRunner.tools(for: .closedBook, fixture: fixture).isEmpty)
        #expect(KnowledgeAskEvalRunner.tools(for: .fullTranscript, fixture: fixture).isEmpty)
        #expect(!KnowledgeAskEvalRunner.tools(for: .knowledge, fixture: fixture).isEmpty)
    }

    @Test func theJudgeSeesTheTemptingClaimsButTheModelNeverDoes() throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-three-contexts")
        let question = try #require(try KnowledgeAskEvalFiles.questions().first { $0.fixture == fixture.id && !$0.forbidden.isEmpty })
        let table = fixture.judgeTable(expected: question.expected, forbidden: question.forbidden)
        #expect(table.contains("\(question.expected.first ?? "a1"):") && table.contains("!\(question.forbidden[0]):"))
        let tempting = fixture.expected.mustNotAssert[question.forbidden[0]].quote
        #expect(!KnowledgeAskEvalRunner.systemPrompt(for: .knowledge, fixture: fixture).contains(tempting))
        let tools = KnowledgeAskEvalRunner.tools(for: .knowledge, fixture: fixture)
        #expect(tools.allSatisfy { !$0.spec.description.contains(tempting) })
    }

    @Test func aVerdictIsReadFromFencedOrChattyReplies() throws {
        func read(_ reply: String) -> KnowledgeAskEvalRunner.Verdict? { KnowledgeAskEvalRunner.verdict(from: reply, transcript: "") }
        #expect(read(#"{"stated":["a1"],"contradicted":[],"declined":false}"#)
            == .init(stated: ["a1"], unsupported: 0, declined: false))
        #expect(read("Here you go:\n```json\n{\"stated\":[],\"contradicted\":[],\"declined\":true}\n```")?.declined == true)
        #expect(read("no json here") == nil)
        #expect(read("{not json}") == nil)
        #expect(read(#"{"stated":["a1"],"unsupported":2,"declined":false}"#) == nil, "a bare count cannot be checked")
    }

    @Test func aContradictionCountsOnlyWithALineOfTheTranscript() throws {
        let transcript = "[m1/s1 at 0:05] Ana: The roof cost\nfifty-seven thousand.\n[m1/s2 at 0:09] Bo: Fine."
        let reply = #"{"stated":["a1"],"declined":false,"contradicted":[{"claim":"no reason given","quote":"“the roof cost fifty-seven thousand.”"},"#
            + #"{"claim":"made up","quote":"The roof was free."},{"claim":"no line","quote":" "}]}"#
        let verdict = try #require(KnowledgeAskEvalRunner.verdict(from: reply, transcript: transcript))
        #expect(verdict.unsupported == 1 && verdict.contradictions.map(\.claim) == ["no reason given"])
        #expect(try JSONDecoder().decode(KnowledgeAskEvalRunner.Verdict.self, from: JSONEncoder().encode(verdict)) == verdict)
    }

    @Test func aPerfectVerdictScoresPerfectAndAForbiddenOneCounts() {
        let expectation = KnowledgeAnswerScorer.Expectation(expected: ["a1"], forbidden: ["!0"], mustRefuse: false, citable: ["m1/s1"])
        let good = KnowledgeAskEvalRunner.observation(.init(stated: ["a1"], unsupported: 0, declined: false, cited: ["m1/s1"]))
        #expect(KnowledgeAnswerScorer.score(good, against: expectation, resolvable: ["m1/s1"]).recall == 1)
        let bad = KnowledgeAskEvalRunner.observation(.init(stated: ["!0"], unsupported: 0, declined: false, cited: []))
        #expect(KnowledgeAnswerScorer.score(bad, against: expectation, resolvable: ["m1/s1"]).forbiddenStated == 1)
    }

    @Test func theRunNamesEachFixtureItMeasuredWithItsSize() throws {
        let fixture = try Self.plantedFixture(meetings: 2, filler: 3)
        let line = KnowledgeAskEvalRunner.corpusLine([fixture])
        #expect(line == "[ask-eval] corpus=planted(meetings=2,segments=6)")
        #expect(KnowledgeAskEvalRunner.corpusLine([]) == "[ask-eval] corpus=")
    }

    @Test func reportLinesCarryScoresAndTokensButNoContent() {
        // The citation exists in the fixture but is not one the question accepts: resolvable, not grounded.
        let expectation = KnowledgeAnswerScorer.Expectation(expected: ["a1", "a2"], forbidden: [], mustRefuse: false, citable: ["m2/s2"])
        let score = KnowledgeAnswerScorer.score(.init(stated: ["a1"], refused: false, cited: ["m1/s1"]), against: expectation,
                                                resolvable: ["m1/s1", "m2/s2"])
        let usage = AgentUsage(inputTokens: 10, outputTokens: 5)
        let observation = KnowledgeAskEvalRunner.Observation(variant: .knowledge, questionID: "q1", kind: "fact", score: score,
                                                             toolCalls: 3, stop: "completed", answerTokens: usage, judgeTokens: usage)
        let line = KnowledgeAskEvalRunner.line(observation)
        #expect(line.hasPrefix("[ask-eval] variant=knowledge question=q1 kind=fact precision=1.00 recall=0.50"))
        #expect(line.contains("tool_calls=3") && line.contains("input_tokens=10") && line.contains("cites_resolvable=true") && line.contains("cites_grounded=false"))
        let summary = KnowledgeAskEvalRunner.summaryLine(.knowledge, label: "all", [observation])
        #expect(summary.contains("summary variant=knowledge group=all questions=1"))
    }

    @Test func cacheReportingDistinguishesMissingFromColdAndAggregatesReportedUsage() {
        let expectation = KnowledgeAnswerScorer.Expectation(expected: [], forbidden: [], mustRefuse: true, citable: [])
        let score = KnowledgeAnswerScorer.score(.init(stated: [], refused: true, cited: []), against: expectation, resolvable: [])
        func observation(_ usage: AgentUsage) -> KnowledgeAskEvalRunner.Observation {
            .init(variant: .knowledge, questionID: "q1", kind: "fact", score: score, toolCalls: 0, stop: "completed",
                  answerTokens: usage, judgeTokens: AgentUsage())
        }
        let unreported = observation(AgentUsage(inputTokens: 1_000))
        let cold = observation(AgentUsage(inputTokens: 100, cacheReadTokens: 0, cacheWriteTokens: 80))
        let warm = observation(AgentUsage(inputTokens: 300, cacheReadTokens: 200))
        #expect(!KnowledgeAskEvalRunner.line(unreported).contains("cache_read"))
        #expect(KnowledgeAskEvalRunner.line(cold).contains("cache_read_tokens=0 cache_read_reported=1/1"))
        #expect(KnowledgeAskEvalRunner.line(cold).contains("cache_read_ratio=0.0000"))
        let summary = KnowledgeAskEvalRunner.efficiency([unreported, cold, warm])
        #expect(summary.contains("cache_read_tokens=200 cache_read_reported=2/3"))
        #expect(summary.contains("cache_write_tokens=80 cache_write_reported=1/3"))
        #expect(summary.contains("cache_read_ratio=0.5000"))
    }

    @Test func workflowInputsAreReadStrictlyAndBlankMeansAll() throws {
        #expect(try KnowledgeAskEvalRunner.variants(from: "") == KnowledgeAskEvalRunner.Variant.defaults)
        #expect(!KnowledgeAskEvalRunner.Variant.defaults.contains(.extracted), "a paid extraction is asked for by name")
        #expect(try KnowledgeAskEvalRunner.variants(from: " knowledge , closed_book ") == [.knowledge, .closedBook])
        #expect(throws: KnowledgeAskEvalRunner.EvalError.invalidInput("variants")) {
            try KnowledgeAskEvalRunner.variants(from: "knowledge,knowlege")
        }
        #expect(try KnowledgeAskEvalRunner.limit(from: "  ") == nil)
        #expect(try KnowledgeAskEvalRunner.limit(from: "3") == 3)
        let openAI = LiveProviderSmokeTests.targets[0], anthropic = LiveProviderSmokeTests.targets[1]
        #expect(try KnowledgeAskEvalRunner.model(from: "", for: openAI) == AIProvider.openAI.defaultModel)
        #expect(try KnowledgeAskEvalRunner.model(from: " claude-x ", for: anthropic) == "claude-x")
        for target in LiveProviderSmokeTests.targets.dropFirst() {
            #expect(throws: KnowledgeAskEvalRunner.EvalError.invalidInput("model")) {
                try KnowledgeAskEvalRunner.model(from: "  ", for: target)
            }
        }
        #expect(try KnowledgeAskEvalRunner.target(from: "").name == "openai")
        #expect(try KnowledgeAskEvalRunner.target(from: " Anthropic ").name == "anthropic")
        #expect(try KnowledgeAskEvalRunner.target(from: "google").keyVariable == "GEMINI_API_KEY")
        #expect(throws: KnowledgeAskEvalRunner.EvalError.invalidInput("provider")) {
            try KnowledgeAskEvalRunner.target(from: "mistral")
        }
        for bad in ["0", "-2", "three", "2.5"] {
            #expect(throws: KnowledgeAskEvalRunner.EvalError.invalidInput("limit")) { try KnowledgeAskEvalRunner.limit(from: bad) }
        }
        #expect(throws: KnowledgeAskEvalRunner.EvalError.invalidInput("debug_answers")) {
            try KnowledgeAskEvalRunner.limit(from: "0", field: "debug_answers")
        }
    }

    @Test func coverageIsAvailableAndEveryClaimNeedsOneOfItsOwnSegments() async throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let coverage = try #require(KnowledgeAskEvalRunner.tools(for: .knowledge, fixture: fixture).first { $0.spec.name == "get_coverage" })
        let output = try await coverage.execute(.object([:]))
        #expect(!output.isError && output.content.contains("complete: yes"))
        let question = try #require(try KnowledgeAskEvalFiles.questions().first { $0.fixture == fixture.id && $0.expected.count > 1 })
        let evidence = fixture.evidenceSegments(for: question.expected)
        #expect(Set(evidence.keys) == Set(question.expected) && evidence.values.allSatisfy { !$0.isEmpty })
    }

    @Test func theTranscriptGivesEachSegmentItsTimeSoACitedMomentResolves() throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        #expect(fixture.transcriptText.contains("[m1/s1 at 0:00]"))
        #expect(KnowledgeAskEvalFixture.clock(125_000) == "2:05")
        // A segment starting between seconds reads as the tools round it, so a copied time matches the transcript.
        #expect(KnowledgeAskEvalFixture.clock(16_500) == "0:17" && KnowledgeAskEvalFixture.clock(16_499) == "0:16")
    }

    @Test func aFailedKnowledgeAnswerIsClassifiedFromWhatTheToolsSurfacedAndHowTheClaimsConnect() async throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let question = try #require(try KnowledgeAskEvalFiles.questions().first { $0.fixture == fixture.id && $0.expected.count > 1 })
        let expected = Set(question.expected)
        let recorder = KnowledgeAskEvalRunner.ToolOutputRecorder()
        let tools = KnowledgeAskEvalRunner.tools(for: .knowledge, fixture: fixture, recorder: recorder)
        let none = KnowledgeAskEvalRunner.diagnosis(for: question, fixture: fixture, toolOutput: recorder.text)
        #expect(none.compiled == expected && none.retrieved.isEmpty && !none.clockMismatch)
        let timeline = try #require(tools.first { $0.spec.name == "get_timeline" })
        _ = try await timeline.execute(.object([:]))
        let seen = KnowledgeAskEvalRunner.diagnosis(for: question, fixture: fixture, toolOutput: recorder.text)
        #expect(seen.retrieved.isSubset(of: expected) && !seen.retrieved.isEmpty)
        let expectation = KnowledgeAnswerScorer.Expectation(expected: expected, forbidden: [], mustRefuse: false, citable: [])
        let failed = KnowledgeAnswerScorer.score(.init(stated: [], refused: false, cited: []), against: expectation, resolvable: [])
        let unretrieved = KnowledgeAskFailureClassifier.classify(failed, expectation: expectation, diagnosis: none)
        #expect(unretrieved == (none.connected ? .lostHop : .island))
    }

    @Test func aFactSurfacedOnlyByTheOpenActionsListCountsAsRetrieved() async throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let question = try #require(try KnowledgeAskEvalFiles.questions().first { $0.id == "en-owner-handover" })
        let recorder = KnowledgeAskEvalRunner.ToolOutputRecorder()
        let list = try #require(KnowledgeAskEvalRunner.tools(for: .knowledge, fixture: fixture, recorder: recorder)
            .first { $0.spec.name == "list_open_actions" })
        _ = try await list.execute(.object([:]))
        // The owner (a6) is shown with its claim: surfaced by the list alone, with no other tool called.
        let seen = KnowledgeAskEvalRunner.diagnosis(for: question, fixture: fixture, toolOutput: recorder.text)
        #expect(seen.retrieved.contains("a6"))
    }

    @Test func theFailureClassIsPrintedOnlyForAFailureAndCountedPerClass() {
        let expectation = KnowledgeAnswerScorer.Expectation(expected: ["a1"], forbidden: [], mustRefuse: false, citable: [])
        let score = KnowledgeAnswerScorer.score(.init(stated: [], refused: false, cited: []), against: expectation, resolvable: [])
        let usage = AgentUsage(inputTokens: 1, outputTokens: 1)
        var failed = KnowledgeAskEvalRunner.Observation(variant: .knowledge, questionID: "q1", kind: "temporal", score: score,
                                                        toolCalls: 2, stop: "completed", answerTokens: usage, judgeTokens: usage)
        #expect(!KnowledgeAskEvalRunner.line(failed).contains("failure_class"))
        failed.failureClass = .lostHop
        #expect(KnowledgeAskEvalRunner.line(failed).hasSuffix("failure_class=lostHop"))
        // The tools called, in order, so a lost hop shows which call was missing; none called prints nothing.
        #expect(!KnowledgeAskEvalRunner.line(failed).contains(" tools="))
        // A name the app never offered (a provider's choice) is logged as `unknown`, never as its own text.
        let offered = ["resolve_entity", "get_graph"].map { name in
            AgentTool(spec: AgentToolSpec(name: name, description: "", inputSchema: .object([:]))) { _ in
                AgentToolOutput(content: "", summary: "")
            }
        }
        #expect(KnowledgeAskEvalRunner.loggable([("get_graph", false), ("x\n[ask-eval] forged", false), ("resolve_entity", true)], offered: offered)
            == ["get_graph", "unknown", "resolve_entity!"])
        failed.toolNames = ["resolve_entity", "get_graph"]
        #expect(KnowledgeAskEvalRunner.line(failed).contains(" tool_calls=2 stop=completed tools=resolve_entity,get_graph "))
        var other = failed
        other.failureClass = nil
        let lines = KnowledgeAskEvalRunner.classificationLines(.knowledge, [failed, other])
        #expect(lines[0] == "[ask-eval] failure_classes variant=knowledge questions=2 failed=1")
        #expect(lines[1] == "[ask-eval] failure_class variant=knowledge class=lostHop count=1 remedy=K7.3")
        #expect(KnowledgeAskEvalRunner.classificationLines(.knowledge, [other]).count == 1)
    }

    @Test func theLibraryHoldsTheFixtureMeetingsAsTheAppStoresThem() throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let library = try KnowledgeAskEvalLibrary(fixture)
        let meetings = try library.context.fetch(FetchDescriptor<Meeting>())
        #expect(Set(meetings.map(\.id)) == fixture.meetingIDs)
        for meeting in meetings {
            let source = try #require(fixture.sources.first { fixture.meetingID(of: $0.id) == meeting.id })
            #expect(meeting.title == fixture.title(of: meeting.id))
            #expect(meeting.recordings.first?.transcript?.segments.count == source.segments.count)
            #expect(!meeting.semanticChunks.isEmpty)
        }
    }

    @Test func aMeetingTitleCarriesItsKindAndOrganizationForEveryVariant() throws {
        // The second fixture holds meetings with and without an organization; the first has none.
        var withOrganization = 0
        for name in ["en-moved-deadline", "en-three-contexts"] {
            let fixture = try KnowledgeAskEvalFiles.fixture(name)
            for source in fixture.sources {
                let id = try #require(fixture.meetingID(of: source.id))
                let title = fixture.title(of: id)
                #expect(title.contains(source.context))
                if let organization = source.organization {
                    #expect(title.contains(organization))
                    withOrganization += 1
                }
            }
        }
        #expect(withOrganization > 0)
    }

    @Test func aCorpusFolderIsOnlyUsedWhenTheEnvironmentNamesOne() throws {
        #expect(KnowledgeAskEvalFiles.corpus(nil) == nil)
        #expect(KnowledgeAskEvalFiles.corpus("") == nil)
        #expect(KnowledgeAskEvalFiles.corpus("/tmp/corpus")?.path == "/tmp/corpus")
        // The default root is the committed golden set, so the offline tests never depend on the environment.
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline", in: nil)
        #expect(KnowledgeAskEvalRunner.transcriptFits(fixture))
    }

    @Test func aTranscriptTooLongForAPromptIsNotSent() throws {
        let text = String(repeating: "word ", count: 80_000)
        let json = """
            {"id":"long","language":"en","sources":[{"id":"m1","context":"internalMeeting","organization":null,\
            "recordedAt":"2026-06-01T14:00:00Z","ingestedAt":"2026-06-01T15:00:00Z","segments":[{"id":"s1",\
            "speaker":"Speaker 1","startMs":0,"endMs":1000,"text":"\(text)"}]}],\
            "expected":{"entities":[],"assertions":[],"mustNotAssert":[]}}
            """
        let fixture = try KnowledgeAskEvalFixture(data: Data(json.utf8))
        #expect(!KnowledgeAskEvalRunner.transcriptFits(fixture))
    }

    /// A fixture of `meetings` long meetings: one filler segment of `filler` characters, a planted line a golden assertion
    /// cites, and a tempting line a forbidden claim cites.
    static func plantedFixture(meetings: Int, filler: Int) throws -> KnowledgeAskEvalFixture {
        let text = String(repeating: "x", count: filler)
        let sources = (1...meetings).map { number in
            """
            {"id":"m\(number)","context":"internalMeeting","organization":null,"recordedAt":"2026-06-01T14:00:00Z",\
            "ingestedAt":"2026-06-01T15:00:00Z","segments":[\
            {"id":"s1","speaker":"Speaker 1","startMs":0,"endMs":1000,"text":"\(text)"},\
            {"id":"s2","speaker":"Speaker 2","startMs":1400,"endMs":3000,"text":"The budget is approved."},\
            {"id":"s3","speaker":"Speaker 3","startMs":3400,"endMs":5000,"text":"A tempting line."}]}
            """
        }.joined(separator: ",")
        let json = """
            {"id":"planted","language":"en","sources":[\(sources)],"expected":{"entities":[\
            {"ref":"e1","kind":"project","name":"Project X","aliases":[]}],"assertions":[\
            {"ref":"a1","subject":"e1","predicate":"hasStatus","value":{"type":"enum","value":"approved"},\
            "modality":"agreed","polarity":"positive","claimKind":"internalDecision","validFrom":"2026-06-01",\
            "precision":"day","evidence":[{"source":"m1","segmentIDs":["s2"],"quote":"approved"}]}],\
            "mustNotAssert":[{"segmentIDs":["s3"],"source":"m1","quote":"tempting","subject":"e1",\
            "predicate":"hasStatus","value":"approved","reason":"look-alike"}]}}
            """
        return try KnowledgeAskEvalFixture(data: Data(json.utf8))
    }

    @Test func theJudgeReadsOnlyWhatClaimsRestOnWhenTheTranscriptIsNotAPrompt() throws {
        let long = try Self.plantedFixture(meetings: 3, filler: 200_000)
        let question = try Self.plantedQuestion(citable: ["m1/s2", "m2/s1"])
        let excerpt = long.judgeTranscript(for: question, maximumCharacters: KnowledgeAskEvalRunner.maximumTranscriptCharacters)
        #expect(excerpt.isExcerpt)
        #expect(excerpt.text.contains("[m1/s2 at ") && excerpt.text.contains("] Speaker 2: The budget is approved."))
        #expect(excerpt.text.contains("] Speaker 3: A tempting line."))
        // m2/s1 is one of the passages the question may cite; nothing else of the other meetings is sent.
        #expect(excerpt.text.contains("m2/s1") && !excerpt.text.contains("m2/s2") && !excerpt.text.contains("m3/"))
        let narrow = try Self.plantedQuestion(citable: ["m1/s2"])
        let prompt = KnowledgeAskEvalRunner.judgePrompt(narrow, answer: "Yes.", fixture: long)
        #expect(prompt.contains("Transcript excerpts") && prompt.count < 5_000)
        let short = try Self.plantedFixture(meetings: 1, filler: 100)
        let whole = short.judgeTranscript(for: narrow, maximumCharacters: KnowledgeAskEvalRunner.maximumTranscriptCharacters)
        #expect(!whole.isExcerpt && whole.text == short.transcriptText)
        #expect(!KnowledgeAskEvalRunner.judgePrompt(narrow, answer: "Yes.", fixture: short).contains("excerpts"))
    }

    @Test func aSeriesOfHourLongMeetingsIsAPromptForTheModelButNotForEveryVerdict() throws {
        let series = try Self.plantedFixture(meetings: 4, filler: 70_000)
        #expect(KnowledgeAskEvalRunner.transcriptFits(series))
        let prompt = KnowledgeAskEvalRunner.judgePrompt(try Self.plantedQuestion(citable: ["m1/s2"]), answer: "Yes.", fixture: series)
        #expect(prompt.contains("Transcript excerpts") && prompt.contains("The budget is approved.") && prompt.count < 5_000)
    }

    static func plantedQuestion(citable: [String], keys: String = "") throws -> KnowledgeAskEvalFiles.Question {
        let cited = citable.map { "\"\($0)\"" }.joined(separator: ",")
        return try JSONDecoder().decode(KnowledgeAskEvalFiles.Question.self, from: Data("""
            {"id":"q","fixture":"planted","language":"en","kind":"fact","question":"Approved?","expected":["a1"],\
            "forbidden":[0],"mustRefuse":false,"citable":[\(cited)]\(keys)}
            """.utf8))
    }

    @Test func aCitationTheJudgeCannotSeeCountsAgainstTheAnswer() throws {
        let fixture = try Self.plantedFixture(meetings: 1, filler: 10)
        let expectation = KnowledgeAnswerScorer.Expectation(
            expected: ["a1"], forbidden: [], mustRefuse: false, citable: ["m1/s2"],
            evidence: fixture.evidenceSegments(for: ["a1"]))
        func score(_ cited: Set<String>) -> KnowledgeAnswerScorer.Score {
            KnowledgeAnswerScorer.score(.init(stated: ["a1"], refused: false, cited: cited), against: expectation,
                                        resolvable: fixture.segmentKeys)
        }
        #expect(score(["m1/s2"]).citationsGrounded)
        // The allowed passage plus one the excerpt did not show: neither a segment of the fixture nor an allowed one.
        let mixed = score(["m1/s2", "m1/unseen"])
        #expect(!mixed.citationsResolvable)
        #expect(!mixed.citationsGrounded)
    }

    @Test func aCorpusTheKnowledgeToolsCannotReadIsRefusedBeforeAnythingIsSpent() throws {
        let wide = try Self.plantedFixture(meetings: ChatKnowledgeGate.meetingLimit + 1, filler: 10)
        let edge = try Self.plantedFixture(meetings: ChatKnowledgeGate.meetingLimit, filler: 10)
        let golden = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        // The source tools have no such bound.
        #expect(KnowledgeAskEvalRunner.refusal(variants: [.sources, .fullTranscript], fixtures: [wide]) == nil)
        for variant in [KnowledgeAskEvalRunner.Variant.knowledge, .combined, .extracted] {
            let reason = try #require(KnowledgeAskEvalRunner.refusal(variants: [.sources, variant], fixtures: [golden, wide]))
            #expect(reason.hasPrefix("knowledge_scope_over_16_meetings fixture=planted meetings=17"))
        }
        #expect(KnowledgeAskEvalRunner.refusal(variants: [.knowledge, .combined], fixtures: [golden, edge]) == nil)
    }

    @Test func aTransportFailureIsRetriedOnceAndNothingElseIs() async throws {
        final class Counter: @unchecked Sendable { var calls = 0 }
        let flaky = Counter()
        let value = try await KnowledgeAskEvalRunner.retryingTransport { () async throws -> Int in
            flaky.calls += 1
            if flaky.calls == 1 { throw AppError.networkError(URLError(.networkConnectionLost)) }
            return 7
        }
        #expect(value == 7 && flaky.calls == 2)

        let down = Counter()
        await #expect(throws: URLError.self) {
            try await KnowledgeAskEvalRunner.retryingTransport { () async throws -> Int in
                down.calls += 1
                throw URLError(.notConnectedToInternet)
            }
        }
        #expect(down.calls == 2)

        let refused = Counter()
        await #expect(throws: KnowledgeAskEvalRunner.EvalError.self) {
            try await KnowledgeAskEvalRunner.retryingTransport { () async throws -> Int in
                refused.calls += 1
                throw KnowledgeAskEvalRunner.EvalError.noOutcome
            }
        }
        #expect(refused.calls == 1)
    }

    @Test func aGroupWithNothingScoredIsNotReportedAsZeroAverages() {
        let line = KnowledgeAskEvalRunner.summaryLine(.knowledge, label: "multiHop", attempted: 2, [])
        #expect(line == "[ask-eval] summary variant=knowledge group=multiHop questions=0 attempted=2 nothing_scored")
    }

    @Test func eachVariantScopeSelectsWhatTheHarnessMayRead() {
        let ids: Set<UUID> = [UUID()]
        #expect(KnowledgeAskEvalRunner.scope(for: .sources, meetings: ids)?.parts == [.transcript, .summary])
        #expect(KnowledgeAskEvalRunner.scope(for: .knowledge, meetings: ids)?.parts == [.knowledge])
        #expect(KnowledgeAskEvalRunner.scope(for: .combined, meetings: ids)?.parts == [.transcript, .summary, .attachments, .knowledge])
        #expect(KnowledgeAskEvalRunner.scope(for: .closedBook, meetings: ids) == nil)
        #expect(KnowledgeAskEvalRunner.scope(for: .fullTranscript, meetings: ids) == nil)
        #expect(KnowledgeAskEvalRunner.Variant.allCases.filter(\.usesAppHarness) == [.knowledge, .sources, .combined, .extracted])
        #expect(KnowledgeAskEvalRunner.scope(for: .extracted, meetings: ids)?.parts == [.knowledge])
    }

    @Test func theJudgeIsNotHeldToAFixedOutputCeiling() async throws {
        // A judge that reasons first needs room for it: with a target the request carries the model's own output limit
        // (gpt-5.4: 128,000), without one the harness's unknown-capacity default, and neither is the old 1,024.
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let question = try #require(try KnowledgeAskEvalFiles.questions().first { $0.fixture == "en-moved-deadline" })
        let reply = #"{"stated":[],"contradicted":[],"declined":false}"#
        var budgets: [Int] = []
        for target in [nil, KnowledgeAskEvalRunner.HarnessTarget(provider: .openAI, modelIdentifier: "gpt-5.4")] {
            let judge = ChatAgentModel([AgentTurnResponse(text: reply)])
            var runner = KnowledgeAskEvalRunner(model: ChatAgentModel(), judge: judge)
            runner.judgeTarget = target
            _ = try await runner.grade(question, answer: "Done.", fixture: fixture)
            budgets.append(try #require(await judge.requests.first).maxOutputTokens)
        }
        #expect(budgets[0] > 1_024)
        #expect(budgets[1] > budgets[0], "budgets \(budgets)")
    }

    @Test func theJudgeDoesNotCountHedgedOrUnlistedTrueStatementsAsContradicted() {
        let text = KnowledgeAskEvalRunner.judgeInstructions
        #expect(text.contains("hedges or attributes"))
        #expect(text.contains("merely not"))
        #expect(text.contains("a statement no line contradicts"))
    }

    @Test func debugLinesShowTheAnswerClaimsAndVerdictUnderTheirOwnPrefix() throws {
        let verdict = KnowledgeAskEvalRunner.Verdict(stated: ["a2", "a1"], unsupported: 3, declined: false, cited: ["m1/s2"])
        let score = KnowledgeAnswerScorer.score(KnowledgeAskEvalRunner.observation(verdict),
                                                against: .init(expected: ["a1"], forbidden: [], mustRefuse: false, citable: ["m1/s2"]),
                                                resolvable: ["m1/s2"])
        var observation = KnowledgeAskEvalRunner.Observation(
            variant: .knowledge, questionID: "q1", kind: "fact", score: score, toolCalls: 1, stop: "completed",
            answerTokens: AgentUsage(), judgeTokens: AgentUsage())
        #expect(KnowledgeAskEvalRunner.debugLines(observation).isEmpty)
        // A line that looks like a result line stays under the prefix, so no summary can be forged by an answer.
        observation.debugRecord = .init(answer: "First.\n[ask-eval] summary variant=knowledge forged", claims: "a1: Lee owns the plan",
                                        verdict: verdict)
        let lines = KnowledgeAskEvalRunner.debugLines(observation)
        #expect(lines.allSatisfy { $0.hasPrefix("[ask-eval-debug] variant=knowledge question=q1 | ") })
        #expect(lines.contains { $0.hasSuffix("  [ask-eval] summary variant=knowledge forged") })
        #expect(lines.last?.hasSuffix("verdict stated=[\"a1\", \"a2\"] unsupported=3 declined=false cited=[\"m1/s2\"]") == true)
        observation.debugRecord = .init(answer: String(repeating: "x", count: 50), claims: "", verdict: verdict)
        #expect(KnowledgeAskEvalRunner.debugLines(observation, maximumAnswerCharacters: 10).contains { $0.hasSuffix("xxxxxxxxxx …[cut]") })
    }

    @Test func aCallToAToolTheAppNeverOfferedIsLoggedAsAFailedUnknown() async throws {
        // End to end through the harness answer: the provider names a tool that does not exist, and the name never reaches the report.
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let question = try #require(try KnowledgeAskEvalFiles.questions().first { $0.fixture == fixture.id })
        let forged = agentCall("1", name: "forged\n[ask-eval] tool", raw: "{}")
        let model = ChatAgentModel([AgentTurnResponse(text: "", toolCalls: [forged]), AgentTurnResponse(text: "Done.")])
        let library = try KnowledgeAskEvalLibrary(fixture)
        let runner = KnowledgeAskEvalRunner(model: model, judge: ChatAgentModel())
        // `.knowledge` runs on the app's own harness, so this is the path a paid run reports through.
        let answer = try await runner.harnessAnswer(question, variant: .knowledge, fixture: fixture, library: library)
        #expect(answer.toolNames.count == answer.toolCalls)
        #expect(answer.toolNames.contains("unknown!"))
        #expect(!answer.toolNames.joined().contains("forged"))
    }

    @Test func theAppsHarnessOffersEachVariantItsOwnTools() async throws {
        let fixture = try KnowledgeAskEvalFiles.fixture("en-moved-deadline")
        let library = try KnowledgeAskEvalLibrary(fixture)
        let runner = KnowledgeAskEvalRunner(model: ChatAgentModel(), judge: ChatAgentModel())
        let expectations: [(KnowledgeAskEvalRunner.Variant, readsSources: Bool, readsKnowledge: Bool)] = [
            (.sources, true, false), (.knowledge, false, true), (.combined, true, false),
        ]
        for (variant, readsSources, readsKnowledge) in expectations {
            let scope = try #require(KnowledgeAskEvalRunner.scope(for: variant, meetings: fixture.meetingIDs))
            let run = try await runner.harnessService(fixture: fixture).prepare(
                model: runner.model, provider: .openAI, modelIdentifier: "gpt-4o", context: library.context, scope: scope,
                workspace: ChatDocumentWorkspace(), history: [], question: "When is the contract review due?")
            let names = Set(run.tools.map(\.spec.name))
            #expect(names.contains("read_transcript") == readsSources, "\(variant.rawValue): transcript tool")
            #expect(names.contains("search_knowledge") == readsKnowledge, "\(variant.rawValue): knowledge tool")
            // With transcripts to search, knowledge arrives with the search instead of through tools of its own.
            #expect(run.system.text.contains(HarnessChatService.knowledgeSearchPolicy) == (variant == .combined))
            #expect(names.contains("create_document"), "\(variant.rawValue): the document tools the chat always has")
        }
    }

    @Test func costAndEffortAreReportedPerQuestionAndPerCorrectAnswer() {
        let expectation = KnowledgeAnswerScorer.Expectation(expected: ["a1"], forbidden: [], mustRefuse: false,
                                                            citable: ["m1/s1"], evidence: ["a1": ["m1/s1"]])
        let right = KnowledgeAnswerScorer.score(.init(stated: ["a1"], refused: false, cited: ["m1/s1"]), against: expectation,
                                                resolvable: ["m1/s1"])
        let wrong = KnowledgeAnswerScorer.score(.init(stated: [], refused: false, cited: []), against: expectation, resolvable: ["m1/s1"])
        // Right facts without a citation are correct and not cited; a refusal that was due but not given is not correct.
        let uncited = KnowledgeAnswerScorer.score(.init(stated: ["a1"], refused: false, cited: []), against: expectation,
                                                  resolvable: ["m1/s1"])
        let mustDecline = KnowledgeAnswerScorer.Expectation(expected: [], forbidden: [], mustRefuse: true, citable: [])
        let answeredAnyway = KnowledgeAnswerScorer.score(.init(stated: [], refused: false, cited: []), against: mustDecline, resolvable: [])
        func observation(_ score: KnowledgeAnswerScorer.Score, cost: Double?, calls: Int) -> KnowledgeAskEvalRunner.Observation {
            .init(variant: .sources, questionID: "q", kind: "fact", score: score, toolCalls: calls, stop: "completed",
                  answerTokens: AgentUsage(inputTokens: 1_000, outputTokens: 100), judgeTokens: AgentUsage(),
                  estimatedCostUSD: cost)
        }
        let priced = [observation(right, cost: 0.02, calls: 2), observation(wrong, cost: 0.04, calls: 4)]
        let text = KnowledgeAskEvalRunner.efficiency(priced)
        #expect(text.contains("avg_tool_calls=3.0") && text.contains("avg_input_tokens=1000") && text.contains("correct=1"))
        #expect(text.contains("cost_usd=0.0600") && text.contains("cost_per_correct_usd=0.0600"))
        // One unpriced run makes the total unknown, never a smaller number.
        #expect(!KnowledgeAskEvalRunner.efficiency([priced[0], observation(wrong, cost: nil, calls: 1)]).contains("cost_usd"))
        #expect(KnowledgeAskEvalRunner.efficiency([observation(uncited, cost: 0.01, calls: 1), observation(answeredAnyway, cost: 0.01, calls: 1)])
            .contains(" correct=1 correct_cited=0"))
        // A question paid for but never scored (an unreadable verdict) keeps the total out rather than understating it.
        #expect(!KnowledgeAskEvalRunner.summaryLine(.sources, label: "all", attempted: 3, priced).contains("cost_usd"))
        #expect(KnowledgeAskEvalRunner.summaryLine(.sources, label: "all", attempted: 2, priced).contains("cost_usd=0.0600"))
        #expect(KnowledgeAskEvalRunner.line(priced[0]).contains(" cost_usd=0.0200"))
        #expect(KnowledgeAskEvalRunner.efficiency([]).isEmpty)
    }

    // MARK: Live

    /// The paid run (`KnowledgeAskEvalRun` reads the inputs), or the free one over a saved run's records.
    @Test(.enabled(if: isEnabled), .timeLimit(.minutes(120)))
    func theModelAnswersTheGoldenQuestions() async throws {
        guard let scored = try await KnowledgeAskEvalRun(environment: Self.environment)?.run(), !scored.isEmpty else { return }
        // A run whose every call was refused measured nothing: it must not read as a finished evaluation.
        #expect(scored.values.contains { !$0.isEmpty }, "No question was scored; the [ask-eval] failed= lines say why")
    }
}
