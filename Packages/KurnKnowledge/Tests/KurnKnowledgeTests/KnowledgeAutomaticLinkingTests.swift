//
//  KnowledgeAutomaticLinkingTests.swift
//  KurnCoreTests
//
//  The automatic link rules: people never link, ambiguity never links,
//  case/diacritics fold, kinds never cross, the result is order-independent,
//  and the exact-name rule wins before the exact-alias rule is tried.
//

import Foundation
import Testing
@testable import KurnKnowledge

private func entity(_ name: String, _ kind: KnowledgeEntityKind = .project,
                    aliases: [String] = []) -> KnowledgeEntityResolutionValue {
    KnowledgeEntityResolutionValue(id: UUID(), kind: kind, name: name, aliases: aliases)
}

@Suite("Automatic exact-name linking")
struct KnowledgeAutomaticLinkingTests {
    @Test func aSingleSameNameMatchLinksNewToExisting() {
        let existing = entity("Project Orion")
        let new = entity("project orion")
        let links = KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [existing])
        #expect(links == [.init(sourceID: new.id, targetID: existing.id)])
    }

    @Test func peopleNeverLinkEvenWithAnIdenticalName() {
        let existing = entity("Alex Moreno", .person)
        let new = entity("alex moreno", .person)
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [existing]).isEmpty)
    }

    @Test func twoExistingEntitiesWithTheSameNameLinkNothing() {
        let a = entity("Project Orion")
        let b = entity("project orion")
        let new = entity("PROJECT ORION")
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [a, b]).isEmpty)
    }

    @Test func diacriticsCaseAndWhitespaceFold() {
        let existing = entity("Projet Oríon")
        let new = entity("  projet   orion ")
        let links = KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [existing])
        #expect(links == [.init(sourceID: new.id, targetID: existing.id)])
    }

    @Test func aDifferentKindNeverLinks() {
        let existing = entity("Mercury", .system)
        let new = entity("mercury", .metric)
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [existing]).isEmpty)
    }

    @Test func aliasesPlayNoPartInTheExactNameRule() {
        let existing = entity("Orion workspace", aliases: ["Project Orion"])
        let new = entity("Project Orion")
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [existing]).isEmpty)
        let sameName = entity("Project Orion", aliases: ["Orion workspace"])
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [sameName]).count == 1)
    }

    @Test func anAliasOnTheExistingSideLinks() {
        let existing = entity("Orion workspace", aliases: ["Project Orion"])
        let new = entity("Project Orion")
        let links = KnowledgeAutomaticLinking.links(new: [new], existing: [existing])
        #expect(links == [.init(sourceID: new.id, targetID: existing.id, rule: .exactAlias)])
    }

    @Test func anAliasOnTheNewSideLinksToAnExistingName() {
        let existing = entity("Project Orion")
        let new = entity("Orion workspace", aliases: ["project orion"])
        let links = KnowledgeAutomaticLinking.links(new: [new], existing: [existing])
        #expect(links == [.init(sourceID: new.id, targetID: existing.id, rule: .exactAlias)])
    }

    @Test func twoAliasesMatchingEachOtherLink() {
        let existing = entity("Orion workspace", aliases: ["Red Orion"])
        let new = entity("Orion programme", aliases: ["  red orion "])
        let links = KnowledgeAutomaticLinking.links(new: [new], existing: [existing])
        #expect(links == [.init(sourceID: new.id, targetID: existing.id, rule: .exactAlias)])
    }

    @Test func aSingleTokenNameIsNeverLinked() {
        let existing = entity("Budget")
        let new = entity("budget")
        #expect(KnowledgeAutomaticLinking.links(new: [new], existing: [existing]).isEmpty)
        // Two tokens still links.
        let named = entity("Data Platform")
        let fresh = entity("data platform")
        #expect(KnowledgeAutomaticLinking.links(new: [fresh], existing: [named]).count == 1)
    }

    @Test func aSingleTokenAliasDoesNotLinkEither() {
        let existing = entity("Internal tooling", aliases: ["Portal"])
        let new = entity("Portal workspace", aliases: ["portal"])
        #expect(KnowledgeAutomaticLinking.links(new: [new], existing: [existing]).isEmpty)
        let billing = entity("Internal tooling", aliases: ["Billing Portal"])
        let fresh = entity("Portal workspace", aliases: ["billing portal"])
        #expect(KnowledgeAutomaticLinking.links(new: [fresh], existing: [billing]).count == 1)
    }

    @Test func isGuardedCountsNormalizedTokens() {
        #expect(KnowledgeAutomaticLinking.isGuarded("Budget"))
        #expect(KnowledgeAutomaticLinking.isGuarded("  platform "))
        #expect(KnowledgeAutomaticLinking.isGuarded(""))
        #expect(!KnowledgeAutomaticLinking.isGuarded("Data Platform"))
        // Punctuation splits tokens; digits count.
        #expect(!KnowledgeAutomaticLinking.isGuarded("Orion-2"))
        #expect(KnowledgeAutomaticLinking.isGuarded("Orion-"))
    }

    @Test func anExactNameMatchWinsBeforeTheAliasRuleIsTried() {
        let aliased = entity("Orion workspace", aliases: ["Project Orion"])
        let named = entity("Project Orion")
        let new = entity("project orion")
        #expect(KnowledgeAutomaticLinking.links(new: [new], existing: [aliased, named])
            == [.init(sourceID: new.id, targetID: named.id, rule: .exactName)])
    }

    @Test func twoAliasCandidatesLinkNothing() {
        let a = entity("Orion workspace", aliases: ["Project Orion"])
        let b = entity("Orion programme", aliases: ["project orion"])
        let new = entity("Project Orion")
        #expect(KnowledgeAutomaticLinking.links(new: [new], existing: [a, b]).isEmpty)
    }

    @Test func aPersonIsNeverAliasLinkedEither() {
        let existing = entity("Alex Moreno", .person, aliases: ["Alex"])
        let new = entity("Alex", .person)
        #expect(KnowledgeAutomaticLinking.links(new: [new], existing: [existing]).isEmpty)
    }

    @Test func anAliasMatchAcrossKindsNeverLinks() {
        let existing = entity("Orion workspace", .system, aliases: ["Project Orion"])
        let new = entity("Project Orion", .metric)
        #expect(KnowledgeAutomaticLinking.links(new: [new], existing: [existing]).isEmpty)
    }

    /// The rule's alias relation is the same one the resolver scores: the
    /// rule must find exactly the pairs `knownReference` reports as an alias
    /// match, and only those.
    @Test func theAliasRuleAgreesWithTheResolversAliasRelation() throws {
        let pairs: [(KnowledgeEntityResolutionValue, KnowledgeEntityResolutionValue)] = [
            (entity("Orion workspace", aliases: ["Project Orion"]), entity("Project Orion")),
            (entity("Orion workspace", aliases: ["Red Orion"]), entity("Orion programme", aliases: ["red orion"])),
            (entity("Orion workspace"), entity("Orion programme", aliases: ["orion workspace"])),
            (entity("Orion workspace", aliases: ["Orion"]), entity("Orion programme")),
            (entity("Orion workspace", aliases: ["Orion"]), entity("Project Orion", .metric))
        ]
        for (existing, new) in pairs {
            let match = try KnowledgeEntityResolver.knownReference(new, target: existing, profile: .experimental)
            let alias = match?.aliasMatch == true
            let links = KnowledgeAutomaticLinking.links(new: [new], existing: [existing])
            #expect(links == (alias ? [.init(sourceID: new.id, targetID: existing.id, rule: .exactAlias)] : []))
        }
    }

    @Test func aNearNameIsNotAMatch() {
        let existing = entity("Project Orion")
        let new = entity("Project Orion Mobile")
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [existing]).isEmpty)
    }

    @Test func linksAreOrderIndependentAndDeterministic() {
        let a = entity("Project Orion")
        let b = entity("Data Platform", .team)
        let n1 = entity("project orion")
        let n2 = entity("data platform", .team)
        let forward = KnowledgeAutomaticLinking.exactNameLinks(new: [n1, n2], existing: [a, b])
        let backward = KnowledgeAutomaticLinking.exactNameLinks(new: [n2, n1], existing: [b, a])
        #expect(forward == backward)
        #expect(Set(forward.map(\.sourceID)) == [n1.id, n2.id])
        #expect(forward.first { $0.sourceID == n1.id }?.targetID == a.id)
        #expect(forward.first { $0.sourceID == n2.id }?.targetID == b.id)
    }

    @Test func anEmptyOrNoMatchInputLinksNothing() {
        let new = entity("Project Orion")
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: []).isEmpty)
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [], existing: [new]).isEmpty)
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [entity("  ")], existing: [new]).isEmpty)
    }
}
