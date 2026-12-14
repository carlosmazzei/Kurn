import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K7.3: `get_context_pack` answers one entity's state on a day, its neighbourhood, its latest
/// stated changes and the evidence to cite in a single call, from the same authorized read as
/// the single-purpose knowledge tools.
@MainActor
struct ChatKnowledgeContextPackTests {
    private nonisolated static let meeting = UUID(), recording = UUID()
    private nonisolated static let project = UUID(), person = UUID(), action = UUID(), lonely = UUID()
    private nonisolated static let now = Date(timeIntervalSince1970: 1_795_600_000)

    private nonisolated static func day(_ text: String) -> KnowledgeTemporalValue? {
        KnowledgeTemporalValue(text: text, precision: .day)
    }

    private nonisolated static func fact(_ subject: UUID, _ predicate: KnowledgePredicate, object: UUID? = nil,
                                         value: KnowledgeTypedValue? = nil, from: KnowledgeTemporalValue? = nil,
                                         modality: KnowledgeModality = .reported,
                                         recordedAt: Date = Date(timeIntervalSince1970: 1_790_000_000))
        -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: subject, predicate: predicate, objectID: object, value: value,
              qualifiers: .init(modality: modality, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted, validFrom: from, validTo: nil),
              source: .init(meetingID: meeting, recordedAt: recordedAt, evidence: [
                  .init(id: UUID(), recordingID: recording, segmentIDs: ["s1"], quote: "Quoted.", startMs: 0, endMs: 1_000,
                        attributedSpeaker: "Speaker 1"),
              ]))
    }

    private nonisolated static func read() throws -> KnowledgeBrowserRead {
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: project, kind: .project, name: "Example portal"),
            .init(id: person, kind: .person, name: "Avery Example"),
            .init(id: action, kind: .actionItem, name: "Migrate billing"),
            .init(id: lonely, kind: .actionItem, name: "Someday"),
        ]
        let facts = [
            fact(action, .assignedTo, object: person),
            fact(action, .partOf, object: project),
            fact(action, .hasStatus, value: .enumeration("committed"), from: day("2026-10-20")),
            fact(action, .dueOn, value: day("2026-12-01").map { .date($0) }),
            // A proposed date for the same slot: shown with its modality, never as the settled due date.
            fact(action, .dueOn, value: day("2026-12-15").map { .date($0) }, modality: .proposed),
        ]
        return try KnowledgeBrowserRead(meetingIDs: [meeting], wiki: .init(revision: 4, entities: entities, facts: facts),
                                        meetingTitles: [meeting: "Planning"])
    }

    private func run(_ arguments: [String: JSONValue],
                     read: @escaping @Sendable () throws -> KnowledgeBrowserRead = { try Self.read() }) async throws -> AgentToolOutput {
        let source = ChatKnowledgeSource(
            read: { _, _ in try read() },
            authorization: { ids in
                KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: ids, policies: [
                    KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [AIProvider.openAI.id], maxRemoteClassification: .internal),
                ], sourceClassifications: [.internal])
            },
            remoteConsent: { _ in true })
        let tools = ChatKnowledgeTools.make(source: source, meetings: [Self.meeting], provider: .openAI, now: { Self.now })
        return try await #require(tools.first { $0.spec.name == "get_context_pack" }).execute(.object(arguments))
    }

    private func lines(_ output: AgentToolOutput) -> [String] { output.content.split(separator: "\n").map(String.init) }

    @Test func onePackHoldsTheStateTheNeighboursTheChangesAndTheEvidenceToCite() async throws {
        let output = try await run(["entityID": .string(Self.action.uuidString)])
        #expect(!output.isError)
        let all = lines(output)
        #expect(all[0].contains("entity \(Self.action.uuidString) | Migrate billing") && all[0].contains("context pack: state holding at now"))
        // State first, then the neighbourhood, the changes and the evidence, each in its own kind of line.
        let state = try #require(all.firstIndex { $0.hasPrefix("- state |") && $0.contains("hasStatus committed") })
        #expect(all[state].contains("certainty: definite") && all[state].contains("| claims "))
        let due = all.first { $0.hasPrefix("- state |") && $0.contains("dueOn") }
        #expect(due != nil)
        let node = try #require(all.firstIndex { $0.hasPrefix("- node \(Self.person.uuidString) | Avery Example") })
        let edge = try #require(all.firstIndex { $0.hasPrefix("- edge ") && $0.contains("Migrate billing assignedTo Avery Example") })
        let change = try #require(all.firstIndex { $0.hasPrefix("- change statusChanged | committed") })
        let cite = try #require(all.firstIndex { $0.hasPrefix("- cite assertion ") })
        #expect(state < node && node < edge && edge < change && change < cite)
        #expect(all[cite].contains("| evidence ") && all[cite].contains("| meeting \(Self.meeting.uuidString)"))
        // The pack's root is not listed as its own neighbour.
        #expect(!all.contains { $0.hasPrefix("- node \(Self.action.uuidString)") })
        #expect(all.last?.hasPrefix("revision: 4") == true)
    }

    @Test func aDayReadsTheStateAtTheEndOfThatDay() async throws {
        let before = try await run(["entityID": .string(Self.action.uuidString), "at": .string("2026-10-10")])
        let stateBefore = lines(before).filter { $0.hasPrefix("- state |") }
        #expect(!stateBefore.contains { $0.contains("hasStatus committed") })
        #expect(lines(before)[0].contains("state holding at the end of 2026-10-10"))
        let after = try await run(["entityID": .string(Self.action.uuidString), "at": .string("2026-10-25")])
        #expect(lines(after).contains { $0.hasPrefix("- state |") && $0.contains("hasStatus committed") })
    }

    @Test func aProposedClaimKeepsItsModalityInTheStateAndAmongTheCitations() async throws {
        let all = lines(try await run(["entityID": .string(Self.action.uuidString)]))
        let state = try #require(all.first { $0.hasPrefix("- state |") && $0.contains("dueOn 2026-12-15") })
        #expect(state.contains("modality: proposed") && state.contains("| tentative"))
        let cite = try #require(all.first { $0.hasPrefix("- cite assertion ") && $0.contains("dueOn 2026-12-15") })
        #expect(cite.contains("modality: proposed"))
        // A claim stated for a later day than the one asked about is still cited, with its modality.
        let early = lines(try await run(["entityID": .string(Self.action.uuidString), "at": .string("2026-10-10")]))
        #expect(early.contains { $0.hasPrefix("- cite assertion ") && $0.contains("modality: proposed") })
    }

    @Test func theHeaderSaysWhatTheDayLimitsAndWhatItDoesNot() async throws {
        let header = try #require(lines(try await run(["entityID": .string(Self.action.uuidString), "at": .string("2026-10-25")])).first)
        #expect(header.contains("state holding at the end of 2026-10-25, from everything recorded so far"))
        #expect(header.contains("neighbours, latest changes and evidence are the current ones"))
    }

    @Test func moreNeighboursThanTheBoundAreCutWithANoticeOnEveryPage() async throws {
        let hub = UUID()
        let others = (0..<14).map { _ in UUID() }
        let entities: [KnowledgeWikiSnapshot.Entity] = [.init(id: hub, kind: .project, name: "Hub")]
            + others.enumerated().map { .init(id: $0.element, kind: .team, name: "Team \($0.offset)") }
        let facts = others.map { Self.fact($0, .blocks, object: hub) }
        let wide: @Sendable () throws -> KnowledgeBrowserRead = {
            try KnowledgeBrowserRead(meetingIDs: [Self.meeting], wiki: .init(revision: 6, entities: entities, facts: facts),
                                     meetingTitles: [Self.meeting: "Planning"])
        }
        let first = try await run(["entityID": .string(hub.uuidString)], read: wide)
        #expect(first.content.contains("neighbours or relationships cut: up to 10 neighbours and 16 relationships"))
        #expect(lines(first).filter { $0.hasPrefix("- node ") }.count == ChatKnowledgeTools.contextPackNeighbours)
        // The notice is in the header, so a later page carries it too.
        let last = try await run(["entityID": .string(hub.uuidString), "offset": .number(20)], read: wide)
        #expect(last.content.contains("neighbours or relationships cut: up to 10 neighbours and 16 relationships"))
        // Within the bound nothing is announced.
        #expect(!(try await run(["entityID": .string(Self.action.uuidString)])).content.contains("relationships cut"))
    }

    @Test func theNewestChangesAreTheLatestStatedNotTheLatestCompiled() async throws {
        let ship = UUID()
        // Ten due dates stated one after the other, compiled in the opposite order: the oldest statements arrive last.
        let facts = (1...10).map { number -> KnowledgeWikiSnapshot.Fact in
            let stated = String(format: "2026-10-%02d", number)
            return Self.fact(ship, .dueOn, value: Self.day(String(format: "2026-12-%02d", number)).map { .date($0) },
                             from: Self.day(stated), recordedAt: Date(timeIntervalSince1970: 1_790_000_000 + Double(10 - number) * 1_000))
        }
        let read: @Sendable () throws -> KnowledgeBrowserRead = {
            try KnowledgeBrowserRead(meetingIDs: [Self.meeting], wiki: .init(
                revision: 7, entities: [.init(id: ship, kind: .actionItem, name: "Ship it")], facts: facts),
                meetingTitles: [Self.meeting: "Planning"])
        }
        let output = try await run(["entityID": .string(ship.uuidString), "limit": .number(60)], read: read)
        let changes = lines(output).filter { $0.hasPrefix("- change dueDateChanged") }
        #expect(changes.count == ChatKnowledgeTools.contextPackRecent)
        // The eight latest by stated date, in that order: the third through the tenth.
        let stated = changes.compactMap { $0.components(separatedBy: "| stated ").dropFirst().first?.prefix(10) }.map(String.init)
        #expect(stated == (3...10).map { String(format: "2026-10-%02d", $0) })
    }

    @Test func manyClaimsAboutOneNeighbourDoNotHideAnothersOnlyLink() async throws {
        let hub = UUID(), loud = UUID(), quiet = UUID()
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: hub, kind: .project, name: "Hub"), .init(id: loud, kind: .team, name: "Loud team"),
            .init(id: quiet, kind: .team, name: "Quiet team"),
        ]
        // Twenty claims that one team blocks the project, and a single one that it depends on another.
        let facts = (0..<20).map { _ in Self.fact(loud, .blocks, object: hub) } + [Self.fact(hub, .dependsOn, object: quiet)]
        let crowded: @Sendable () throws -> KnowledgeBrowserRead = {
            try KnowledgeBrowserRead(meetingIDs: [Self.meeting], wiki: .init(revision: 8, entities: entities, facts: facts),
                                     meetingTitles: [Self.meeting: "Planning"])
        }
        let output = try await run(["entityID": .string(hub.uuidString), "limit": .number(60)], read: crowded)
        let edges = lines(output).filter { $0.hasPrefix("- edge ") }
        #expect(edges.count == ChatKnowledgeTools.contextPackEdges)
        // Both neighbours are listed, and the quiet one keeps its link although the loud one has more than the bound.
        #expect(edges.contains { $0.contains("Hub dependsOn Quiet team") })
        #expect(output.content.contains("neighbours or relationships cut"))
    }

    @Test func aLinkBetweenTwoNeighboursDoesNotStandInForEitherNeighboursLinkToTheEntity() async throws {
        let hub = UUID(), loud = UUID(), other = UUID(), quiet = UUID()
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: hub, kind: .project, name: "Hub"), .init(id: loud, kind: .team, name: "Loud team"),
            .init(id: other, kind: .team, name: "Other team"), .init(id: quiet, kind: .team, name: "Quiet team"),
        ]
        // A link between two neighbours, many claims about one neighbour, then the only direct links of the other two.
        let facts = [Self.fact(loud, .blocks, object: other)]
            + (0..<18).map { _ in Self.fact(loud, .blocks, object: hub) }
            + [Self.fact(hub, .dependsOn, object: other), Self.fact(hub, .dependsOn, object: quiet)]
        let crowded: @Sendable () throws -> KnowledgeBrowserRead = {
            try KnowledgeBrowserRead(meetingIDs: [Self.meeting], wiki: .init(revision: 9, entities: entities, facts: facts),
                                     meetingTitles: [Self.meeting: "Planning"])
        }
        let output = try await run(["entityID": .string(hub.uuidString), "limit": .number(60)], read: crowded)
        let edges = lines(output).filter { $0.hasPrefix("- edge ") }
        #expect(edges.contains { $0.contains("Hub dependsOn Other team") } && edges.contains { $0.contains("Hub dependsOn Quiet team") })
        #expect(edges.contains { $0.contains("Loud team blocks Hub") })
    }

    @Test func anEntityNoClaimMentionsHasNoPageAndIsAnUnknownEntityLikeInEveryOtherTool() async throws {
        // Pages come from claims, so an entity nothing was said about is not in the read at all.
        let output = try await run(["entityID": .string(Self.lonely.uuidString)])
        #expect(output.isError && output.content.contains("Unknown entityID"))
    }

    @Test func itsPageIsLargerThanTheOtherToolsAndStillBounded() async throws {
        #expect(try await run(["entityID": .string(Self.action.uuidString), "limit": .number(60)]).isError == false)
        #expect(try await run(["entityID": .string(Self.action.uuidString), "limit": .number(61)]).isError)
        let paged = try await run(["entityID": .string(Self.action.uuidString), "limit": .number(2)])
        #expect(paged.content.contains("page: ") && paged.content.contains("next offset: 2"))
    }

    @Test func badArgumentsAreRecoverableToolErrors() async throws {
        #expect(try await run([:]).isError)
        #expect(try await run(["entityID": .string(UUID().uuidString)]).isError)
        #expect(try await run(["entityID": .string("nope")]).isError)
        #expect(try await run(["entityID": .string(Self.action.uuidString), "at": .string("tomorrow")]).isError)
        #expect(try await run(["entityID": .string(Self.action.uuidString), "extra": .number(1)]).isError)
    }
}
