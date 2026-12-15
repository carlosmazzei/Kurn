import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K8.4: the chat reads a library past the scoped reads' bound through stored entity pages.
@MainActor
struct ChatKnowledgeLibraryToolsTests {
    private nonisolated static let project = UUID(), team = UUID(), meeting = UUID(), evidenceID = UUID()

    private nonisolated static func pages() throws -> [KnowledgeWikiPage] {
        let fact = KnowledgeWikiSnapshot.Fact(
            id: UUID(), subjectID: team, predicate: .blocks, objectID: project,
            qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                              confidence: .medium, review: .machineExtracted),
            source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1_790_000_000), evidence: [
                .init(id: evidenceID, recordingID: UUID(), segmentIDs: ["s1"], quote: "The platform team is blocking the portal.",
                      startMs: 65_000, endMs: 70_000, attributedSpeaker: "Speaker 2"),
            ]))
        let wiki = KnowledgeWikiSnapshot(revision: 3, entities: [
            .init(id: project, kind: .project, name: "Example portal"), .init(id: team, kind: .team, name: "Platform team"),
        ], facts: [fact])
        return try KnowledgeWikiProjector.project(wiki)
    }

    private nonisolated static let permissive = KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [AIProvider.openAI.id],
                                                                          maxRemoteClassification: .internal)

    private static func library(stored: Bool = true) throws -> ChatKnowledgeLibrary {
        let pages = try pages()
        let listed = [KnowledgePageRows.LibraryEntity(id: team, name: "Platform team", kind: .team, claimCount: 5),
                      KnowledgePageRows.LibraryEntity(id: project, name: "Example portal", kind: .project, claimCount: 2)]
        return ChatKnowledgeLibrary(
            entities: { _, offset, limit, query, order in
                let matched = listed.filter { entity in query.map { entity.name.lowercased().contains($0.lowercased()) } ?? true }
                // The busiest first without a query, by name with one, as the stored rows are listed.
                let sorted = order == .claims ? matched.sorted { $0.claimCount > $1.claimCount } : matched.sorted { $0.name < $1.name }
                return (Array(sorted.dropFirst(offset).prefix(limit)), sorted.count)
            },
            page: { _, id in stored ? pages.first { $0.entity.id == id } : nil })
    }

    private static func source(library: ChatKnowledgeLibrary?, consent: Bool = true) -> ChatKnowledgeSource {
        ChatKnowledgeSource(
            read: { _, _ in throw KnowledgeWikiStoreError.scopeDenied },
            authorization: { requested in
                KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: requested, policies: [permissive],
                                             sourceClassifications: [.internal])
            },
            remoteConsent: { _ in consent }, library: library)
    }

    private static func meetings(_ count: Int) -> Set<UUID> { Set((0..<count).map { _ in UUID() }) }

    private func run(_ name: String, _ arguments: [String: JSONValue], source: ChatKnowledgeSource,
                     meetings: Set<UUID>) async throws -> AgentToolOutput {
        let tools = ChatKnowledgeLibraryTools.make(source: source, meetings: meetings, provider: .openAI)
        return try await #require(tools.first { $0.spec.name == name }).execute(.object(arguments))
    }

    @Test func theGateOffersTheLibraryOnlyPastTheScopedBoundAndUpToTheLibraryOne() throws {
        let source = Self.source(library: try Self.library())
        let small = Self.meetings(16), large = Self.meetings(40), huge = Self.meetings(KnowledgeSourceSet.libraryMaximumMeetings + 1)
        #expect(ChatKnowledgeGate.libraryMeetings(small, source: source, provider: .openAI) == nil)
        #expect(ChatKnowledgeGate.libraryMeetings(large, source: source, provider: .openAI) == large)
        #expect(ChatKnowledgeGate.libraryMeetings(huge, source: source, provider: .openAI) == nil)
        #expect(ChatKnowledgeGate.libraryMeetings(large, source: Self.source(library: nil), provider: .openAI) == nil)
        // The scoped gate keeps refusing more than its own bound.
        #expect(ChatKnowledgeGate.meetings(large, source: source, provider: .openAI) == nil)
        // The same decision: no consent, no library.
        #expect(ChatKnowledgeGate.libraryMeetings(large, source: Self.source(library: try Self.library(), consent: false),
                                                  provider: .openAI) == nil)
    }

    @Test func theNewestMeetingsAreKeptByDateThenID() {
        let ids = (0..<5).map { _ in UUID() }
        let sources = ids.enumerated().map { index, id in
            ChatSource(id: id, title: "M\(index)", date: Date(timeIntervalSince1970: Double(index) * 1_000), duration: 60)
        }
        #expect(ChatKnowledgeGate.newest(Set(ids), in: sources, limit: 2) == [ids[4], ids[3]])
        #expect(ChatKnowledgeGate.newest(Set(ids.prefix(2)), in: sources, limit: 10) == Set(ids.prefix(2)))
    }

    @Test func searchListsTheBusiestEntitiesAndPagesWithTheLibraryFooter() async throws {
        let meetings = Self.meetings(40)
        let output = try await run("search_library", ["limit": .number(1)], source: Self.source(library: try Self.library()),
                                   meetings: meetings)
        #expect(!output.isError)
        let lines = output.content.split(separator: "\n").map(String.init)
        #expect(lines.first?.contains("busiest first") == true)
        #expect(lines.contains { $0.contains(Self.team.uuidString) && $0.hasSuffix("| 5") })
        #expect(!output.content.contains(Self.project.uuidString))
        #expect(lines.contains { $0.hasPrefix("page: items 1–1 of 2; next offset: 1") })
        #expect(lines.last == "library: 40 meetings, from stored entity pages")
        let named = try await run("search_library", ["query": .string("portal")], source: Self.source(library: try Self.library()),
                                  meetings: meetings)
        #expect(named.content.contains(Self.project.uuidString) && !named.content.contains(Self.team.uuidString))
    }

    @Test func anEntityPageShowsItsClaimsWithTheirFirstPassage() async throws {
        let output = try await run("get_library_entity", ["entityID": .string(Self.project.uuidString)],
                                   source: Self.source(library: try Self.library()), meetings: Self.meetings(40))
        #expect(!output.isError)
        #expect(output.content.contains("entity \(Self.project.uuidString) | Example portal"))
        #expect(output.content.contains("blocks") && output.content.contains("meeting \(Self.meeting.uuidString)"))
        #expect(output.content.contains("The platform team is blocking the portal."))
        #expect(output.content.hasSuffix("library: 40 meetings, from stored entity pages"))
    }

    @Test func aMissingPageInvalidArgumentsAndWithdrawnConsentAreRecoverableErrors() async throws {
        let meetings = Self.meetings(40)
        let source = Self.source(library: try Self.library())
        let unknown = try await run("get_library_entity", ["entityID": .string(UUID().uuidString)], source: source, meetings: meetings)
        #expect(unknown.isError && unknown.content.contains("no page is stored"))
        let notStored = try await run("get_library_entity", ["entityID": .string(Self.team.uuidString)],
                                      source: Self.source(library: try Self.library(stored: false)), meetings: meetings)
        #expect(notStored.isError)
        let extra = try await run("search_library", ["bogus": .bool(true)], source: source, meetings: meetings)
        #expect(extra.isError && extra.content.contains("Unknown argument"))
        let badID = try await run("get_library_entity", ["entityID": .string("nope")], source: source, meetings: meetings)
        #expect(badID.isError)
        let refused = try await run("search_library", [:], source: Self.source(library: try Self.library(), consent: false),
                                    meetings: meetings)
        #expect(refused.isError && refused.content.contains("not authorized"))
        #expect(!refused.content.contains(Self.team.uuidString))
    }

    @Test func theBriefNamesTheBusiestEntitiesAndIsOmittedWhenNothingIsStored() {
        let entity = KnowledgePageRows.LibraryEntity(id: Self.team, name: "Platform team", kind: .team, claimCount: 5)
        let text = ChatKnowledgeLibraryBrief.text(entities: [entity], total: 12, meetings: 40)
        #expect(text?.contains("12 stored entity pages") == true && text?.contains("40 newest selected meetings") == true)
        #expect(text?.contains("- \(Self.team.uuidString) | Platform team | team | 5") == true)
        #expect(ChatKnowledgeLibraryBrief.text(entities: [], total: 0, meetings: 40) == nil)
    }

    @Test func theLibraryPolicyReplacesTheScopedOneAndNamesOnlyItsOwnTools() throws {
        let prompt = try HarnessChatService.system(artifacts: [], knowledge: true, brief: "b", library: true)
        let policy = try #require(prompt.sections.first { $0.name == "knowledge_policy" })
        #expect(policy.text == HarnessChatService.knowledgeLibraryPolicy)
        for tool in ChatKnowledgeLibraryTools.names { #expect(policy.text.contains(tool)) }
        #expect(!policy.text.contains("get_context_pack"))
        let scoped = try HarnessChatService.system(artifacts: [], knowledge: true)
        #expect(scoped.sections.first { $0.name == "knowledge_policy" }?.text == HarnessChatService.knowledgePolicy)
    }
}
