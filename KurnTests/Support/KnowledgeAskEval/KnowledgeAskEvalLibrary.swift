import Foundation
import KurnCore
import SwiftData
@testable import Kurn

/// K7.0: one fixture's meetings in a real, in-memory SwiftData library, so the app's own `HarnessChatService` reads them
/// through its own source tools. Identities, titles and times are the ones the knowledge read uses, so what the model
/// cites from a transcript and from knowledge name the same meeting. Search runs over passages cut by the app's own
/// `TranscriptChunker`, without vectors: the retrieval is the lexical half of the hybrid search, which is also what
/// the app does when its embedder is unavailable.
@MainActor
final class KnowledgeAskEvalLibrary {
    let container: ModelContainer
    let context: ModelContext
    /// How many summaries were generated here (one request each); their tokens are not reported by the summary service.
    private(set) var summaryCalls = 0
    private var summarized = false

    init(_ fixture: KnowledgeAskEvalFixture) throws {
        container = TestModelContainer.make()
        context = ModelContext(container)
        try Self.seed(fixture, in: context)
    }

    static func seed(_ fixture: KnowledgeAskEvalFixture, in context: ModelContext) throws {
        for source in fixture.sources {
            guard let id = fixture.meetingID(of: source.id) else { continue }
            let held = KnowledgeAskEvalFixture.instant(source.recordedAt) ?? Date(timeIntervalSince1970: 0)
            let meeting = Meeting(id: id, title: fixture.title(of: id), createdAt: held)
            context.insert(meeting)
            let duration = TimeInterval(source.segments.map(\.endMs).max() ?? 0) / 1_000
            let recording = Recording(meeting: meeting, fileName: "\(id.uuidString).m4a", duration: duration,
                                      recordedAt: held, transcriptionStatus: .done)
            context.insert(recording)
            let segments = source.segments.map {
                TranscriptSegment(speakerLabel: $0.speaker ?? "Speaker", startTime: TimeInterval($0.startMs) / 1_000,
                                  endTime: TimeInterval($0.endMs) / 1_000, text: $0.text)
            }
            let transcript = Transcript(recording: recording, segments: segments, language: fixture.language)
            context.insert(transcript)
            recording.transcript = transcript
            for chunk in TranscriptChunker.chunk([.init(recordingID: recording.id, offset: 0, segments: segments)]) {
                context.insert(SemanticChunk(meeting: meeting, recordingID: chunk.recordingID, text: chunk.text,
                                             startTime: chunk.startTime, endTime: chunk.endTime,
                                             speakerLabel: chunk.speakerLabel, vector: [], modelIdentifier: "ask-eval"))
            }
        }
        try context.save()
    }

    /// One summary per meeting, written by the app's own `SummaryService` with `llm` and the General template, once for
    /// the library: the variants that read summaries share them, and their cost is a preparation cost, not a question's.
    /// A meeting that already has one is skipped, so a failure part way never pays for the same summary twice. Returns how
    /// many were written by this call.
    @discardableResult
    func ensureSummaries(llm: any LLMProvider, provider: AIProvider, model: String, digest: String = "",
                         records: KnowledgeAskEvalRecords = .init()) async throws -> Int {
        guard !summarized else { return 0 }
        var written = 0
        let service = SummaryService(resolveProvider: { _, _ in llm })
        let meetings = try context.fetch(FetchDescriptor<Meeting>()).sorted { $0.title < $1.title }
        for meeting in meetings where meeting.summaries.isEmpty {
            let text = meeting.assembledContextText(), title = meeting.title
            var generated = false
            let key = KnowledgeAskEvalRecords.key("summary", [provider.id, model, digest, title])
            let sections = try await records.summary(key) {
                generated = true
                return try await service.generate(transcriptText: text, meetingTitle: title, provider: provider, model: model,
                                                  template: .general).sections
            }
            context.insert(Summary(meeting: meeting, sections: sections, templateName: SummaryTemplate.general.name,
                                   provider: provider, model: model))
            try context.save()
            guard generated else { continue }
            summaryCalls += 1
            written += 1
            // Printed as each one is saved, so a failure on a later meeting still reports what was paid for.
            print("[ask-eval] preparation meeting=\(meeting.title) summaries_written=\(summaryCalls)")
        }
        summarized = true
        return written
    }
}
