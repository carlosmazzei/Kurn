import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// A `same_as` suggestion found by spelling says so, so the model can tell a misspelling from a shared word.
struct ChatKnowledgeSameAsTextTests {
    private static func entity(_ name: String) -> KnowledgeWikiSnapshot.Entity {
        KnowledgeWikiSnapshot.Entity(id: UUID(), kind: .technology, name: name, aliases: [], targetID: nil)
    }

    @Test func aMisspelledPairNamesItsSpellingSignal() throws {
        let entities = [Self.entity("Kubernets"), Self.entity("Kubernetes")]
        let result = try KnowledgeInference.deriveSameAsCandidates(from: entities, profile: .experimental)
        let candidate = try #require(result.candidates.first)
        let names = Dictionary(uniqueKeysWithValues: entities.map { ($0.id, $0.name) })
        let line = ChatKnowledgeToolText.sameAsCandidate(candidate, names: names).text
        #expect(line.contains("because: similar spelling 0.90"))
        #expect(line.contains("needs human review"))
        #expect(!line.contains("shared words"))
    }

    @Test func anExactNamePairDoesNotClaimASpellingSignal() throws {
        let entities = [Self.entity("Client Portal"), Self.entity("client portal")]
        let result = try KnowledgeInference.deriveSameAsCandidates(from: entities, profile: .experimental)
        let candidate = try #require(result.candidates.first)
        let names = Dictionary(uniqueKeysWithValues: entities.map { ($0.id, $0.name) })
        let line = ChatKnowledgeToolText.sameAsCandidate(candidate, names: names).text
        #expect(line.contains("same name") && !line.contains("similar spelling"))
    }
}
