import Foundation
import Testing
@testable import KurnCore

/// G1: spelling similarity in the review-only resolver (roadmap, "K7 follow-ups from the Graphiti review").
struct KnowledgeEntitySpellingTests {
    private func id(_ suffix: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", suffix))! }

    private func value(_ suffix: Int, _ name: String, kind: KnowledgeEntityKind = .technology) -> KnowledgeEntityResolutionValue {
        KnowledgeEntityResolutionValue(id: id(suffix), kind: kind, name: name)
    }

    private func similarity(_ first: String, _ second: String) -> Double? {
        KnowledgeEntityResolver.spellingSimilarity(KnowledgeEntityResolver.normalizedName(first),
                                                   KnowledgeEntityResolver.normalizedName(second))
    }

    @Test func anASRMisspellingIsAReviewCandidateThatWordsAloneMiss() throws {
        let query = value(1, "Kubernets")
        let matches = try KnowledgeEntityResolver.rank(query, candidates: [value(2, "Kubernetes")], profile: .experimental)
        let match = try #require(matches.first)
        #expect(!match.exactName && !match.aliasMatch && match.tokenSimilarity == 0)
        #expect(abs((match.characterSimilarity ?? 0) - 0.9) < 0.000_001)
        // Only the name-similarity share: 0.9 × 0.25.
        #expect(abs(match.score - 0.225) < 0.000_001)
        #expect(match.requiresHumanReview)
    }

    @Test func spacesAndAccentsDoNotHideTheSameSpelling() throws {
        #expect(abs((similarity("cuber netes", "Kubernetes") ?? 0) - 0.9) < 0.000_001)
        let people = try KnowledgeEntityResolver.rank(value(1, "Moreyra", kind: .person),
                                                      candidates: [value(2, "Moreira", kind: .person)], profile: .experimental)
        #expect(people.count == 1 && people.first?.requiresHumanReview == true)
        #expect(similarity("Joao Gonçalves", "João Goncalves") == 1)
    }

    @Test func shortOrRepetitiveNamesAreLeftToExactMatching() throws {
        #expect(similarity("Alex", "Alix") == nil)
        #expect(similarity("API", "APIs") == nil)
        #expect(similarity("aaaaaaa", "aaaaaab") == nil)
        #expect(try KnowledgeEntityResolver.rank(value(1, "Alex", kind: .person),
                                                 candidates: [value(2, "Alix", kind: .person)], profile: .experimental).isEmpty)
    }

    @Test func differentNamesStayApart() throws {
        #expect((similarity("Example Portal", "Example Platform") ?? 0) < KnowledgeEntityResolver.spellingCandidateThreshold)
        #expect((similarity("Marketing", "Marketplace") ?? 0) < KnowledgeEntityResolver.spellingCandidateThreshold)
        // Lengths alone rule the pair out, so it is not measured.
        #expect(similarity("Billing", "Billing Platform Migration") == nil)
        let matches = try KnowledgeEntityResolver.rank(value(1, "Example Portal", kind: .project),
                                                       candidates: [value(2, "Example Platform", kind: .project)], profile: .experimental)
        #expect(matches.isEmpty)
    }

    @Test func similarityIsSymmetricAndAnExactNameKeepsItsScore() throws {
        #expect(similarity("Kubernets", "Kubernetes") == similarity("Kubernetes", "Kubernets"))
        let exact = try KnowledgeEntityResolver.rank(value(1, "Client Portal", kind: .project),
                                                     candidates: [value(2, "client portal", kind: .project)], profile: .experimental)
        #expect(exact.first?.characterSimilarity == nil)
        #expect(abs((exact.first?.score ?? 0) - 0.85) < 0.000_001)
    }

    @Test func aMatchSavedBeforeSpellingExistedStillDecodes() throws {
        let json = #"{"entityID":"00000000-0000-0000-0000-000000000002","score":0.85,"exactName":true,"aliasMatch":false,"tokenSimilarity":1}"#
        let match = try JSONDecoder().decode(KnowledgeEntityResolutionMatch.self, from: Data(json.utf8))
        #expect(match.characterSimilarity == nil && match.exactName)
    }

    @Test func aMisspelledPairIsASameAsSuggestionAndNothingElseChanges() throws {
        let entities = [
            KnowledgeWikiSnapshot.Entity(id: id(1), kind: .technology, name: "Kubernets", aliases: [], targetID: nil),
            KnowledgeWikiSnapshot.Entity(id: id(2), kind: .technology, name: "Kubernetes", aliases: [], targetID: nil)
        ]
        let result = try KnowledgeInference.deriveSameAsCandidates(from: entities, profile: .experimental)
        #expect(result.candidates.count == 1)
        #expect(result.candidates.first?.characterSimilarity.map { $0 >= KnowledgeEntityResolver.spellingCandidateThreshold } == true)
        #expect(result.candidates.first?.requiresHumanReview == true)
    }
}
