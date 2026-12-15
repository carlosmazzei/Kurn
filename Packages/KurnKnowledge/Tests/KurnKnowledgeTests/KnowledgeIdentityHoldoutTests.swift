//
//  KnowledgeIdentityHoldoutTests.swift
//  KurnCoreTests
//
//  The entity-identity holdout: ground-truth labelling by exact normalized
//  equality (never resolver scoring), cross-meeting pair construction, and the
//  per-rule precision/recall report that gates automatic merging.
//

import Foundation
import Testing
@testable import KurnKnowledge

private typealias Holdout = KnowledgeIdentityHoldout

private func mention(_ source: String, _ segments: [String], _ entity: String, _ surface: String,
                     _ form: Holdout.Form) -> Holdout.Mention {
    Holdout.Mention(source: source, segmentIDs: segments, entity: entity, surface: surface, form: form)
}

private func observed(_ meeting: String, _ kind: KnowledgeEntityKind, _ name: String,
                      aliases: [String] = [], cites: Set<String>, known: UUID? = nil) -> Holdout.Observed {
    Holdout.Observed(id: UUID(), meeting: meeting, kind: kind, name: name, aliases: aliases,
                     citedSegmentIDs: cites, knownEntity: known)
}

private func labels(_ pairs: [UUID: String]) -> [UUID: Holdout.Label] {
    Dictionary(uniqueKeysWithValues: pairs.map { ($0.key, .entity($0.value)) })
}

private func row(_ report: Holdout.Report, _ rule: String,
                 kind: KnowledgeEntityKind? = nil) throws -> Holdout.Row {
    let found = report.rows.first { $0.rule == rule && $0.kind == kind }
    return try #require(found, "missing row for \(rule) \(kind.map(\.rawValue) ?? "overall")")
}

struct KnowledgeIdentityHoldoutLabellingTests {

    private let entities: [String: Holdout.Truth] = [
        "e1": Holdout.Truth(kind: .project, name: "Project Kestrel Lagoon", aliases: ["Kestrel Lagoon"]),
        "e2": Holdout.Truth(kind: .project, name: "Project Cedar Indigo", aliases: []),
        "e7": Holdout.Truth(kind: .project, name: "Mercury", aliases: []),
        "e8": Holdout.Truth(kind: .project, name: "Mercury", aliases: ["the Mercury review"]),
        "t9": Holdout.Truth(kind: .topic, name: "Cloud costs", aliases: [])
    ]
    private let mentions = [
        mention("m1", ["s1"], "e1", "Project Kestrel Lagoon", .canonical),
        mention("m2", ["s3"], "e1", "Kestrel Lagoon", .alias),
        mention("m2", ["s4"], "e2", "Project Cedar Indigo", .canonical),
        mention("m3", ["s9"], "e7", "Mercury", .canonical),
        mention("m3", ["s9"], "e8", "the Mercury review", .alias)
    ]

    @Test func labelMatchesByTheWrittenAliasSurface() {
        let entity = observed("m2", .project, "Kestrel Lagoon", cites: ["s3"])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id] == .entity("e1"))
    }

    @Test func labelMatchesByTheCanonicalNameWhenTheTextHadAnAlias() {
        // The model writes the canonical name where the segment wrote the alias;
        // the entity's planted names still label it.
        let entity = observed("m2", .project, "Project Kestrel Lagoon", cites: ["s3"])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id] == .entity("e1"))
    }

    @Test func labelMatchesByAnAliasTheModelReported() {
        let entity = observed("m2", .project, "Kestrel lagoon program", aliases: ["Kestrel Lagoon"],
                              cites: ["s3"])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id] == .entity("e1"))
    }

    @Test func anUncitedSegmentMentionFallsBackToTheTruthName() {
        // The gated rules match nothing (the only matching mention is in a segment this entity never
        // cited), so the name fallback labels it: the planted name singles out exactly one truth entity.
        let entity = observed("m2", .project, "Kestrel Lagoon", cites: ["s4"])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id] == .entity("e1"))
    }

    @Test func anEchoDerivedEntityWithNoCitedSegmentsLabelsByName() {
        // Echo mentions carry no fact: the model mints "Project Beacon Zephyr" citing nothing,
        // and the name alone singles out the planted entity.
        let echo = observed("m2", .project, "Project Cedar Indigo", cites: [])
        #expect(Holdout.label([echo], mentions: mentions, entities: entities)[echo.id] == .entity("e2"))
        let alias = observed("m2", .project, "Kestrel Lagoon", cites: [])
        #expect(Holdout.label([alias], mentions: mentions, entities: entities)[alias.id] == .entity("e1"))
    }

    @Test func aNameSharedByTwoTruthEntitiesIsAmbiguous() {
        let entity = observed("m3", .project, "Mercury", cites: [])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id]
                == .ambiguous(["e7", "e8"]))
    }

    @Test func aFillerNameAbsentFromTheTruthStaysUnknown() {
        let entity = observed("m1", .topic, "Pipelines", cites: [])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id] == .unknown)
        // Kind-gated: the same written name planted as a topic does not label a project.
        let project = observed("m1", .project, "Cloud costs", cites: [])
        #expect(Holdout.label([project], mentions: mentions, entities: entities)[project.id] == .unknown)
    }

    @Test func aCitedSegmentLabelsBeforeTheTruthNameFallback() {
        // Cites s9, whose mentions name e8 through its alias surface; the name fallback would also
        // reach e1 through the entity's "Kestrel Lagoon" alias — the gated rule wins alone.
        let entity = observed("m3", .project, "the Mercury review",
                              aliases: ["Kestrel Lagoon"], cites: ["s9"])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id] == .entity("e8"))
    }

    @Test func twoDifferentRefsInCitedSegmentsAreAmbiguous() {
        // "the Mercury review" normalizes differently per name set? No: e7's mention is "Mercury" and
        // e8's is "the Mercury review"; an observed entity named "Mercury" matches e7's surface AND e8's
        // truth alias in the same cited segment.
        let entity = observed("m3", .project, "Mercury", cites: ["s9"])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id]
                == .ambiguous(["e7", "e8"]))
    }

    @Test func nothingMatchingIsUnknown() {
        let entity = observed("m3", .project, "Zebra Initiative", cites: ["s9"])
        #expect(Holdout.label([entity], mentions: mentions, entities: entities)[entity.id] == .unknown)
    }

    @Test func framingWordsStripToTheSharedCore() {
        #expect(Holdout.stripped("the kestrel lagoon project", kind: .project) == "kestrel lagoon")
        #expect(Holdout.stripped("project kestrel lagoon", kind: .project) == "kestrel lagoon")
        #expect(Holdout.stripped("data platform team", kind: .team) == "data platform")
        #expect(Holdout.stripped("the mercury review", kind: .project) == "mercury review")
        // Only the kind's own word strips: "team" survives on a project, "project" on a team.
        #expect(Holdout.stripped("kestrel lagoon team", kind: .project) == "kestrel lagoon team")
        #expect(Holdout.stripped("kestrel lagoon project", kind: .team) == "kestrel lagoon project")
        // Other kinds strip only the leading "the".
        #expect(Holdout.stripped("the audit trail system", kind: .system) == "audit trail system")
    }

    @Test func labelMatchesThroughTheStrippedFraming() {
        // The model writes "the Kestrel Lagoon project" where the segment says "Project Kestrel
        // Lagoon" — no exact equality anywhere; both sides strip to "kestrel lagoon".
        let framed = observed("m1", .project, "the Kestrel Lagoon project", cites: ["s1"])
        #expect(Holdout.label([framed], mentions: mentions, entities: entities)[framed.id] == .entity("e1"))
        // The reverse framing — the model drops the word the segment carried — still strips equal
        // (e2 lists no alias for this, so only the strip labels it).
        let bare = observed("m2", .project, "Cedar Indigo", cites: ["s4"])
        #expect(Holdout.label([bare], mentions: mentions, entities: entities)[bare.id] == .entity("e2"))
    }

    @Test func theStripDoesNotInventALabelAcrossEntities() {
        // "Project Kestrel Meadow" strips to "kestrel meadow"; it must stay different from
        // "kestrel lagoon" even when both are framed.
        let meadow = mention("m1", ["s7"], "e9", "Project Kestrel Meadow", .canonical)
        let entity = observed("m1", .project, "the Kestrel Lagoon project", cites: ["s7"])
        #expect(Holdout.label([entity], mentions: [meadow],
                              entities: ["e9": Holdout.Truth(name: "Project Kestrel Meadow")])[entity.id]
                == .unknown)
    }

    @Test func labelDecodesFromFixtureJSON() throws {
        let json = Data(#"""
        {"mentions": [{"source": "m1", "segmentIDs": ["s1"], "entity": "e1",
                       "surface": "Kestrel Lagoon", "form": "alias"}]}
        """#.utf8)
        struct Wrapper: Decodable { let mentions: [Holdout.Mention] }
        let decoded = try JSONDecoder().decode(Wrapper.self, from: json)
        #expect(decoded.mentions == [mention("m1", ["s1"], "e1", "Kestrel Lagoon", .alias)])
    }
}

struct KnowledgeIdentityHoldoutPairTests {

    @Test func pairsJoinAcrossMeetingsOfOneKindOnly() {
        let a = observed("m1", .project, "One", cites: ["s1"])
        let sameMeeting = observed("m1", .project, "One again", cites: ["s2"])
        let otherKind = observed("m2", .person, "One person", cites: ["s3"])
        let unlabelled = observed("m2", .project, "Stray", cites: ["s4"])
        let b = observed("m2", .project, "Two", cites: ["s5"])
        let c = observed("m3", .project, "One more", cites: ["s6"])
        let all = [a, sameMeeting, otherKind, unlabelled, b, c]
        let mapping = labels([a.id: "e1", sameMeeting.id: "e1", otherKind.id: "e9", b.id: "e2", c.id: "e1"])
        let found = Holdout.pairs(all, labels: mapping)
        // Unlabelled entities never pair; same-meeting and cross-kind never pair. The labelled
        // sameMeeting entity still pairs with the ones in OTHER meetings.
        #expect(found.count == 5)
        #expect(Set(found.map { $0.same }) == [true, false])
        #expect(found.first { $0.a.id == a.id && $0.b.id == c.id }?.same == true)
        #expect(found.first { $0.a.id == sameMeeting.id && $0.b.id == c.id }?.same == true)
        #expect(found.first { $0.a.id == a.id && $0.b.id == b.id }?.same == false)
        #expect(found.first { $0.a.id == b.id && $0.b.id == c.id }?.same == false)
        #expect(!found.contains { $0.b.id == sameMeeting.id && $0.a.id == a.id })
    }
}

struct KnowledgeIdentityHoldoutScoreTests {

    private struct Scenario {
        let observed: [Holdout.Observed]
        let labels: [UUID: Holdout.Label]
        let pairs: [Holdout.Pair]
    }

    /// The corpus the report runs on:
    /// - e1 "Project Kestrel Lagoon" extracted canonically in m1 and m2 (exact, score 1.0),
    ///   and once by its alias in m3 (alias pair, score ~0.32);
    /// - e5 "Kestrel Lagoon Initiative" is a *different* project whose extraction writes the
    ///   "Kestrel Lagoon" alias — a collision that only fools the alias-inclusive rule.
    private func scenario() -> Scenario {
        let o1 = observed("m1", .project, "Project Kestrel Lagoon", aliases: ["Kestrel Lagoon"],
                          cites: ["s1"])
        let o2 = observed("m2", .project, "Project Kestrel Lagoon", aliases: ["Kestrel Lagoon"],
                          cites: ["s2"], known: o1.id)
        let o3 = observed("m3", .project, "Kestrel Lagoon", cites: ["s3"])
        let o4 = observed("m4", .project, "Kestrel Lagoon Initiative", aliases: ["Kestrel Lagoon"],
                          cites: ["s4"])
        let all = [o1, o2, o3, o4]
        let mapping = labels([o1.id: "e1", o2.id: "e1", o3.id: "e1", o4.id: "e5"])
        return Scenario(observed: all, labels: mapping, pairs: Holdout.pairs(all, labels: mapping))
    }

    @Test func exactNameIsPreciseButMissesAliasPairs() throws {
        let pairs = scenario().pairs
        #expect(pairs.count == 6)
        let report = try Holdout.score(pairs: pairs, profile: .experimental)
        let exact = try row(report, "exactName")
        #expect(exact.positives == 3 && exact.negatives == 3)
        #expect(exact.truePositives == 1 && exact.falsePositives == 0)
        #expect(exact.precision == 1.0 && exact.recall == 1.0 / 3.0)
    }

    @Test func aliasInclusionReachesEveryPositiveAndPaysOneCollision() throws {
        let pairs = scenario().pairs
        let report = try Holdout.score(pairs: pairs, profile: .experimental)
        let rule = try row(report, "exactOrAlias")
        #expect(rule.truePositives == 3)
        // (o1,o4), (o2,o4) and (o3,o4) all share the "kestrel lagoon" alias with a different entity.
        #expect(rule.falsePositives == 3)
        #expect(rule.recall == 1.0)
        #expect(rule.precision == 0.5)
    }

    @Test func scoreThresholdsAndKnownEntityAreMeasured() throws {
        let pairs = scenario().pairs
        let report = try Holdout.score(pairs: pairs, profile: .experimental)
        // Only the exact pair scores past every threshold; alias pairs score ~0.32.
        for threshold in Holdout.thresholds {
            let r = try row(report, String(format: "score>=%.2f", threshold))
            #expect(r.truePositives == 1 && r.falsePositives == 0, "score>=\(threshold)")
        }
        let known = try row(report, "knownEntity")
        #expect(known.truePositives == 1 && known.falsePositives == 0)
    }

    /// `exactOrAliasOrKnown` is the union of the two rules; `knownOnly` counts the pairs the hint
    /// reaches that the name rules miss — the marginal recall a third automatic step would add.
    @Test func theUnionAndMarginalRulesMeasureWhatTheHintAdds() throws {
        // A true pair the name rules cannot see: a misspelled name, hinted at, plus a look-alike.
        let a = observed("m1", .project, "Project Kestrel Lagoon", cites: ["s1"])
        let b = observed("m2", .project, "Beacon Zephyr", aliases: ["Beacon"], cites: ["s2"], known: a.id)
        let c = observed("m3", .project, "Beacon Meadow", cites: ["s3"])
        let all = [a, b, c]
        let mapping = labels([a.id: "e1", b.id: "e1", c.id: "e2"])
        let pairs = Holdout.pairs(all, labels: mapping)
        let report = try Holdout.score(pairs: pairs, profile: .experimental)
        // The hinted pair is the only positive; the name rules reach none of it.
        #expect(try row(report, "exactOrAlias").truePositives == 0)
        #expect(try row(report, "knownOnly").truePositives == 1)
        #expect(try row(report, "knownOnly").falsePositives == 0)
        let union = try row(report, "exactOrAliasOrKnown")
        #expect(union.truePositives == 1 && union.recall == 1.0)
        #expect(union.recall > (try row(report, "exactOrAlias")).recall)

        // When the hint only restates what the name rules see, the marginal rule finds nothing.
        let report2 = try Holdout.score(pairs: scenario().pairs, profile: .experimental)
        #expect(try row(report2, "knownOnly").truePositives == 0)
        #expect(try row(report2, "knownOnly").falsePositives == 0)
        #expect(try row(report2, "exactOrAliasOrKnown").truePositives == 3)
    }

    @Test func precisionIsNilWhenNothingIsPredicted() {
        // A rule that predicts no positives has no precision to claim — nil, not 1.
        let empty = Holdout.Row(rule: "r", kind: nil, positives: 2, negatives: 3,
                                truePositives: 0, falsePositives: 0)
        #expect(empty.precision == nil)
        #expect(empty.recall == 0)
    }

    @Test func thresholdAtPrecisionPicksTheLowestQualifyingLevel() throws {
        let pairs = scenario().pairs
        let report = try Holdout.score(pairs: pairs, profile: .experimental)
        let picked = try #require(report.threshold(atPrecision: 0.98))
        #expect(picked.threshold == 0.50)
        #expect(picked.recall == 1.0 / 3.0)
        #expect(report.threshold(atPrecision: 1.01) == nil)
    }

    @Test func rowsAreSplitPerKindAsWellAsOverall() throws {
        let pairs = scenario().pairs
        let report = try Holdout.score(pairs: pairs, profile: .experimental)
        #expect(try row(report, "exactName", kind: .project).truePositives == 1)
        #expect(report.rows.filter { $0.rule == "exactName" }.count == 2)
    }

    @Test func linesAreDeterministicAndCarryTheCoverageCounts() throws {
        let built = scenario()
        let (all, mapping, pairs) = (built.observed, built.labels, built.pairs)
        let report = try Holdout.report(observed: all, labels: mapping, pairs: pairs, profile: .experimental)
        let first = report.lines()
        let second = try Holdout.report(observed: all, labels: mapping, pairs: pairs,
                                        profile: .experimental).lines()
        #expect(first == second)
        #expect(first.first == "[identity-eval] observed=4 labelled=4 ambiguous=0 unknown=0 pairs=6")
        #expect(first.contains { $0.contains("rule=exactName") && $0.contains("precision=1.000") })
        #expect(first.contains { $0.contains("rule=exactOrAlias") && $0.contains("recall=1.000") })
    }
}
