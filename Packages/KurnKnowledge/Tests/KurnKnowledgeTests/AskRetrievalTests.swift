import Foundation
import Testing
@testable import KurnKnowledge

/// The written Ask corpora (`Fixtures/ask-corpora`, compiled from `Tools/evaluation/ask_corpora`) are sound, and what the
/// app's search finds in them is measured on every run. `KURN_ASK_RETRIEVAL` names more folders in the same layout
/// (QMSum from `fetch_qmsum.py`, a generated corpus), comma-separated, to measure without a floor.
struct AskRetrievalTests {
    private static func folder() throws -> URL {
        try #require(Bundle.module.url(forResource: "Fixtures/ask-corpora", withExtension: nil))
    }

    private static func questions() throws -> [KnowledgeQuestionSet.Question] {
        let data = try Data(contentsOf: folder().appendingPathComponent("knowledge-questions/questions.json"))
        return try JSONDecoder().decode(KnowledgeQuestionSet.self, from: data).questions
    }

    /// The kinds the retrieval measure asks (`AskRetrievalBenchmark`).
    private static func isSearched(_ question: KnowledgeQuestionSet.Question) -> Bool {
        !["followup", "document"].contains(question.kind)
    }

    private static func fixture(_ name: String) throws -> KnowledgeFixture {
        try JSONDecoder().decode(KnowledgeFixture.self, from: Data(contentsOf: folder().appendingPathComponent("knowledge/\(name).json")))
    }

    @Test func everyWrittenClaimFitsTheRegistryAndQuotesItsSegment() throws {
        for name in Set(try Self.questions().map(\.fixture)) {
            let fixture = try Self.fixture(name)
            let kinds = Dictionary(uniqueKeysWithValues: fixture.expected.entities.map { ($0.ref, KnowledgeEntityKind(rawValue: $0.kind)) })
            let said = Dictionary(uniqueKeysWithValues: fixture.sources.flatMap { source in
                source.segments.map { ("\(source.id)/\($0.id)", $0.text) }
            })
            #expect(fixture.sources.count <= KnowledgeSourceSet.maximumMeetings, "\(name): more meetings than a scoped read holds")
            for claim in fixture.expected.assertions {
                let predicate = try #require(KnowledgePredicate(rawValue: claim.predicate), "\(name) \(claim.ref)")
                #expect(KnowledgeModality(rawValue: claim.modality) != nil && KnowledgeClaimKind(rawValue: claim.claimKind) != nil,
                        "\(name) \(claim.ref)")
                let subject = try #require(kinds[claim.subject] ?? nil, "\(name) \(claim.ref)")
                let value = try claim.value.map { value in
                    try JSONDecoder().decode(KnowledgeTypedValue.self, from: JSONSerialization.data(withJSONObject: [
                        "type": value.type, "value": value.value, "unit": value.unit, "precision": value.precision,
                    ].compactMapValues { $0 }))
                }
                #expect(predicate.violation(subjectKind: subject, objectKind: claim.object.flatMap { kinds[$0] ?? nil }, value: value) == nil,
                        "\(name) \(claim.ref)")
                for cited in claim.evidence {
                    #expect(cited.segmentIDs.contains { said["\(cited.source)/\($0)"]?.contains(cited.quote) ?? false }, "\(name) \(claim.ref)")
                }
            }
            #expect(!(try KnowledgeWikiProjector.project(KnowledgeFixtureTimeline.load(name, in: "Fixtures/ask-corpora/knowledge").snapshot)).isEmpty)
        }
    }

    @Test func everyWrittenQuestionCanBeAnsweredAndCitedFromItsCorpus() throws {
        for question in try Self.questions() {
            let fixture = try Self.fixture(question.fixture)
            let score = KnowledgeAnswerScorer.score(
                .init(stated: Set(question.expected), refused: question.mustRefuse, cited: Set(question.citable)),
                against: question.expectation(in: fixture),
                resolvable: Set(fixture.sources.flatMap { source in source.segments.map { "\(source.id)/\($0.id)" } }))
            #expect(score.isCorrectAndCited && score.citationsGrounded, "\(question.id)")
            #expect(question.mustRefuse == question.expected.isEmpty, "\(question.id)")
        }
    }

    @Test func searchFindsTheEvidenceOfTheWrittenQuestions() throws {
        let results = try AskRetrievalBenchmark(folder: Self.folder()).run()
        AskRetrievalBenchmark.lines(results).forEach { print($0) }
        #expect(results.count == (try Self.questions()).filter { !$0.expected.isEmpty && Self.isSearched($0) }.count)
        let all = AskRetrievalBenchmark.Metrics(results), direct = AskRetrievalBenchmark.Metrics(results.filter { !$0.isParaphrase })
        print(all.line("corpus=written kind=all"))
        // The ranking has no randomness, so a drop is the search or the passages changing, not noise. Observed 0.985 for the
        // directly worded questions on 2026-12-22, 1.000 since words also match by their beginning. Paraphrases have their
        // floor in the one-library test, where ten results are not a good part of everything there is.
        #expect(direct.hitAt10 >= 0.97)
    }

    /// All the written meetings searched at once: what a person's library is like, and where a paraphrase is really lost.
    @Test func searchFindsTheEvidenceInOneLibrary() throws {
        let results = try AskRetrievalBenchmark(folder: Self.folder()).run(asOneLibrary: true)
        func metrics(_ label: String, _ isIncluded: (AskRetrievalBenchmark.Result) -> Bool) -> AskRetrievalBenchmark.Metrics {
            let metrics = AskRetrievalBenchmark.Metrics(results.filter(isIncluded))
            print(metrics.line("corpus=library \(label)"))
            return metrics
        }
        let direct = metrics("wording=direct") { !$0.isParaphrase }
        _ = metrics("wording=paraphrase language=en") { $0.isParaphrase && $0.group.hasPrefix("en-") }
        _ = metrics("wording=paraphrase language=pt") { $0.isParaphrase && $0.group.hasPrefix("pt-") }
        let paraphrase = metrics("wording=paraphrase") { $0.isParaphrase }
        // Observed 0.982 and 0.298 over the eight series (2026-12-22). A larger library is a harder one: with four, 1.000 and 0.443.
        #expect(direct.hitAt10 >= 0.95 && paraphrase.hitAt10 >= 0.27)
    }

    /// The same questions against the compiled claims, through the search the knowledge tools use.
    @Test func knowledgeSearchFindsTheClaimsOfTheWrittenQuestions() throws {
        var results: [AskRetrievalBenchmark.Result] = []
        for (name, asked) in Dictionary(grouping: try Self.questions(), by: \.fixture).sorted(by: { $0.key < $1.key }) {
            let timeline = try KnowledgeFixtureTimeline.load(name, in: "Fixtures/ask-corpora/knowledge")
            let index = try KnowledgeSearchIndex(pages: KnowledgeWikiProjector.project(timeline.snapshot),
                                                 meetingIDs: Set(timeline.snapshot.facts.map(\.source.meetingID)))
            for question in asked where !question.expected.isEmpty && Self.isSearched(question) {
                let hits = KnowledgeSearchIndex.folding(try index.search(query: question.question))
                let ranks = question.expected.map { ref -> Int? in
                    guard let claim = timeline.assertions[ref] else { return nil }
                    return hits.firstIndex { $0.assertionIDs.contains(claim) }.map { $0 + 1 }
                }
                results.append(.init(question: question.id, group: "knowledge:\(name) \(question.kind)",
                                     isParaphrase: question.traits?.contains("paraphrase") ?? false, ranks: ranks))
            }
        }
        AskRetrievalBenchmark.lines(results).forEach { print($0) }
        for isParaphrase in [false, true] {
            print(AskRetrievalBenchmark.Metrics(results.filter { $0.isParaphrase == isParaphrase })
                .line("corpus=knowledge:written wording=\(isParaphrase ? "paraphrase" : "direct")"))
        }
        #expect(!results.isEmpty)
    }

    @Test func extraCorporaAreMeasuredWhenTheEnvironmentNamesThem() throws {
        let named = (ProcessInfo.processInfo.environment["KURN_ASK_RETRIEVAL"] ?? "").split(separator: ",").map(String.init)
        for path in named {
            let results = try AskRetrievalBenchmark(folder: URL(fileURLWithPath: path, isDirectory: true)).run()
            #expect(!results.isEmpty, "\(path) has nothing to measure")
            AskRetrievalBenchmark.lines(results).forEach { print($0) }
        }
    }

    @Test func metricsCountTheBestAndTheWorstPartApart() {
        typealias Result = AskRetrievalBenchmark.Result
        let metrics = AskRetrievalBenchmark.Metrics([
            Result(question: "a", group: "c fact", isParaphrase: false, ranks: [2, 11]),
            Result(question: "b", group: "c fact", isParaphrase: true, ranks: [1, 3]),
            Result(question: "c", group: "c fact", isParaphrase: true, ranks: [nil]),
        ])
        #expect(metrics.hitAt10 == 2.0 / 3 && metrics.allAt10 == 1.0 / 3 && metrics.reciprocalRank == 0.5)
        #expect(AskRetrievalBenchmark.Metrics([]).hitAt10 == 0)
    }
}
