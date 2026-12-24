import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// The compiled facts a transcript search shows under its passages.
@Suite struct ChatKnowledgeFactsTests {
    private struct Reader: ChatSourceReader {
        let meeting: UUID
        var passages: [ChatSourcePassage] = []
        func listSources() async throws -> [ChatSource] {
            [ChatSource(id: meeting, title: "Weekly", date: .distantPast, duration: 10, tags: [], folder: nil,
                        availability: ChatSourceAvailability(summary: false, attachments: false))]
        }
        func search(query: String, meetingIDs: Set<UUID>, limit: Int) async throws -> [ChatSourcePassage] { passages }
        func readTranscript(meetingID: UUID, offset: Int, limit: Int) async throws -> ChatTranscriptPage { .init(passages: [], total: 0) }
        func readSummary(meetingID: UUID) async throws -> String? { nil }
        func listAttachments(meetingID: UUID) async throws -> [ChatSourceAttachment] { [] }
        func readAttachment(meetingID: UUID, attachmentID: UUID) async throws -> String? { nil }
    }

    private static let meeting = UUID(), topic = UUID()

    private static func turn(_ index: Int) -> String { "Listen, decision \(index) was taken because of the rain." }

    /// `count` statuses of one project, said a day apart, each quoting part of a longer turn.
    private static func read(count: Int = 2, padding: String = "") throws -> KnowledgeBrowserRead {
        let recording = UUID(), evidence = (0..<count).map { _ in UUID() }
        var facts: [KnowledgeWikiSnapshot.Fact] = []
        for index in 0..<count {
            let cited = KnowledgeWikiSnapshot.Evidence(id: evidence[index], recordingID: recording, segmentIDs: ["s\(index)"],
                                                       quote: "decision \(index)", startMs: index * 60_000, endMs: index * 60_000 + 5_000,
                                                       attributedSpeaker: "Ana")
            let said = Date(timeIntervalSince1970: Double(index) * 86_400)
            facts.append(.init(
                id: UUID(), subjectID: topic, predicate: .hasStatus, value: .enumeration("open"),
                qualifiers: .init(modality: .reported, polarity: index == 0 ? .negative : .positive, claimKind: .internalStatusReport,
                                  authority: .attributed, confidence: .medium, review: .machineExtracted),
                source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 0), observedAt: said,
                              evidence: [cited])))
        }
        let wiki = KnowledgeWikiSnapshot(revision: 1, entities: [.init(id: topic, kind: .project, name: "Example portal")],
                                         facts: facts)
        let turns = evidence.indices.map { index in
            (evidence[index], [TranscriptSegment(speakerLabel: "Ana", startTime: Double(index) * 60, endTime: Double(index) * 60 + 5,
                                                 text: turn(index) + padding)])
        }
        return try KnowledgeBrowserRead(meetingIDs: [meeting], wiki: wiki, meetingTitles: [meeting: "Weekly"], policyRevisionKey: "p",
                                        citedTurns: Dictionary(uniqueKeysWithValues: turns))
    }

    private static func source(_ read: KnowledgeBrowserRead, consent: Bool = true) -> ChatKnowledgeSource {
        ChatKnowledgeSource(
            read: { _, _ in read },
            authorization: { ids in
                KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: ids, policies: [
                    KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [AIProvider.openAI.id], maxRemoteClassification: .internal),
                ], sourceClassifications: [.internal])
            },
            remoteConsent: { _ in consent })
    }

    private func search(_ query: String = "portal", source: ChatKnowledgeSource, passages: [ChatSourcePassage] = [],
                        offset: Int = 0) async throws -> AgentToolOutput {
        let facts = ChatKnowledgeFacts(source: source, meetings: [Self.meeting], provider: .openAI)
        let tools = ChatSourceTools.make(reader: Reader(meeting: Self.meeting, passages: passages), allowedMeetingIDs: [Self.meeting],
                                         scope: ChatSourceScope(kind: .library), facts: facts)
        return try await #require(tools.first { $0.spec.name == "search" })
            .execute(.object(["query": .string(query), "offset": .number(Double(offset))]))
    }

    @Test func aSearchShowsWhatItsQueryNamesOldestFirstWithTheWholeTurn() async throws {
        let text = try await search(source: Self.source(try Self.read())).content
        let lines = text.split(separator: "\n").map(String.init)
        let start = try #require(lines.firstIndex(of: ChatKnowledgeFacts.header))
        #expect(lines[start + 1] == "Example portal (project)")
        #expect(lines[start + 2].hasPrefix("- 1970-01-01 | NOT Example portal hasStatus open | reported | Weekly [0:00] Ana: "))
        #expect(lines[start + 3].hasPrefix("- 1970-01-02 | Example portal hasStatus open | reported | Weekly [1:00] Ana: "))
        #expect(lines[start + 3].hasSuffix("\"\(Self.turn(1))\""))
        #expect(lines.count == start + 4)
    }

    @Test func aTurnThePageAlreadyShowsIsPointedAtAndLaterPagesCarryNoFacts() async throws {
        let passage = ChatSourcePassage(meetingID: Self.meeting, timestamp: 0, speaker: "Ana", text: Self.turn(0))
        let source = Self.source(try Self.read())
        let first = try await search(source: source, passages: [passage, passage]).content
        #expect(first.contains("[0:00] Ana: (above)"))
        #expect(first.contains("[1:00] Ana: \"\(Self.turn(1))\""))
        let next = try await search(source: source, passages: [passage, passage], offset: 1).content
        #expect(!next.contains(ChatKnowledgeFacts.header))
    }

    @Test func aTurnCutFromTheFullPageIsQuotedRatherThanPointedAt() async throws {
        let filler = (0..<9).map {
            ChatSourcePassage(meetingID: Self.meeting, timestamp: Double($0 + 100), speaker: "Bo", text: String(repeating: "é", count: 1_100))
        }
        let cited = ChatSourcePassage(meetingID: Self.meeting, timestamp: 60, speaker: "Ana", text: Self.turn(1))
        let output = try await search(source: Self.source(try Self.read(count: 8, padding: String(repeating: " rain", count: 60))),
                                      passages: filler + [cited])
        #expect(output.content.utf8.count <= 18_000)
        #expect(!output.content.contains("(above)"))
    }

    @Test func onlyTheLatestFactsAreShownAndTheRestAreCounted() async throws {
        let text = try await search(source: Self.source(try Self.read(count: 12))).content
        #expect(text.contains("Example portal (project) | the 8 latest of 12 facts"))
        #expect(text.contains("decision 11 ") && text.contains("decision 4 ") && !text.contains("decision 3 "))
        let long = try await search(source: Self.source(try Self.read(count: 8, padding: String(repeating: " rain", count: 100)))).content
        #expect(long.contains("latest of 8 facts") && long.contains("decision 7 "))
        #expect(long.utf8.count < ChatKnowledgeFacts.entityBytes + 1_000)
    }

    @Test func aMeetingWhoseTranscriptIsNotReadableIsQuotedOnlyInTheClaimsOwnWords() async throws {
        let facts = ChatKnowledgeFacts(source: Self.source(try Self.read()), meetings: [Self.meeting], provider: .openAI)
        let text = try await facts.found(query: "portal").lines(shown: [], spoken: []).map(\.text).joined(separator: "\n")
        #expect(text.contains("[1:00] Ana: \"decision 1\""))
        #expect(!text.contains("rain"))
    }

    @Test func aQueryThatNamesNothingAddsNothingAndARefusedReadSaysSoWithoutFailingTheSearch() async throws {
        let read = try Self.read()
        let nothing = try await search("zebra", source: Self.source(read)).content
        #expect(!nothing.contains("compiled facts"))
        let refused = try await search(source: Self.source(read, consent: false))
        #expect(!refused.isError)
        #expect(refused.content.hasSuffix("compiled facts: unavailable for this search"))
        #expect(!refused.content.contains("Example portal"))
    }

    @MainActor
    @Test func knowledgeJoinsTheSearchAndKeepsItsOwnToolsOnlyWithoutATranscript() async throws {
        let info = ChatSource(id: Self.meeting, title: "Weekly", date: .distantPast, duration: 10, tags: [], folder: nil,
                              availability: ChatSourceAvailability(summary: false, attachments: false))
        func run(_ parts: Set<ChatSourcePart>, _ source: ChatKnowledgeSource?) -> ChatKnowledgeRun {
            ChatKnowledgeRun.resolve(source: source, sources: [info], scope: ChatSourceScope(kind: .library, parts: parts),
                                     provider: .openAI, now: { Date(timeIntervalSince1970: 0) })
        }
        let source = Self.source(try Self.read())
        let joined = run([.transcript, .knowledge], source)
        #expect(joined.access == .search && joined.facts != nil && joined.tools.isEmpty)
        #expect(await joined.brief(.openAI) == nil)
        let alone = run([.knowledge], source)
        #expect(alone.access == .tools && alone.facts == nil && !alone.tools.isEmpty)
        #expect(await alone.brief(.openAI) != nil)
        for none in [run([.transcript], source), run([.transcript, .knowledge], nil),
                     run([.transcript, .knowledge], Self.source(try Self.read(), consent: false))] {
            #expect(none.access == .none && none.facts == nil && none.tools.isEmpty)
            #expect(await none.brief(.openAI) == nil)
        }
    }
}
