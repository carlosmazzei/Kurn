//
//  KnowledgeAutomaticLinkingTests.swift
//  KurnCoreTests
//
//  The exact normalized-name link rule: people never link, ambiguity never
//  links, case/diacritics fold, kinds never cross, and the result is
//  order-independent.
//

import Foundation
import Testing
@testable import KurnCore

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

    @Test func aliasesPlayNoPart() {
        let existing = entity("Orion workspace", aliases: ["Project Orion"])
        let new = entity("Project Orion")
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [existing]).isEmpty)
        let sameName = entity("Project Orion", aliases: ["Orion workspace"])
        #expect(KnowledgeAutomaticLinking.exactNameLinks(new: [new], existing: [sameName]).count == 1)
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
