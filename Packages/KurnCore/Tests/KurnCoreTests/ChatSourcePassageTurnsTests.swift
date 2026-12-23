import Foundation
import KurnCore
import Testing

struct ChatSourcePassageTurnsTests {
    private let meeting = UUID()

    private func said(_ time: Double, _ speaker: String, _ text: String, in other: UUID? = nil) -> ChatSourcePassage {
        ChatSourcePassage(meetingID: other ?? meeting, timestamp: time, speaker: speaker, text: text)
    }

    private var transcript: [ChatSourcePassage] {
        [said(30, "Ana", "The other one worked."), said(39, "Bo", " The board is a hazard, I'll replace it. "), said(41, "Bo", "  "),
         said(45, "Cy", "I take back what I said."), said(50, "Ana", "Next.")]
    }

    @Test func aPassageOfSeveralSpeakersIsReadBackTurnByTurn() {
        let passage = said(30, "Ana", "The other one worked. The board is a hazard, I'll replace it. I take back what I said.")
        #expect(passage.attributingTurns(from: transcript).turns == [
            .init(timestamp: 30, speaker: "Ana", text: "The other one worked."),
            .init(timestamp: 39, speaker: "Bo", text: "The board is a hazard, I'll replace it."),
            .init(timestamp: 45, speaker: "Cy", text: "I take back what I said.")
        ])
    }

    @Test func thePassagesTheAppCutsAreAllReadBack() {
        let segments = (0..<60).map {
            TranscriptSegment(speakerLabel: "S\($0 % 3)", startTime: Double($0) * 4 + 0.13, endTime: Double($0) * 4 + 3,
                              text: "Sentence \($0) with a few more words in it.")
        }
        let spoken = segments.map { said(120 + $0.startTime, $0.speakerLabel, $0.text) }
        let chunks = TranscriptChunker.chunk([.init(recordingID: UUID(), offset: 120, segments: segments)])
        let read = chunks.map { said($0.startTime, $0.speakerLabel, $0.text).attributingTurns(from: spoken).turns }
        #expect(chunks.count > 5 && read.flatMap { $0 }.map(\.speaker) == segments.map(\.speakerLabel))
    }

    @Test func anythingThatDoesNotMatchTheTranscriptIsLeftAsItIs() {
        let edited = said(30, "Ana", "The other one worked. Somebody else's words.")
        #expect(edited.attributingTurns(from: transcript) == edited)
        let moved = said(31, "Ana", "The other one worked.")
        #expect(moved.attributingTurns(from: transcript).turns.isEmpty)
        let cut = said(50, "Ana", "Next. And more")
        #expect(cut.attributingTurns(from: transcript).turns.isEmpty)
        let elsewhere = said(30, "Ana", "The other one worked.", in: UUID())
        #expect(elsewhere.attributingTurns(from: transcript).turns.isEmpty)
    }

    @Test func turnsAreNotPartOfTheEncodedPassage() throws {
        let plain = said(30, "Ana", "The other one worked.")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(plain.attributingTurns(from: transcript)) == encoder.encode(plain))
    }
}
