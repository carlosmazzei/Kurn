import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
    /// What typing in the meetings list's search field costs on a large library: 500 meetings of about an hour. The
    /// list matches every keystroke against every transcript on the main actor, so each `keystroke` figure is time the
    /// keyboard waits. Times go to `[list-search-scale]` lines for comparison between runs; like the other scale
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

        @Test func typingInALibraryOfFiveHundredLongMeetings() throws {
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

            // A context that has never seen the library, as after a launch: the first keystroke pays the reads.
            let reader = ModelContext(container)
            let meetings = try reader.fetch(FetchDescriptor<Meeting>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            #expect(meetings.count == Self.meetingCount)
            TranscriptSegmentsCache.shared.removeAll()

            // The word is typed letter by letter. Every prefix occurs at the end of one transcript only, so the whole
            // library is read each time.
            var found: [Meeting] = []
            for length in 1...6 {
                let query = String(Self.needle.prefix(length))
                let elapsed = ContinuousClock().measure { found = meetings.filter { $0.matches(search: query) } }
                report("keystroke_\(length)", elapsed)
            }
            #expect(found.map(\.title) == ["Meeting 0"])

            let bytes = meetings.reduce(0) { $0 + $1.recordings.reduce(0) { $0 + ($1.transcript?.segmentsData.count ?? 0) } }
            print("[list-search-scale] meetings=\(meetings.count) transcript_mb=\(bytes / 1_048_576)")

            // The pieces, over the same transcripts: reading the JSON, and comparing text already in memory.
            let transcripts = meetings.flatMap { $0.recordings.compactMap(\.transcript) }
            var texts: [String] = []
            report("decode_all", ContinuousClock().measure {
                texts = transcripts.map { transcript in
                    (JSONStorage.decodeAuthoritative([TranscriptSegment].self, from: transcript.segmentsData).decodedValue ?? [])
                        .map(\.text).joined(separator: "\n")
                }
            })
            var hits = 0
            report("scan_localized", ContinuousClock().measure {
                hits = texts.count { $0.localizedCaseInsensitiveContains(Self.needle) }
            })
            #expect(hits == 1)
            TranscriptSegmentsCache.shared.removeAll()
        }

        /// The semantic pass snapshots every passage of the library on the main actor once typing pauses.
        @Test func snapshottingThePassagesOfAHundredMeetings() throws {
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

            let meetings = try ModelContext(container).fetch(FetchDescriptor<Meeting>())
            for pass in ["cold", "warm"] {
                var candidates: [SemanticSearchCandidate] = []
                report("passages_10000_\(pass)", ContinuousClock().measure {
                    candidates = meetings.flatMap { $0.semanticChunks.map(\.searchCandidate) }
                })
                #expect(candidates.count == 10_000)
            }
        }

        private static func milliseconds(_ duration: Duration) -> Int {
            Int(duration.components.seconds * 1_000 + duration.components.attoseconds / 1_000_000_000_000_000)
        }

        private func report(_ stage: String, _ elapsed: Duration) {
            print("[list-search-scale] stage=\(stage) ms=\(Self.milliseconds(elapsed))")
        }
    }
}
