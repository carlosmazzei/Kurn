import AgentHarness
import Foundation
import KurnCore
import Testing
@testable import Kurn

/// K8.2: the tools that read one entity's page (`get_entity`, `compare_state`, `trace_influence`)
/// answer from the entity-narrowed read. For every entity of
/// the golden fixtures their output must be what the full read answered, or the narrowing is wrong.
/// The one permitted difference is the footer's `with knowledge` count, which an entity read does
/// not carry (`onlyEntity` reads skip counting the meetings that hold knowledge).
@MainActor
struct ChatKnowledgeEntityReadTests {
    private nonisolated static let fixtures = ["en-moved-deadline", "en-ownership-handover", "pt-provisioning-timeline"]

    /// The narrowed tools and the arguments each takes for `id`.
    private static func calls(_ id: UUID) -> [(name: String, arguments: [String: JSONValue])] {
        let entity = JSONValue.string(id.uuidString)
        return [
            ("get_entity", ["entityID": entity]),
            ("compare_state", ["entityID": entity, "from": .string("2020-01-01"), "to": .string("2030-01-01")]),
            ("trace_influence", ["entityID": entity])
        ]
    }

    private static func source(fixture: KnowledgeAskEvalFixture, narrows: Bool) throws -> ChatKnowledgeSource {
        let base = KnowledgeAskEvalRunner.knowledgeSource(fixture: fixture)
        guard narrows else { return base }
        let snapshot = try fixture.snapshot()
        let full = try fixture.read(selection: nil)
        return ChatKnowledgeSource(
            read: base.read,
            authorization: base.authorization,
            remoteConsent: base.remoteConsent,
            readEntity: { _, id in
                // The same narrowing `KnowledgeStore.browserRead(entityID:)` performs: one page,
                // no narratives, no meetings-with-knowledge count.
                try KnowledgeBrowserRead(meetingIDs: full.meetingIDs, wiki: snapshot,
                                         meetingTitles: full.meetingTitles,
                                         policyRevisionKey: full.policyRevisionKey,
                                         allowsEmbedding: full.allowsEmbedding,
                                         meetingContexts: full.meetingContexts, onlyEntity: id)
            })
    }

    private static func run(_ tool: AgentTool?, _ arguments: [String: JSONValue]) async throws -> AgentToolOutput {
        try await #require(tool).execute(.object(arguments))
    }

    /// The entity read's footer is the same except for the meeting count it does not compute.
    private static func normalized(_ content: String) -> String {
        content.replacing(/; with knowledge: \d+/, with: "")
    }

    @Test(arguments: fixtures)
    func narrowedToolsAnswerLikeTheFullRead(fixtureName: String) async throws {
        let fixture = try KnowledgeAskEvalFiles.fixture(fixtureName)
        let meetings = fixture.meetingIDs
        let narrow = ChatKnowledgeTools.make(source: try Self.source(fixture: fixture, narrows: true),
                                             meetings: meetings, provider: .openAI, now: { fixture.today })
        let full = ChatKnowledgeTools.make(source: try Self.source(fixture: fixture, narrows: false),
                                           meetings: meetings, provider: .openAI, now: { fixture.today })
        let entities = try fixture.read(selection: nil).pages.map(\.entity.id)
        for id in entities {
            for call in Self.calls(id) {
                let narrowed = try await Self.run(narrow.first { $0.spec.name == call.name }, call.arguments)
                let entire = try await Self.run(full.first { $0.spec.name == call.name }, call.arguments)
                #expect(narrowed.isError == entire.isError,
                        "\(fixtureName) \(call.name) \(id): error differs\n\(narrowed.content)\n---\n\(entire.content)")
                #expect(Self.normalized(narrowed.content) == Self.normalized(entire.content),
                        "\(fixtureName) \(call.name) \(id):\n\(narrowed.content)\n---\n\(entire.content)")
            }
        }
    }
}
