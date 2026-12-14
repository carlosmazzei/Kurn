import Foundation
import Testing
@testable import KurnKnowledge

struct KnowledgeLibraryNameMatchTests {
    @Test func anEmptyOrWhitespaceQueryMatchesEverything() {
        #expect(KnowledgeLibraryNameMatch.matches(query: "", name: "Example portal"))
        #expect(KnowledgeLibraryNameMatch.matches(query: "   ", name: "Example portal"))
        #expect(KnowledgeLibraryNameMatch.matches(query: " \n ", name: "", aliases: []))
    }

    @Test func everyTokenMustPrefixSomeNameTokenInAnyOrder() {
        #expect(KnowledgeLibraryNameMatch.matches(query: "exa por", name: "Example portal"))
        #expect(KnowledgeLibraryNameMatch.matches(query: "portal", name: "Example portal"))
        #expect(KnowledgeLibraryNameMatch.matches(query: "example portal", name: "Example portal"))
        #expect(!KnowledgeLibraryNameMatch.matches(query: "exa zzz", name: "Example portal"))
        // A token is a prefix, not a substring: "ampl" does not start "example" anywhere but inside.
        #expect(!KnowledgeLibraryNameMatch.matches(query: "ampl", name: "Example portal"))
    }

    @Test func aTokenMayPrefixAnAliasToken() {
        #expect(KnowledgeLibraryNameMatch.matches(query: "ori", name: "Example portal", aliases: ["Orion workspace"]))
        #expect(KnowledgeLibraryNameMatch.matches(query: "work", name: "Example portal", aliases: ["Orion workspace"]))
        #expect(KnowledgeLibraryNameMatch.matches(query: "por work", name: "Example portal", aliases: ["Orion workspace"]))
        #expect(!KnowledgeLibraryNameMatch.matches(query: "zzz", name: "Example portal", aliases: ["Orion workspace"]))
    }

    @Test func matchingFoldsCaseAndDiacriticsLikeTheResolver() {
        #expect(KnowledgeLibraryNameMatch.matches(query: "orión", name: "Orion portal"))
        #expect(KnowledgeLibraryNameMatch.matches(query: "ORION", name: "orion portal"))
        #expect(KnowledgeLibraryNameMatch.matches(query: "sao", name: "São Paulo office"))
    }

    @Test func aTokenThatPrefixesNothingFails() {
        #expect(!KnowledgeLibraryNameMatch.matches(query: "zzzz", name: "Example portal", aliases: ["Orion workspace"]))
        #expect(!KnowledgeLibraryNameMatch.matches(query: "task", name: "Example portal"))
    }
}
