import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
@testable import Kurn

/// The meetings of one fixture behind the app's own source tools, as `LibraryChatSourceReader` shows them; search is the
/// lexical half of the hybrid search over `TranscriptChunker` passages, as in the evaluation on a simulator.
struct FixtureReader: ChatSourceReader {
    let fixture: KnowledgeAskEvalFixture
    let summaries: [String: String]
    let chunks: [ChatSourcePassage]

    init(_ fixture: KnowledgeAskEvalFixture, summaries: [String: String]) {
        self.fixture = fixture
        self.summaries = summaries
        chunks = fixture.sources.flatMap { source -> [ChatSourcePassage] in
            guard let id = fixture.meetingID(of: source.id) else { return [] }
            return TranscriptChunker.chunk([.init(recordingID: id, offset: 0, segments: Self.segments(source))]).map {
                ChatSourcePassage(meetingID: id, timestamp: $0.startTime, speaker: $0.speakerLabel, text: $0.text)
            }
        }
    }

    static func segments(_ source: KnowledgeAskEvalFixture.Source) -> [TranscriptSegment] {
        source.segments.map {
            TranscriptSegment(speakerLabel: $0.speaker ?? "Speaker", startTime: Double($0.startMs) / 1_000,
                              endTime: Double($0.endMs) / 1_000, text: $0.text)
        }
    }

    private func source(_ id: UUID) -> KnowledgeAskEvalFixture.Source? { fixture.sources.first { fixture.meetingID(of: $0.id) == id } }

    private func spoken(_ id: UUID) -> [ChatSourcePassage] {
        (source(id)?.segments ?? []).map {
            ChatSourcePassage(meetingID: id, timestamp: Double($0.startMs) / 1_000, speaker: $0.speaker ?? "Speaker", text: $0.text)
        }
    }

    func summary(_ id: UUID) -> String? { summaries[fixture.id + "/" + fixture.title(of: id)].map { text in
        let sections = (try? SummaryMarkdown.sections(from: text)) ?? []
        return sections.map { section in
            ([section.title.isEmpty ? nil : "## \(section.title)", section.body.isEmpty ? nil : section.body].compactMap { $0 }
                + section.items.map { "- \($0)" }).joined(separator: "\n")
        }.joined(separator: "\n\n")
    } }

    func listSources() async throws -> [ChatSource] {
        fixture.sources.compactMap { source in
            guard let id = fixture.meetingID(of: source.id) else { return nil }
            return ChatSource(id: id, title: fixture.title(of: id), date: KnowledgeAskEvalFixture.instant(source.recordedAt) ?? Date(timeIntervalSince1970: 0),
                              duration: Double(source.segments.map(\.endMs).max() ?? 0) / 1_000,
                              availability: .init(summary: summary(id) != nil))
        }
    }

    func search(query: String, meetingIDs: Set<UUID>, limit: Int) async throws -> [ChatSourcePassage] {
        let pool = chunks.filter { meetingIDs.contains($0.meetingID) }
        return HybridSearchRanking.bm25Order(query: query, texts: pool.map(\.text)).prefix(min(max(limit, 1), 100)).map {
            pool[$0].attributingTurns(from: spoken(pool[$0].meetingID))
        }
    }

    func readTranscript(meetingID: UUID, offset: Int, limit: Int) async throws -> ChatTranscriptPage {
        let passages = spoken(meetingID)
        return ChatTranscriptPage(passages: Array(passages.dropFirst(max(0, offset)).prefix(min(max(limit, 0), 50))), total: passages.count)
    }

    func readSummary(meetingID: UUID) async throws -> String? { summary(meetingID) }
    func listAttachments(meetingID: UUID) async throws -> [ChatSourceAttachment] { [] }
    func readAttachment(meetingID: UUID, attachmentID: UUID) async throws -> String? { nil }

    /// `ChatWorkloadEstimator` over the same parts.
    var workload: AgentWorkload {
        var units = 0, pages = 0
        for source in fixture.sources {
            let bytes = source.segments.reduce(0) { $0 + $1.text.utf8.count }
            units += 1
            pages += max(1, max((bytes + 7_999) / 8_000, (source.segments.count + 49) / 50))
            if let id = fixture.meetingID(of: source.id), let text = summary(id) {
                units += 1
                pages += max(1, (text.utf8.count + 7_999) / 8_000)
            }
        }
        return AgentWorkload(sourceCount: fixture.sources.count, readableParts: units, estimatedReadPages: pages)
    }
}
