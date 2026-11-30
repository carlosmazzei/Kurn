import AgentHarness
import Foundation
import KurnCore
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
                                         value: KnowledgeTypedValue? = nil, from: KnowledgeTemporalValue? = nil)
        -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: subject, predicate: predicate, objectID: object, value: value,
              qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted, validFrom: from, validTo: nil),
              source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1_790_000_000), evidence: [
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
        ]
        return try KnowledgeBrowserRead(meetingIDs: [meeting], wiki: .init(revision: 4, entities: entities, facts: facts),
                                        meetingTitles: [meeting: "Planning"])
    }

    private func run(_ arguments: [String: JSONValue]) async throws -> AgentToolOutput {
        let source = ChatKnowledgeSource(
            read: { _, _ in try Self.read() },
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
        #expect(all[0].contains("entity \(Self.action.uuidString) | Migrate billing") && all[0].contains("context pack as known and holding now"))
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
        #expect(lines(before)[0].contains("holding the end of 2026-10-10"))
        let after = try await run(["entityID": .string(Self.action.uuidString), "at": .string("2026-10-25")])
        #expect(lines(after).contains { $0.hasPrefix("- state |") && $0.contains("hasStatus committed") })
    }

    @Test func anEntityWithoutClaimsStillAnswersWithNoSections() async throws {
        let output = try await run(["entityID": .string(Self.lonely.uuidString)])
        #expect(!output.isError)
        let all = lines(output)
        #expect(!all.contains { $0.hasPrefix("- state") || $0.hasPrefix("- edge") || $0.hasPrefix("- change") || $0.hasPrefix("- cite") })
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
