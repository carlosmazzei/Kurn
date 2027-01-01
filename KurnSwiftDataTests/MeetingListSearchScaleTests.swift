import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
    /// What typing in the meetings list's search field costs on a large library: 500 meetings of about an hour. A
    /// `keystroke` figure is time the keyboard waits (titles and notes, on the main actor); `transcripts` and
    /// `passages` figures are how long the rest of the results take to join, away from it. Before
    /// `MeetingLibrarySearch` the transcripts were part of every keystroke: about 1,070 ms on the CI simulator
    /// (2027-01-01). Times go to `[list-search-scale]` lines for comparison between runs; like the other scale
    /// suites, no threshold is asserted, only that the search finds what it should.
    @MainActor
    struct MeetingListSearchScaleTests {
        private static let meetingCount = 500
        /// An hour of talk: a turn of some 30 words every 11 seconds.
        private static let segmentsPerMeeting = 320
        private static let needle = "zirconium"

        private static let words = """
        the budget for next quarter depends on how many people we can hire before the release and whether the vendor \
        agrees to move the contract so we should review every open action with the platform team today because support \
        reported three incidents last week while design still waits for an answer about the onboarding flow
        """.split(separator: " ").map(String.init)

        private static func container() throws -> ModelContainer {
            let schema = Schema(KurnModelGraph.currentModels)
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        }

        private static func lines(meeting: Int) -> [String] {
            (0..<segmentsPerMeeting).map { segment in
                (0..<30).map { words[(meeting &* 31 &+ segment &* 17 &+ $0 &* 7) % words.count] }.joined(separator: " ")
            }
        }

        @Test func typingInALibraryOfFiveHundredLongMeetings() async throws {
            let container = try Self.container()
            let writer = ModelContext(container)
            for index in 0..<Self.meetingCount {
                let meeting = Meeting(title: "Meeting \(index)")
                writer.insert(meeting)
                let recording = Recording(meeting: meeting, fileName: "\(index).m4a", duration: 3_600, transcriptionStatus: .done)
                writer.insert(recording)
                var lines = Self.lines(meeting: index)
                if index == 0 { lines[lines.count - 1] += " \(Self.needle)" }
                let segments = lines.enumerated().map { offset, text in
                    TranscriptSegment(speakerLabel: "Speaker \(offset % 4 + 1)", startTime: Double(offset) * 11,
                                      endTime: Double(offset) * 11 + 10, text: text, confidence: 0.9)
                }
                writer.insert(Transcript(recording: recording, segments: segments, language: "en"))
            }
            try writer.save()

            // Read through what has never seen the library, as after a launch.
            let reader = ModelContext(container)
            let meetings = try reader.fetch(FetchDescriptor<Meeting>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            #expect(meetings.count == Self.meetingCount)
            let list = MeetingsListSearch()
            let library = MeetingLibrarySearch(container: container)

            // The word is typed letter by letter. Every prefix occurs at the end of one transcript only, so the whole
            // library is compared each time; only the first letter pays for reading it.
            for length in 1...6 {
                let query = String(Self.needle.prefix(length))
                let typed = ContinuousClock().measure { _ = list.visible(meetings, query: query, order: .dateNewest) }
                report("keystroke_\(length)", typed)
                var found: Set<UUID> = []
                let read = try await ContinuousClock().measure { found = try await library.transcriptMatches(query) }
                report("transcripts_\(length)", read)
                #expect(found == Set(meetings.filter { $0.title == "Meeting 0" }.map(\.id)))
            }
            await library.release()
        }

        private struct FixedEmbedder: TextEmbedding {
            let modelIdentifier = "test"
            let vector: [Float]
            func embed(_ texts: [String]) async throws -> [[Float]] { texts.map { _ in vector } }
        }

        /// Ranking by meaning reads every passage of the library once typing pauses.
        @Test func rankingThePassagesOfAHundredMeetings() async throws {
            let container = try Self.container()
            let writer = ModelContext(container)
            let vector = (0..<512).map { Float($0) / 512 }
            for index in 0..<100 {
                let meeting = Meeting(title: "Meeting \(index)")
                writer.insert(meeting)
                for passage in 0..<100 {
                    writer.insert(SemanticChunk(meeting: meeting, recordingID: meeting.id, text: "Passage \(passage)",
                                                startTime: 0, endTime: 1, speakerLabel: "Speaker 1", vector: vector,
                                                modelIdentifier: "test"))
                }
            }
            try writer.save()

            let scope = Set(try writer.fetch(FetchDescriptor<Meeting>()).map(\.id))
            let library = MeetingLibrarySearch(container: container, service: SemanticSearchService(embedder: FixedEmbedder(vector: vector)))
            var hits: [SemanticSearchService.Hit] = []
            report("passages_10000", try await ContinuousClock().measure {
                hits = try await library.passages(for: "anything", in: scope, limit: 30, minScore: 0.1)
            })
            #expect(hits.count == 30)
        }

        private static func milliseconds(_ duration: Duration) -> Int {
            Int(duration.components.seconds * 1_000 + duration.components.attoseconds / 1_000_000_000_000_000)
        }

        private func report(_ stage: String, _ elapsed: Duration) {
            print("[list-search-scale] stage=\(stage) ms=\(Self.milliseconds(elapsed))")
        }
    }
}
