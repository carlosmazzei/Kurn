import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
    /// What a question over the whole library costs before the model is asked: 100 indexed meetings of about an hour.
    /// `main_actor` is the read done where Ask did it until 2027-01, on the main actor; `loader` is the same read
    /// away from it, and `main_stall` the longest the main actor was held meanwhile. `composer` is one check of which
    /// meetings the scope reaches, which the Ask composer does on every letter typed. Times go to
    /// `[ask-source-scale]` lines for comparison between runs; no threshold is asserted.
    @MainActor
    struct AskSourceSnapshotScaleTests {
        private static let meetingCount = 100
        private static let segmentsPerMeeting = 320
        private static let chunksPerMeeting = 100

        private static func container() throws -> ModelContainer {
            let schema = Schema(KurnModelGraph.currentModels)
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        }

        private static func seed(_ container: ModelContainer) throws {
            let writer = ModelContext(container)
            let vector = (0..<512).map { Float($0) / 512 }
            let line = "the budget for next quarter depends on how many people we can hire before the release and whether the "
                + "vendor agrees to move the contract so we should review every open action today"
            for index in 0..<meetingCount {
                let meeting = Meeting(title: "Meeting \(index)")
                writer.insert(meeting)
                let recording = Recording(meeting: meeting, fileName: "\(index).m4a", duration: 3_600, transcriptionStatus: .done)
                writer.insert(recording)
                let segments = (0..<segmentsPerMeeting).map { offset in
                    TranscriptSegment(speakerLabel: "Speaker \(offset % 4 + 1)", startTime: Double(offset) * 11,
                                      endTime: Double(offset) * 11 + 10, text: "\(line) \(index) \(offset)", confidence: 0.9)
                }
                writer.insert(Transcript(recording: recording, segments: segments, language: "en"))
                for passage in 0..<chunksPerMeeting {
                    writer.insert(SemanticChunk(meeting: meeting, recordingID: recording.id, text: "Passage \(passage)",
                                                startTime: 0, endTime: 1, speakerLabel: "Speaker 1", vector: vector,
                                                modelIdentifier: "test"))
                }
            }
            try writer.save()
        }

        @Test func copyingTheSourcesOfAHundredLongMeetings() async throws {
            let container = try Self.container()
            try Self.seed(container)
            let scope = ChatSourceScope(kind: .library)

            // Each read goes through a context that has never seen the library, as after a launch.
            let first = ModelContext(container)
            var expected: ChatSourceSnapshot?
            report("main_actor", try ContinuousClock().measure {
                expected = try ChatSourceSnapshot.read(scope: scope, in: first)
            })

            let stall = StallMeter()
            stall.start()
            var loaded: ChatSourceSnapshot?
            report("loader", try await ContinuousClock().measure {
                loaded = try await ChatSourceSnapshotLoader(container: container).load(scope: scope)
            })
            report("main_stall", stall.stop())

            let composer = ModelContext(container)
            let meetings = try composer.fetch(FetchDescriptor<Meeting>())
            var reached: [Meeting] = []
            TranscriptSegmentsCache.shared.removeAll()
            report("composer_first", ContinuousClock().measure {
                reached = SourceScopeResolver.resolve(scope, meetings: meetings, tags: [], folders: [],
                                                      isTranscribed: { $0.hasStoredTranscript }).meetings
            })
            report("composer_again", ContinuousClock().measure {
                reached = SourceScopeResolver.resolve(scope, meetings: meetings, tags: [], folders: [],
                                                      isTranscribed: { $0.hasStoredTranscript }).meetings
            })

            #expect(reached.count == Self.meetingCount)

            let snapshot = try #require(loaded)
            #expect(snapshot.sources.count == Self.meetingCount)
            #expect(snapshot.sources.values.allSatisfy {
                $0.passages.count == Self.segmentsPerMeeting && $0.candidates.count == Self.chunksPerMeeting
            })
            #expect(snapshot.workload == expected?.workload)
        }

        /// The longest time between two turns of a task that only asks for the main actor.
        @MainActor
        private final class StallMeter {
            private var longest = Duration.zero
            private var last = ContinuousClock.now
            private var task: Task<Void, Never>?

            func start() {
                last = .now
                task = Task { [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(2))
                        self?.tick()
                    }
                }
            }

            func stop() -> Duration {
                tick()
                task?.cancel()
                return longest
            }

            private func tick() {
                let now = ContinuousClock.now
                longest = max(longest, now - last)
                last = now
            }
        }

        private func report(_ stage: String, _ elapsed: Duration) {
            let milliseconds = Int(elapsed.components.seconds * 1_000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
            print("[ask-source-scale] stage=\(stage) ms=\(milliseconds)")
        }
    }
}
