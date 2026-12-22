import Foundation
import Testing
@testable import KurnKnowledge

/// The parts of the Ask evaluation that need no judge: citations read from the answer, answer keys, and what an extraction found.
struct KnowledgeAnswerCheckTests {
    private let meetings = [
        KnowledgeAnswerCitations.Meeting(
            id: "m1", names: ["m1 (2026-06-01, internalMeeting)", "2026-06-01", "June 1"],
            segments: [.init(id: "s1", startMs: 0, endMs: 20_000), .init(id: "s2", startMs: 20_400, endMs: 31_000),
                       .init(id: "s3", startMs: 31_400, endMs: 40_000)],
            passages: [0..<40_000]),
        KnowledgeAnswerCitations.Meeting(
            id: "m12", names: ["2026-06-08"],
            segments: [.init(id: "s1", startMs: 0, endMs: 5_000), .init(id: "s2", startMs: 3_725_000, endMs: 3_730_000)]),
    ]

    private func cited(_ answer: String, citable: Set<String> = ["m1/s2", "m12/s2"]) -> Set<String> {
        KnowledgeAnswerCitations.cited(in: answer, meetings: meetings, citable: citable)
    }

    @Test func aMomentCitesTheSegmentItStartsOrFallsIn() {
        #expect(cited("Approved (m1, [0:20]).") == ["m1/s2"])
        #expect(cited("Approved in m1 at 0:25.") == ["m1/s2"])
        #expect(cited("Approved (m1/s2).") == ["m1/s2"])
        #expect(cited("On 2026-06-08 [1:02:05] they agreed.") == ["m12/s2"])
    }

    @Test func theStartOfASearchPassageCitesTheEvidenceInsideIt() {
        // The search result shows 0:00, where the passage starts; the fact is said 20 seconds into it.
        #expect(cited("Approved, m1 [0:00].") == ["m1/s2"])
        // A passage that holds none of the question's evidence cites its own first segment, not the evidence.
        #expect(cited("Approved, m1 [0:00].", citable: ["m12/s2"]) == ["m1/s1"])
    }

    @Test func theMeetingMayBeNamedAfterTheMomentOrElsewhereInTheAnswer() {
        #expect(cited("[0:20] in the June 1 meeting.") == ["m1/s2"])
        #expect(cited("m12 came later; the approval was at [0:20], in m1.") == ["m1/s2"])
        #expect(cited("m12 is not m1.") == [])
    }

    @Test func aMomentThatMatchesNothingIsKeptAsUnseen() {
        #expect(cited("m1 [9:59]") == ["m1/unseen"])
        #expect(cited("It was said at [0:20].") == ["unnamed/unseen"])
        #expect(KnowledgeAnswerCitations.cited(in: "At [0:20].", meetings: [meetings[0]], citable: ["m1/s2"]) == ["m1/s2"])
    }

    @Test func rangesAndClocksInsideDatesAreNotExtraMoments() {
        #expect(cited("m1 [0:20–0:31]") == ["m1/s2"])
        #expect(cited("m1, held 2026-06-01T14:00:00Z") == [])
    }

    @Test func aKeySettlesOnlyAnAnswerWithEveryFactAndNoTemptingOne() {
        let expected = ["a1": ["450 thousand", "450,000"], "a2": ["450 thousand", "450,000"]]
        #expect(KnowledgeAnswerKey.settles("They approved $450,000.", expected: expected, tempting: ["600 thousand"]))
        #expect(!KnowledgeAnswerKey.settles("They approved $1,450,0001.", expected: expected, tempting: []))
        #expect(!KnowledgeAnswerKey.settles("First 600 thousand, then 450 thousand.", expected: expected, tempting: ["600 thousand"]))
        #expect(!KnowledgeAnswerKey.settles("Security and Finance.", expected: ["a1": ["Security"], "a2": ["Analytics"]], tempting: []))
        #expect(KnowledgeAnswerKey.settles("É o time de seguranca.", expected: ["a1": ["Segurança"]], tempting: []))
        #expect(!KnowledgeAnswerKey.settles("Anything.", expected: [:], tempting: []))
        #expect(!KnowledgeAnswerKey.settles("450 thousand", expected: ["a1": ["50 thousand", ""]], tempting: []))
    }

    @Test func aRightAnswerIsCountedApartFromARightlyCitedOne() {
        let expectation = KnowledgeAnswerScorer.Expectation(expected: ["a1"], forbidden: [], mustRefuse: false,
                                                            citable: ["m1/s2"], evidence: ["a1": ["m1/s2"]])
        func score(_ cited: Set<String>) -> KnowledgeAnswerScorer.Score {
            KnowledgeAnswerScorer.score(.init(stated: ["a1"], refused: false, cited: cited), against: expectation,
                                        resolvable: ["m1/s1", "m1/s2"])
        }
        #expect(score([]).isCorrect && !score([]).isCorrectAndCited)
        #expect(score(["m1/s2"]).isCorrectAndCited)
        // Context cited beside the evidence is not strict grounding, but the claim can still be followed.
        #expect(score(["m1/s1", "m1/s2"]).isCorrectAndCited && !score(["m1/s1", "m1/s2"]).citationsGrounded)
        let summary = KnowledgeAnswerScorer.summary([score([]), score(["m1/s2"])])
        #expect(summary.correct == 2 && summary.correctAndCited == 1 && summary.claimsCited == 0.5)
    }

    @Test func anExtractionIsScoredByTheFactsItFoundWhateverTheNamesFraming() throws {
        typealias Fact = KnowledgeExtractionScorer.Fact
        let golden = [
            Fact(subject: ["Security team"], predicate: .blocks, object: ["Project Kestrel Lagoon"], polarity: .positive),
            Fact(subject: ["Capacity plan"], predicate: .dueOn, object: ["2026-08-12"], polarity: .positive),
        ]
        let extracted = [
            Fact(subject: ["the Security team"], predicate: .blocks, object: ["Kestrel Lagoon"], polarity: .positive),
            Fact(subject: ["Capacity plan"], predicate: .dueOn, object: ["2026-08-13"], polarity: .positive),
        ]
        let report = KnowledgeExtractionScorer.score(extracted, against: golden)
        #expect(report.found == 1 && report.recall == 0.5 && report.unmatched == 1)
        #expect(report.recallByPredicate == [.blocks: 1, .dueOn: 0])
        #expect(KnowledgeExtractionScorer.score([], against: []).recall == 1)
        let number = try JSONDecoder().decode(KnowledgeTypedValue.self, from: Data(#"{"type":"number","value":"450000","unit":"USD"}"#.utf8))
        #expect(KnowledgeExtractionScorer.text(number) == "450000")
        let denied = Fact(subject: ["Security team"], predicate: .blocks, object: ["Kestrel Lagoon"], polarity: .negative)
        #expect(KnowledgeExtractionScorer.score([denied], against: golden).found == 0)
    }
}
