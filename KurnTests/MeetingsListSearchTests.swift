import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

/// The meetings list's search: titles and notes at once, transcripts and meaning once they are read.
@MainActor
struct MeetingsListSearchTests {
    private struct TableEmbedder: TextEmbedding {
        let modelIdentifier = "stub-v1"
        var table: [String: [Float]] = [:]
        func embed(_ texts: [String]) async throws -> [[Float]] { texts.map { table[$0] ?? [] } }
    }

    private struct FailingEmbedder: TextEmbedding {
        let modelIdentifier = "stub-v1"
        func embed(_ texts: [String]) async throws -> [[Float]] { throw AppError.resourceUnavailable("test") }
    }

    private let container = TestModelContainer.make()
    private var context: ModelContext { container.mainContext }

    private func makeSearch(_ embedder: TextEmbedding = TableEmbedder()) -> MeetingsListSearch {
        MeetingsListSearch(transcriptDelay: .zero, semanticDelay: .zero) {
            MeetingLibrarySearch(container: $0, service: SemanticSearchService(embedder: embedder))
        }
    }

    private func run(_ search: MeetingsListSearch, _ query: String, over meetings: [Meeting], semantic: Bool = false) async {
        await search.run(query: query, scope: Set(meetings.map(\.id)), container: container, semantic: semantic)
    }

    private func addPassage(_ vector: [Float], to meeting: Meeting) throws {
        context.insert(SemanticChunk(meeting: meeting, recordingID: UUID(), text: "passage", startTime: 0, endTime: 1,
                                     speakerLabel: "Speaker 1", vector: vector, modelIdentifier: "stub-v1"))
        try context.save()
    }

    @Test func aTitleMatchesAtOnceAndATranscriptWhenItWasRead() async {
        let titled = MeetingFixtures.transcribed("Roadmap review", in: context)
        let spoken = MeetingFixtures.transcribed("Standup", lines: ["The ROADMAP moved"], in: context)
        let other = MeetingFixtures.transcribed("Lunch", in: context)
        let all = [titled, spoken, other]
        let search = makeSearch()

        #expect(search.isPending("roadmap"))
        #expect(search.visible(all, query: "roadmap", order: .titleAZ).map(\.title) == ["Roadmap review"])

        await run(search, "roadmap", over: all)
        #expect(!search.isPending("roadmap"))
        #expect(search.visible(all, query: "roadmap", order: .titleAZ).map(\.title) == ["Roadmap review", "Standup"])
        #expect(search.visible([titled, other], query: "roadmap", order: .titleAZ).map(\.title) == ["Roadmap review"],
                "a meeting outside what the list shows never joins it")
    }

    @Test func anEmptyQueryShowsEverythingAndClosesTheSearch() async {
        let meeting = MeetingFixtures.transcribed("Standup", in: context)
        let search = makeSearch()
        await run(search, "monday", over: [meeting])
        await run(search, "", over: [meeting])
        #expect(!search.isPending(""))
        #expect(search.isPending("monday"))
        #expect(search.visible([meeting], query: "", order: .dateNewest).count == 1)
    }

    @Test func theLastAnswerStandsInWhileTheNextLetterIsRead() async {
        let meeting = MeetingFixtures.transcribed("Standup", lines: ["the roadmap"], in: context)
        let search = makeSearch()
        await run(search, "road", over: [meeting])
        #expect(search.isPending("roadm"))
        #expect(search.visible([meeting], query: "roadm", order: .dateNewest).count == 1)
        #expect(search.visible([meeting], query: "roa", order: .dateNewest).count == 1)
        #expect(search.visible([meeting], query: "budget", order: .dateNewest).isEmpty)
    }

    @Test func aSavedStoreIsReadAgain() async throws {
        let meeting = MeetingFixtures.transcribed("Standup", in: context)
        let search = makeSearch()
        await search.storeChanged()
        #expect(search.storeRevision == 0, "nothing to refresh while no search is open")

        await run(search, "budget", over: [meeting])
        #expect(search.visible([meeting], query: "budget", order: .dateNewest).isEmpty)
        meeting.recordings.first?.transcript?.segments = [
            TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 1, text: "the budget")
        ]
        try context.save()
        await search.storeChanged()
        #expect(search.storeRevision == 1)
        await run(search, "budget", over: [meeting])
        #expect(search.visible([meeting], query: "budget", order: .dateNewest).count == 1)
    }

    @Test func meetingsCloseInMeaningFollowTheOnesThatMatch() async throws {
        let matching = MeetingFixtures.transcribed("Costs", in: context)
        let close = MeetingFixtures.transcribed("Finance", in: context)
        let loose = MeetingFixtures.transcribed("Lunch", in: context)
        try addPassage([1, 0], to: matching)
        try addPassage([0.98, 0.199], to: close)
        try addPassage([0.6, 0.8], to: loose)
        let all = [matching, close, loose]
        let search = makeSearch(TableEmbedder(table: ["costs": [1, 0]]))

        await run(search, "costs", over: all, semantic: true)
        #expect(search.visible(all, query: "costs", order: .titleAZ).map(\.title) == ["Costs", "Finance"])
        #expect(search.visible(all, query: "cost", order: .titleAZ).map(\.title) == ["Costs"],
                "closeness belongs to the query it was ranked for")

        await run(search, "costs", over: all, semantic: false)
        #expect(search.visible(all, query: "costs", order: .titleAZ).map(\.title) == ["Costs"])
    }

    @Test func onlyTheScopeIsRankedByMeaning() async throws {
        let inside = MeetingFixtures.transcribed("Finance", in: context)
        let outside = MeetingFixtures.transcribed("Archived", in: context)
        try addPassage([0.9, 0.436], to: inside)
        try addPassage([1, 0], to: outside)
        let library = MeetingLibrarySearch(container: container,
                                           service: SemanticSearchService(embedder: TableEmbedder(table: ["costs": [1, 0]])))
        let hits = try await library.passages(for: "costs", in: [inside.id], limit: 5, minScore: 0.1)
        #expect(hits.map(\.meetingID) == [inside.id])
        #expect(try await library.passages(for: "unknown", in: [inside.id], limit: 5, minScore: 0.1).isEmpty)
    }

    @Test func aFailedMeaningSearchKeepsTheTranscriptMatches() async {
        let meeting = MeetingFixtures.transcribed("Standup", in: context)
        let search = makeSearch(FailingEmbedder())
        await run(search, "monday", over: [meeting], semantic: true)
        #expect(!search.isPending("monday"))
        #expect(search.visible([meeting], query: "monday", order: .dateNewest).count == 1)
    }

    @Test func aCancelledPassPublishesNothing() async {
        let meeting = MeetingFixtures.transcribed("Standup", in: context)
        let search = makeSearch()
        let task = Task { await run(search, "monday", over: [meeting]) }
        task.cancel()
        await task.value
        #expect(search.isPending("monday"))
    }

    @Test func textPastTheLimitIsReadAgainRatherThanMissed() async throws {
        let meetings = (0..<45).map { MeetingFixtures.transcribed("Meeting \($0)", lines: ["word\($0)x"], in: context) }
        let library = MeetingLibrarySearch(container: container, textLimit: 40)
        for index in [0, 21, 44] {
            #expect(try await library.transcriptMatches("word\(index)x") == [meetings[index].id])
        }
        #expect(try await library.transcriptMatches("").isEmpty)
        await library.release()
        #expect(try await library.transcriptMatches("WORD3X") == [meetings[3].id])
    }

    @Test func atMostAFewMeetingsNearTheBestAreKept() {
        func hit(_ meeting: UUID, _ score: Float) -> SemanticSearchService.Hit {
            .init(chunkID: UUID(), meetingID: meeting, recordingID: UUID(), text: "", start: 0, end: 1, speakerLabel: "", score: score)
        }
        let ids = (0..<8).map { _ in UUID() }
        #expect(MeetingsListSearch.closest([]).isEmpty)
        #expect(MeetingsListSearch.closest([hit(ids[0], 0.9), hit(ids[0], 0.89), hit(ids[1], 0.86), hit(ids[2], 0.5)]) == [ids[0], ids[1]])
        #expect(MeetingsListSearch.closest(ids.map { hit($0, 0.9) }).count == MeetingsListSearch.semanticResultLimit)
    }
}
