import AgentHarness
import Foundation
import KurnCore
import Testing
@testable import Kurn

/// K7.3: the `knowledge_brief` section is a map of what the authorized knowledge holds, worded in the tools' compact
/// text, read once per run and carried like any other system-prompt section.
@MainActor
struct ChatKnowledgeBriefTests {
    private nonisolated static let meeting = UUID(), recording = UUID()
    private nonisolated static let project = UUID(), person = UUID(), action = UUID()
    private let now = Date(timeIntervalSince1970: 1_794_700_800)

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
                  .init(id: UUID(), recordingID: recording, segmentIDs: ["s1"], quote: "A verbatim quote that must stay out.",
                        startMs: 0, endMs: 1_000, attributedSpeaker: "Speaker 1"),
              ]))
    }

    private nonisolated static func read() throws -> KnowledgeBrowserRead {
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: project, kind: .project, name: "Example portal"),
            .init(id: person, kind: .person, name: "Avery Example"),
            .init(id: action, kind: .actionItem, name: String(repeating: "L", count: 200)),
        ]
        let facts = [
            fact(action, .partOf, object: project),
            fact(action, .assignedTo, object: person, from: day("2026-10-20")),
            fact(action, .hasStatus, value: .enumeration("committed"), from: day("2026-10-20")),
            fact(project, .hasStatus, value: .enumeration("open"), from: day("2026-10-05")),
        ]
        return try KnowledgeBrowserRead(meetingIDs: [meeting], wiki: .init(revision: 11, entities: entities, facts: facts),
                                        meetingTitles: [meeting: "Planning"])
    }

    private static func source(featureEnabled: Bool = true,
                               read makeRead: @escaping @Sendable () throws -> KnowledgeBrowserRead = { try read() }) -> ChatKnowledgeSource {
        ChatKnowledgeSource(
            read: { _, _ in try makeRead() },
            authorization: { ids in
                KnowledgeSourceAuthorization(featureEnabled: featureEnabled, meetingIDs: ids, policies: [
                    KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [AIProvider.openAI.id], maxRemoteClassification: .internal),
                ], sourceClassifications: [.internal])
            },
            remoteConsent: { _ in true })
    }

    @Test func theBriefListsEntitiesActionsAndChangesWithTheIDsToQueryAndNoQuote() async throws {
        let text = try #require(await ChatKnowledgeBrief.text(source: Self.source(), meetings: [Self.meeting], provider: .openAI))
        #expect(text.hasPrefix("Knowledge brief:") && text.contains("3 entities, 4 claims, from 1 meetings with claims"))
        #expect(text.contains("never evidence") && text.contains("get_context_pack"))
        #expect(text.contains("busiest entities (entity | name | kind | claims):"))
        #expect(text.contains("- \(Self.project.uuidString) | Example portal | project | "))
        #expect(text.contains("open actions, by their latest stated status (action | name | status):"))
        #expect(text.contains("| committed"))
        #expect(text.contains("latest stated changes (entity | name | change | what it became | stated):"))
        #expect(text.contains("assigned | Avery Example | 2026-10-20"))
        // Orientation only: no evidence quote, and long names are clipped to one line.
        #expect(!text.contains("verbatim quote"))
        #expect(!text.contains(String(repeating: "L", count: 200)))
    }

    @Test func aRefusedOrFailedReadMeansNoBriefNotAFailedRun() async {
        let off = await ChatKnowledgeBrief.text(source: Self.source(featureEnabled: false), meetings: [Self.meeting], provider: .openAI)
        #expect(off == nil)
        struct Broken: Error {}
        let failed = await ChatKnowledgeBrief.text(source: Self.source(read: { throw Broken() }), meetings: [Self.meeting],
                                                   provider: .openAI)
        #expect(failed == nil)
    }

    @Test func theBriefIgnoresTheGlobalRevisionSoUnrelatedCompilationsKeepThePromptStable() async throws {
        func read(revision: Int) -> KnowledgeBrowserRead {
            let pages = (try? Self.read()) ?? { fatalError("fixture") }()
            return (try? KnowledgeBrowserRead(meetingIDs: [Self.meeting], wiki: .init(
                revision: revision, entities: pages.pages.map(\.entity), facts: pages.pages.flatMap { $0.sections.flatMap(\.entries) }.map(\.fact)),
                meetingTitles: [Self.meeting: "Planning"])) ?? pages
        }
        let first = await ChatKnowledgeBrief.text(source: Self.source(read: { read(revision: 11) }), meetings: [Self.meeting], provider: .openAI)
        let later = await ChatKnowledgeBrief.text(source: Self.source(read: { read(revision: 99) }), meetings: [Self.meeting], provider: .openAI)
        #expect(first != nil && first == later)
        #expect(first?.contains("revision") == false)
    }

    @Test func aRefreshKeepsTheBriefOnlyWhileTheMeetingsAreStillReadable() {
        let meetings: Set<UUID> = [Self.meeting]
        #expect(ChatKnowledgeBrief.stillAuthorized("brief", source: Self.source(), meetings: meetings, provider: .openAI) == "brief")
        // Consent withdrawn, the feature off, nothing selected, no source or no brief: the section is dropped.
        let withdrawn = ChatKnowledgeSource(
            read: { _, _ in try Self.read() },
            authorization: { ids in
                KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: ids, policies: [
                    KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [AIProvider.openAI.id], maxRemoteClassification: .internal),
                ], sourceClassifications: [.internal])
            },
            remoteConsent: { _ in false })
        #expect(ChatKnowledgeBrief.stillAuthorized("brief", source: withdrawn, meetings: meetings, provider: .openAI) == nil)
        #expect(ChatKnowledgeBrief.stillAuthorized("brief", source: Self.source(featureEnabled: false), meetings: meetings,
                                                   provider: .openAI) == nil)
        #expect(ChatKnowledgeBrief.stillAuthorized("brief", source: Self.source(), meetings: [], provider: .openAI) == nil)
        #expect(ChatKnowledgeBrief.stillAuthorized("brief", source: nil, meetings: meetings, provider: .openAI) == nil)
        #expect(ChatKnowledgeBrief.stillAuthorized(nil, source: Self.source(), meetings: meetings, provider: .openAI) == nil)
    }

    @Test func noKnowledgeIsNoBrief() {
        #expect(ChatKnowledgeBrief.text(KnowledgeBrief.build(pages: [])) == nil)
    }

    @Test func theSectionFollowsThePolicyAndOnlyWhenKnowledgeIsOffered() throws {
        let locale = Locale(identifier: "en_US")
        let with = try HarnessChatService.system(artifacts: [], knowledge: true, brief: "Knowledge brief: one.", now: now,
                                                 timeZone: .gmt, locale: locale)
        #expect(with.sections.map(\.name) == ["instructions", "user_context", "documents", "knowledge_policy", "knowledge_brief"])
        #expect(with.sections[4].text == "Knowledge brief: one.")
        // No knowledge tools, no brief: it would describe tools the model does not have.
        let without = try HarnessChatService.system(artifacts: [], knowledge: false, brief: "Knowledge brief: one.", now: now,
                                                    timeZone: .gmt, locale: locale)
        #expect(!without.sections.map(\.name).contains("knowledge_brief"))
        // A run with knowledge but no brief keeps the previous prompt exactly.
        let plain = try HarnessChatService.system(artifacts: [], knowledge: true, now: now, timeZone: .gmt, locale: locale)
        #expect(plain.sections.map(\.name) == ["instructions", "user_context", "documents", "knowledge_policy"])
    }

    @Test func aChangedBriefPatchesOnlyItsOwnSectionSoTheStablePrefixKeepsItsCache() throws {
        let locale = Locale(identifier: "en_US")
        func prompt(_ brief: String?) throws -> AgentSystemPrompt {
            try HarnessChatService.system(artifacts: [], knowledge: true, brief: brief, now: now, timeZone: .gmt, locale: locale)
        }
        let first = try prompt("Knowledge brief: revision 1."), second = try prompt("Knowledge brief: revision 2.")
        #expect(first.patch(to: second).changes.map(\.name) == ["knowledge_brief"])
        #expect(first.applying(first.patch(to: second)) == second)
        // The same knowledge gives the same prompt, and gaining or losing the brief patches only that section.
        #expect(try prompt("Knowledge brief: revision 1.") == first)
        #expect(try prompt(nil).patch(to: first).changes.map(\.name) == ["knowledge_brief"])
        #expect(first.applying(first.patch(to: try prompt(nil))) == (try prompt(nil)))
    }

    @Test func thePolicyTellsTheModelTheBriefIsAMapNotEvidence() {
        #expect(HarnessChatService.knowledgePolicy.contains("knowledge_brief"))
        #expect(HarnessChatService.knowledgePolicy.contains("never as evidence"))
    }
}
