import Foundation
import Testing
@testable import KurnKnowledge

/// G2: known entities in the extraction input. Names are synthetic.
struct KnowledgeKnownEntitiesTests {
    private func id(_ value: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
    }

    private func value(_ number: Int, _ name: String, _ kind: KnowledgeEntityKind = .project,
                       aliases: [String] = []) -> KnowledgeEntityResolutionValue {
        KnowledgeEntityResolutionValue(id: id(number), kind: kind, name: name, aliases: aliases)
    }

    @Test func offersOnlyMentionedEntitiesBestMentionFirst() {
        let candidates = [
            value(1, "Example Billing Portal"),
            value(2, "Example Data Lake", aliases: ["the lake"]),
            value(3, "Quarterly Forecast"),
            value(4, "Unrelated Initiative"),
            value(5, "Ana Ribeiro", .person)
        ]
        let texts = ["The Example Billing Portal ships Friday.", "Ana said the lake is late.", "Forecasts are in."]
        let selected = KnowledgeKnownEntities.select(candidates, mentionedIn: texts)
        // Full name, then alias, then a distinctive word ("ribeiro" is not said; "forecast" is not "forecasts").
        #expect(selected.map(\.id) == [id(1), id(2)])
        #expect(selected[1].aliases == ["the lake"])
    }

    @Test func aDistinctiveWordOfTheNameIsEnoughButAShortOneIsNot() {
        let candidates = [value(1, "Example Portal"), value(2, "Data Ops")]
        let selected = KnowledgeKnownEntities.select(candidates, mentionedIn: ["The portal and the data team met."])
        #expect(selected.map(\.id) == [id(1)])
    }

    @Test func caseAndAccentsDoNotMatterAndOrderDoesNot() {
        let candidates = [value(2, "Projeto Água"), value(1, "Example Portal")]
        let texts = ["o PROJETO AGUA e o example portal"]
        let forward = KnowledgeKnownEntities.select(candidates, mentionedIn: texts)
        let backward = KnowledgeKnownEntities.select(candidates.reversed(), mentionedIn: texts)
        #expect(forward == backward)
        #expect(forward.map(\.id) == [id(1), id(2)])
    }

    @Test func limitsLongNamesAliasesAndDuplicates() {
        let long = String(repeating: "Example ", count: 20)
        let candidates = [
            value(1, long),
            value(2, "Example Portal", aliases: ["one", "two", "three", "four", "portal two"]),
            value(2, "Example Portal copy"),
            value(3, "Example Gateway")
        ]
        let selected = KnowledgeKnownEntities.select(candidates, mentionedIn: ["example portal two and the gateway"], limit: 1)
        #expect(selected.count == 1)
        #expect(selected[0].id == id(2))
        #expect(selected[0].name == "Example Portal")
        #expect(selected[0].aliases == ["two", "portal two", "one"])
        #expect(KnowledgeKnownEntities.select(candidates, mentionedIn: [long]).allSatisfy { $0.id != id(1) })
        #expect(KnowledgeKnownEntities.select(candidates, mentionedIn: ["portal"], limit: 0).isEmpty)
        #expect(KnowledgeKnownEntities.select(candidates, mentionedIn: ["", "  "]).isEmpty)
        #expect(KnowledgeKnownEntities.select([], mentionedIn: ["portal"]).isEmpty)
    }

    // MARK: - The extraction contract

    private let sources = [KnowledgeSourceSegment(id: "s1", startMs: 0, endMs: 1_000, text: "Example project is open.")]

    private func wire(known: Any?) throws -> Data {
        var entity: [String: Any] = ["ref": "e1", "kind": "project", "name": "Example project", "aliases": []]
        if let known { entity["knownEntity"] = known }
        let root: [String: Any] = ["version": 1, "entities": [entity], "assertions": [], "events": [], "examinedSegmentIDs": ["s1"]]
        return try JSONSerialization.data(withJSONObject: root)
    }

    @Test func anOfferedKnownEntityIsKeptAndRoundTrips() throws {
        let target = id(7)
        let document = try KnowledgeExtraction.decode(try wire(known: target.uuidString), segments: sources,
                                                      knownEntities: [target: .project])
        #expect(document.entities[0].knownEntity == target.uuidString)
        let again = try KnowledgeExtraction.decode(JSONEncoder().encode(document), segments: sources)
        #expect(again.entities[0].knownEntity == target.uuidString)
        let plain = try KnowledgeExtraction.decode(try wire(known: nil), segments: sources)
        #expect(plain.entities[0].knownEntity == nil)
        #expect(String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("knownEntity") == false)
    }

    @Test func anUnofferedOrMalformedKnownEntityRejectsThePass() throws {
        #expect(throws: KnowledgeExtractionError.unknownReference) {
            try KnowledgeExtraction.decode(try wire(known: id(8).uuidString), segments: sources, knownEntities: [id(7): .project])
        }
        #expect(throws: KnowledgeExtractionError.unknownReference) {
            try KnowledgeExtraction.decode(try wire(known: "k1"), segments: sources)
        }
        #expect(throws: KnowledgeExtractionError.invalidSchema) {
            try KnowledgeExtraction.decode(try wire(known: 3), segments: sources)
        }
        #expect(KnowledgeExtractionShape.diagnose(try wire(known: id(7).uuidString)) == nil)
    }

    @Test func aKnownEntityOfAnotherKindIsDroppedNotTheEntity() throws {
        let target = id(7)
        let document = try KnowledgeExtraction.decode(try wire(known: target.uuidString), segments: sources,
                                                      knownEntities: [target: .person])
        #expect(document.entities.count == 1)
        #expect(document.entities[0].knownEntity == nil)
    }

    // MARK: - The review candidate

    @Test func aKnownReferenceIsAReviewCandidateWithAtLeastTheExactNameScore() throws {
        let profile = try KnowledgeEntityResolutionProfile.experimental
        let query = value(1, "Billing Portal")
        let match = try #require(try KnowledgeEntityResolver.knownReference(query, target: value(2, "Example Billing Portal"), profile: profile))
        #expect(match.knownReference == true)
        #expect(match.requiresHumanReview)
        #expect(match.score == profile.exactNameWeight)
        #expect(match.exactName == false)
        #expect(match.tokenSimilarity > 0)
        let same = try #require(try KnowledgeEntityResolver.knownReference(query, target: value(3, "Billing Portal", aliases: ["BP"]), profile: profile))
        #expect(same.exactName)
        #expect(abs(same.score - (profile.exactNameWeight + profile.tokenWeight)) < 0.000_001)
        #expect(try KnowledgeEntityResolver.knownReference(query, target: value(1, "Billing Portal"), profile: profile) == nil)
        #expect(try KnowledgeEntityResolver.knownReference(query, target: value(4, "Billing Portal", .person), profile: profile) == nil)
        let lexical = try KnowledgeEntityResolver.rank(query, candidates: [value(3, "Billing Portal")], profile: profile)
        #expect(lexical.first?.knownReference == nil)
    }
}
