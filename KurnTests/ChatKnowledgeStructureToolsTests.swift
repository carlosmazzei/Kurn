import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K5.1: the knowledge tools that read structure — name resolution, the graph, state between two
/// days, open actions and contexts — over the same authorized read as the other knowledge tools.
@MainActor
struct ChatKnowledgeStructureToolsTests {
    private nonisolated static let review = UUID(), planning = UUID(), sync = UUID(), recording = UUID()
    private nonisolated static let project = UUID(), team = UUID(), person = UUID(), migrate = UUID(), runbook = UUID()
    private nonisolated static let proposedOwner = UUID(), formerOwner = UUID()
    private nonisolated static let now = Date(timeIntervalSince1970: 1_795_600_000)

    private nonisolated static func day(_ text: String) -> KnowledgeTemporalValue? {
        KnowledgeTemporalValue(text: text, precision: .day)
    }

    private nonisolated static func fact(_ subject: UUID, _ predicate: KnowledgePredicate, object: UUID? = nil,
                                         value: KnowledgeTypedValue? = nil, modality: KnowledgeModality = .reported,
                                         from: KnowledgeTemporalValue? = nil, to: KnowledgeTemporalValue? = nil,
                                         meeting: UUID = review,
                                         recordedAt: Date = Date(timeIntervalSince1970: 1_790_000_000)) -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: subject, predicate: predicate, objectID: object, value: value,
              qualifiers: .init(modality: modality, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted, validFrom: from, validTo: to),
              source: .init(meetingID: meeting, recordedAt: recordedAt, evidence: [
                  .init(id: UUID(), recordingID: recording, segmentIDs: ["s1"], quote: "Quoted.", startMs: 0, endMs: 1_000,
                        attributedSpeaker: "Speaker 1"),
              ]))
    }

    private nonisolated static func read() throws -> KnowledgeBrowserRead {
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: project, kind: .project, name: "Example portal", aliases: ["Portal"]),
            .init(id: team, kind: .team, name: "Platform team"),
            .init(id: person, kind: .person, name: "Avery Example"),
            .init(id: migrate, kind: .actionItem, name: "Migrate billing"),
            .init(id: runbook, kind: .actionItem, name: "Write runbook"),
            .init(id: proposedOwner, kind: .person, name: "Riley Example"),
            .init(id: formerOwner, kind: .person, name: "Former owner"),
        ]
        let facts = [
            fact(team, .blocks, object: project, from: KnowledgeTemporalValue(text: "2026-09", precision: .month),
                 to: KnowledgeTemporalValue(text: "2026-11", precision: .month)),
            fact(project, .hasStatus, value: .enumeration("open"), from: day("2026-10-05")),
            fact(project, .hasStatus, value: .enumeration("blocked"), from: day("2026-11-10"), meeting: planning),
            fact(migrate, .assignedTo, object: person, meeting: planning),
            fact(migrate, .assignedTo, object: proposedOwner, modality: .proposed, meeting: planning),
            fact(migrate, .assignedTo, object: formerOwner, to: day("2026-10-01"), meeting: planning),
            fact(migrate, .partOf, object: project, meeting: planning),
            fact(migrate, .hasStatus, value: .enumeration("committed"), from: day("2026-10-20"), meeting: planning),
            fact(migrate, .dueOn, value: day("2026-12-01").map { .date($0) }, meeting: planning),
            fact(runbook, .hasStatus, value: .enumeration("completed"), from: day("2026-10-15")),
            fact(team, .relatesTo, object: person, modality: .inferred),
        ]
        return try KnowledgeBrowserRead(meetingIDs: [review, planning], wiki: .init(revision: 4, entities: entities, facts: facts),
                                        meetingTitles: [review: "Weekly review", planning: "Planning"],
                                        meetingContexts: [review: .init(id: sync, kind: .vendorDiscussion, name: "Sync")])
    }

    private static func source(read makeRead: @escaping @Sendable () throws -> KnowledgeBrowserRead = { try read() }) -> ChatKnowledgeSource {
        ChatKnowledgeSource(
            read: { _, _ in try makeRead() },
            authorization: { ids in
                KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: ids, policies: [
                    KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [AIProvider.openAI.id], maxRemoteClassification: .internal),
                ], sourceClassifications: [.internal])
            },
            remoteConsent: { _ in true })
    }

    private func run(_ name: String, _ arguments: [String: JSONValue]) async throws -> AgentToolOutput {
        try await run(name, arguments, source: Self.source())
    }

    private func run(_ name: String, _ arguments: [String: JSONValue], source: ChatKnowledgeSource) async throws -> AgentToolOutput {
        let tools = ChatKnowledgeTools.make(source: source, meetings: [Self.review, Self.planning], provider: .openAI,
                                            now: { Self.now })
        return try await #require(tools.first { $0.spec.name == name }).execute(.object(arguments))
    }

    /// A chain `Alpha blocks Beta blocks Gamma` and two people one of whom is the other's alias.
    private nonisolated static func derivedRead(alpha: UUID, sam: UUID) throws -> KnowledgeBrowserRead {
        let beta = UUID(), gamma = UUID(), samAlias = UUID()
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: alpha, kind: .project, name: "Alpha"), .init(id: beta, kind: .project, name: "Beta"),
            .init(id: gamma, kind: .project, name: "Gamma"),
            .init(id: sam, kind: .person, name: "Sam Rivera", aliases: ["Sam R"]),
            .init(id: samAlias, kind: .person, name: "Sam R"),
        ]
        let facts = [
            fact(alpha, .blocks, object: beta), fact(beta, .blocks, object: gamma),
            fact(sam, .relatesTo, object: alpha), fact(samAlias, .relatesTo, object: alpha),
        ]
        return try KnowledgeBrowserRead(meetingIDs: [review, planning], wiki: .init(revision: 5, entities: entities, facts: facts),
                                        meetingTitles: [review: "Weekly review", planning: "Planning"])
    }

    private static func derivedSource(alpha: UUID, sam: UUID) -> ChatKnowledgeSource {
        ChatKnowledgeSource(
            read: { _, _ in try derivedRead(alpha: alpha, sam: sam) },
            authorization: { ids in
                KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: ids, policies: [
                    KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [AIProvider.openAI.id], maxRemoteClassification: .internal),
                ], sourceClassifications: [.internal])
            },
            remoteConsent: { _ in true })
    }

    @Test func includeInferredListsAChainedEdgeAndAnAliasOnlyIdentityForReview() async throws {
        let alpha = UUID(), sam = UUID()
        let source = Self.derivedSource(alpha: alpha, sam: sam)
        let chain = try await run("get_graph", ["entityID": .string(alpha.uuidString), "includeInferred": .bool(true)], source: source)
        #expect(chain.content.contains("- derived transitive_blocks | Alpha blocks Gamma | modality: inferred"))
        #expect(chain.content.contains("| premises "))
        let people = try await run("get_graph", ["entityID": .string(sam.uuidString), "includeInferred": .bool(true)], source: source)
        // The pair is ordered by ID, which is random here, so either order names it.
        let pair = ["Sam Rivera / Sam R", "Sam R / Sam Rivera"]
        #expect(pair.contains { people.content.contains("- possible same_as | \($0) | modality: inferred | needs human review") })
        #expect(people.content.contains("because: alias match"))
        #expect(!people.content.contains("because: same name"))
        let plain = try await run("get_graph", ["entityID": .string(alpha.uuidString)], source: source)
        #expect(!plain.content.contains("- derived ") && !plain.content.contains("possible same_as"))
    }

    @Test func theSameStatementFromTwoMeetingsIsOneGraphLineNamingBothClaims() async throws {
        let first = Self.fact(Self.team, .blocks, object: Self.project)
        let second = Self.fact(Self.team, .blocks, object: Self.project, meeting: Self.planning)
        let source = Self.source(read: {
            try KnowledgeBrowserRead(meetingIDs: [Self.review, Self.planning],
                                     wiki: .init(revision: 6, entities: [.init(id: Self.project, kind: .project, name: "Example portal"),
                                                                         .init(id: Self.team, kind: .team, name: "Platform team")],
                                                 facts: [first, second]),
                                     meetingTitles: [Self.review: "Weekly review", Self.planning: "Planning"])
        })
        let graph = try await run("get_graph", ["entityID": .string(Self.team.uuidString)], source: source)
        #expect(graph.content.contains("| nodes: 2 | edges: 1 (claims: 2)"))
        let lines = graph.content.split(separator: "\n").filter { $0.hasPrefix("- edge ") }
        let line = try #require(lines.first.map(String.init))
        #expect(lines.count == 1 && line.contains("| stated in 2 meetings, also "))
        // Both claims and both passages stay reachable from the one line.
        for fact in [first, second] {
            let evidence = try #require(fact.source.evidence.first)
            #expect(line.contains(fact.id.uuidString) && line.contains(evidence.id.uuidString))
        }
        // Search folds the statement the same way: one claim line naming the other claim.
        let search = try await run("search_knowledge", ["query": .string("platform")], source: source)
        let claims = search.content.split(separator: "\n").filter { $0.hasPrefix("- assertion") }.map(String.init)
        let folded = try #require(claims.first { $0.contains("| stated in 2 meetings, also assertion ") })
        #expect([first, second].allSatisfy { folded.contains($0.id.uuidString) })
        #expect(claims.count == 1)
    }

    @Test func searchTakesAFocusEntityAndRefusesAnUnknownOne() async throws {
        let focused = try await run("search_knowledge", ["query": .string("portal"), "focusEntityID": .string(Self.team.uuidString)])
        #expect(!focused.isError && focused.content.contains("entity \(Self.project.uuidString)"))
        // The team is the focus: its claim about the portal comes before the portal's own status claims.
        let lines = focused.content.split(separator: "\n").filter { $0.hasPrefix("- assertion") }
        #expect(lines.first?.contains("entity \(Self.team.uuidString)") == true)
        #expect(try await run("search_knowledge", ["query": .string("portal"), "focusEntityID": .string(UUID().uuidString)]).isError)
    }

    @Test func resolveEntityRanksExactNamesThenAliasesPrefixesAndWords() async throws {
        let exact = try await run("resolve_entity", ["name": .string("example PORTAL")])
        #expect(exact.content.contains("- entity \(Self.project.uuidString) | Example portal | kind: project | match: exactName"))
        let alias = try await run("resolve_entity", ["name": .string("Portal")])
        #expect(alias.content.contains("match: alias"))
        let prefix = try await run("resolve_entity", ["name": .string("exam")])
        #expect(prefix.content.contains("Example portal | kind: project | match: prefix") && !prefix.content.contains("Avery"))
        #expect(try await run("resolve_entity", ["name": .string("billing")]).content.contains("Migrate billing | kind: actionItem | match: partial"))
        // A whole word anywhere in the name, here narrowed to one kind.
        let typed = try await run("resolve_entity", ["name": .string("example"), "kind": .string("person")])
        #expect(typed.content.contains("Avery Example | kind: person | match: partial") && !typed.content.contains("Example portal"))
        #expect(try await run("resolve_entity", ["name": .string("portal"), "kind": .string("planet")]).isError)
        #expect(try await run("resolve_entity", ["name": .string(" ")]).isError)
    }

    @Test func theGraphHidesInferredRelationsUnlessAsked() async throws {
        let graph = try await run("get_graph", ["entityID": .string(Self.team.uuidString)])
        #expect(graph.content.hasPrefix("graph around entity \(Self.team.uuidString) | Platform team | depth: 1 | nodes: 2 | edges: 1"))
        #expect(graph.content.contains("- edge ") && graph.content.contains("| Platform team blocks Example portal | modality: reported"))
        // Endpoint node IDs tell same-named entities apart.
        #expect(graph.content.contains("| from \(Self.team.uuidString) to \(Self.project.uuidString)"))
        #expect(!graph.content.contains("Avery Example"))
        let inferred = try await run("get_graph", ["entityID": .string(Self.team.uuidString), "includeInferred": .bool(true)])
        #expect(inferred.content.contains("Platform team relatesTo Avery Example | modality: inferred"))
        // Derived suggestions are computed only when inferred relations are asked for.
        #expect(inferred.content.contains("then derived lines (inferred suggestions for review, never evidence"))
        #expect(!graph.content.contains("derived lines") && !graph.content.contains("- derived "))
        // A current owner and due date become one derived commitment with its two premises; the owner whose
        // assignment ended on 2026-10-01 and the tentative proposal are not offered.
        let commitment = try await run("get_graph", ["entityID": .string(Self.migrate.uuidString), "includeInferred": .bool(true)])
        #expect(commitment.content.contains("- derived commitment | Avery Example owns Migrate billing | due: 2026-12-01 | modality: inferred"))
        #expect(commitment.content.contains("| premises "))
        #expect(!commitment.content.contains("Former owner owns") && !commitment.content.contains("Riley Example owns"))
        #expect(try await run("get_graph", ["entityID": .string(UUID().uuidString)]).isError)
        #expect(try await run("get_graph", ["entityID": .string(Self.team.uuidString), "depth": .number(3)]).isError)
        #expect(try await run("get_graph", ["entityID": .string(Self.team.uuidString), "includeNegated": .string("yes")]).isError)
    }

    @Test func compareStateReportsChangesAndCertaintyShifts() async throws {
        // Days are taken in either order.
        let output = try await run("compare_state", ["entityID": .string(Self.project.uuidString),
                                                     "from": .string("2026-11-15"), "to": .string("2026-10-10")])
        #expect(output.content.contains("from 2026-10-10 to 2026-11-15 (end of each day, as known now)"))
        #expect(output.content.contains("- changed | Example portal hasStatus blocked | before: Example portal hasStatus open"))
        #expect(output.content.contains("- unchanged | Platform team blocks Example portal | certainty: definite → possible"))
        #expect(try await run("compare_state", ["entityID": .string(Self.project.uuidString),
                                                "from": .string("2026-10"), "to": .string("2026-11-15")]).isError)
        #expect(try await run("compare_state", ["entityID": .string(Self.project.uuidString), "from": .string("2026-10-10")]).isError)
    }

    @Test func compareStateListsTheDatedChangesStatedBetweenTheTwoDays() async throws {
        // Only an action has a lifecycle: its commitment was stated for 2026-10-20.
        let between = try await run("compare_state", ["entityID": .string(Self.migrate.uuidString),
                                                      "from": .string("2026-10-10"), "to": .string("2026-11-15")])
        #expect(between.content.contains("- change statusChanged | committed") && between.content.contains("stated 2026-10-20"))
        // A window that ends before it, or starts after it, lists no such change.
        for (from, to) in [("2026-10-10", "2026-10-19"), ("2026-10-20", "2026-11-15")] {
            let outside = try await run("compare_state", ["entityID": .string(Self.migrate.uuidString),
                                                          "from": .string(from), "to": .string(to)])
            #expect(!outside.content.contains("- change "))
        }
    }

    @Test func aLaterConfirmationStartingEarlierDoesNotMoveAChangeKnownBeforeIt() async throws {
        let action = UUID()
        let entities: [KnowledgeWikiSnapshot.Entity] = [.init(id: action, kind: .actionItem, name: "Ship it")]
        let due = Self.day("2026-12-01").map { KnowledgeTypedValue.date($0) }
        // Recorded on 2026-10-05 for that day; confirmed on 2026-11-20 as valid since 2026-10-01.
        let facts = [
            Self.fact(action, .dueOn, value: due, from: Self.day("2026-10-05"),
                      recordedAt: Date(timeIntervalSince1970: 1_791_201_600)),
            Self.fact(action, .dueOn, value: due, from: Self.day("2026-10-01"),
                      recordedAt: Date(timeIntervalSince1970: 1_795_176_000)),
        ]
        let source = Self.source {
            try KnowledgeBrowserRead(meetingIDs: [Self.review, Self.planning], wiki: .init(revision: 5, entities: entities, facts: facts),
                                     meetingTitles: [Self.review: "Weekly review", Self.planning: "Planning"])
        }
        let then = try await run("compare_state", ["entityID": .string(action.uuidString), "from": .string("2026-10-03"),
                                                   "to": .string("2026-10-10"), "asKnownThen": .bool(true)], source: source)
        #expect(then.content.contains("- change dueDateChanged") && then.content.contains("stated 2026-10-05"))
        // As known now the confirmation's earlier start wins, so the change moves out of this window.
        let now = try await run("compare_state", ["entityID": .string(action.uuidString), "from": .string("2026-10-03"),
                                                  "to": .string("2026-10-10")], source: source)
        #expect(!now.content.contains("stated 2026-10-05"))
    }

    @Test func traceInfluenceOrdersClaimsAndNamesWhatTheyReplace() async throws {
        let output = try await run("trace_influence", ["entityID": .string(Self.project.uuidString)])
        #expect(output.content.contains("influence on entity \(Self.project.uuidString)"))
        let lines = output.content.split(separator: "\n").map(String.init)
        let open = try #require(lines.firstIndex { $0.contains("Example portal hasStatus open") })
        let blocked = try #require(lines.firstIndex { $0.contains("Example portal hasStatus blocked") })
        #expect(open < blocked)
        #expect(lines[open].contains("replaces none"))
        #expect(!lines[blocked].contains("replaces none") && lines[blocked].contains("| speakers "))
        #expect(try await run("trace_influence", ["entityID": .string(UUID().uuidString)]).isError)
        #expect(try await run("trace_influence", [:]).isError)
    }

    @Test func traceInfluenceEndsWithTheDatedChangesTheClaimsState() async throws {
        let output = try await run("trace_influence", ["entityID": .string(Self.migrate.uuidString)])
        let lines = output.content.split(separator: "\n").map(String.init)
        let change = try #require(lines.first { $0.hasPrefix("- change statusChanged | committed") })
        #expect(change.contains("stated 2026-10-20") && change.contains("| claims "))
        // Changes follow the steps they come from, and a plain entity with no dated claim lists none.
        let step = try #require(lines.firstIndex { $0.contains("committed") && $0.hasPrefix("- ") && !$0.hasPrefix("- change") })
        #expect(step < (try #require(lines.firstIndex(of: change))))
    }

    @Test func anOwnerSwapBetweenPeopleWithOneNameKeepsBothIDsAndMarksLateChanges() async throws {
        let action = UUID(), first = UUID(), second = UUID(), undated = UUID()
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: action, kind: .actionItem, name: "Hand over"),
            .init(id: first, kind: .person, name: String(repeating: "A", count: 400)),
            .init(id: second, kind: .person, name: String(repeating: "A", count: 400)),
            .init(id: undated, kind: .actionItem, name: "Someday"),
        ]
        // Both are stated for days before the claims were recorded, so the changes were learned late.
        let facts = [
            Self.fact(action, .assignedTo, object: first, from: Self.day("2026-08-01")),
            Self.fact(action, .assignedTo, object: second, from: Self.day("2026-09-01")),
            Self.fact(undated, .assignedTo, object: first),
        ]
        let source = Self.source {
            try KnowledgeBrowserRead(meetingIDs: [Self.review, Self.planning], wiki: .init(revision: 4, entities: entities, facts: facts),
                                     meetingTitles: [Self.review: "Weekly review", Self.planning: "Planning"])
        }
        let swap = try await run("trace_influence", ["entityID": .string(action.uuidString)], source: source)
        let change = try #require(swap.content.split(separator: "\n").map(String.init)
            .first { $0.hasPrefix("- change assigned | ") && $0.contains("(\(second.uuidString))") })
        // Even a very long name keeps the ID that tells the two people apart.
        #expect(change.contains("(\(first.uuidString))") && change.contains("(late)"))
        // An entity whose claims state no date has no dated change to list.
        let plain = try await run("trace_influence", ["entityID": .string(undated.uuidString)], source: source)
        #expect(!plain.content.contains("- change "))
    }

    @Test func openActionsLeaveOutDefinitelyCompletedOnes() async throws {
        let output = try await run("list_open_actions", [:])
        #expect(output.content.contains("- action \(Self.migrate.uuidString) | Migrate billing | status: committed (definite, since 2026-10-20)"
            + " | assigned: Avery Example, Riley Example (tentative) | due: 2026-12-01"))
        // The claims behind the assignees and due date are listed, so they can be cited.
        let line = try #require(output.content.split(separator: "\n").first { $0.contains("Migrate billing") })
        let claims = try #require(line.components(separatedBy: " | claims: ").dropFirst().first)
        #expect(claims.split(separator: ",").allSatisfy { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) != nil })
        // An assignment that ended is not a current detail.
        #expect(!output.content.contains("Former owner"))
        #expect(!output.content.contains("Write runbook"))
        // Linked through its assignee or the project it is part of; not through an unrelated team.
        #expect(try await run("list_open_actions", ["entityID": .string(Self.person.uuidString)]).content.contains("Migrate billing"))
        #expect(try await run("list_open_actions", ["entityID": .string(Self.project.uuidString)]).content.contains("Migrate billing"))
        #expect(try await run("list_open_actions", ["entityID": .string(Self.team.uuidString)]).content.contains("page: no items of 0; end"))
        #expect(try await run("list_open_actions", ["entityID": .string(UUID().uuidString)]).isError)
    }

    @Test func contextsGroupTheMeetingsUnknownLast() async throws {
        let list = try await run("list_contexts", [:])
        let known = "- context \(Self.sync.uuidString) | kind: vendorDiscussion | Sync | meetings: 1"
        let unknown = "- context unknown | kind: unknown | (no name) | meetings: 1"
        let lines = list.content.split(separator: "\n").map(String.init)
        let first = try #require(lines.firstIndex(of: known)), last = try #require(lines.firstIndex(of: unknown))
        #expect(first < last)
        let context = try await run("get_context", ["contextID": .string(Self.sync.uuidString)])
        #expect(context.content.hasPrefix("context \(Self.sync.uuidString) | kind: vendorDiscussion | Sync | meetings: 1"))
        #expect(context.content.contains("- meeting \(Self.review.uuidString) | Weekly review | claims: 4"))
        let none = try await run("get_context", ["contextID": .string("unknown")])
        #expect(none.content.contains("- meeting \(Self.planning.uuidString) | Planning | claims: 7"))
        #expect(try await run("get_context", ["contextID": .string(UUID().uuidString)]).isError)
        #expect(try await run("get_context", ["contextID": .string("nope")]).isError)
        #expect(try await run("list_contexts", ["extra": .number(1)]).isError)
    }

    @Test func everyToolHasAClosedValidSchemaAcceptedByAgentToolRegistry() throws {
        let tools = ChatKnowledgeTools.make(source: Self.source(), meetings: [Self.review], provider: .openAI)
        #expect(tools.map(\.spec.name) == ChatKnowledgeTools.names)
        let registry = try AgentToolRegistry(tools)
        for tool in tools {
            guard case .object(let schema) = tool.spec.inputSchema else { Issue.record("schema"); continue }
            #expect(schema["additionalProperties"] == .bool(false))
        }
        try registry.validate(
            .object([
                "entityID": .string(Self.project.uuidString),
                "from": .string("2026-10-10"),
                "to": .string("2026-11-15")
            ]),
            for: "compare_state"
        )
    }
}
