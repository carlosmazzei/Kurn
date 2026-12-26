import Foundation
import KurnCore
import Testing
@testable import KurnProviders

struct LiveSpeechSessionTests {
    private static func audio(seconds: Double, level: Int16 = 8_000) -> Data {
        var data = Data()
        for index in 0..<Int(seconds * 16_000) {
            withUnsafeBytes(of: (index.isMultiple(of: 2) ? level : -level).littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    @Test func commitsFallInAPauseOrAtTheLimit() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        for _ in 0..<15 { #expect(!session.append(Self.audio(seconds: 1)).commit) }
        #expect(session.append(Self.audio(seconds: 1, level: 200)).commit)
        #expect(!session.isSettled)
        for _ in 0..<44 { #expect(!session.append(Self.audio(seconds: 1)).commit) }
        #expect(session.append(Self.audio(seconds: 1)).commit)
    }

    @Test func textGrowsAcrossCommitsAndConfirmedAudioIsReleased() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        _ = session.append(Self.audio(seconds: 45))
        #expect(session.receive(.partial("Good")) == "Good")
        #expect(session.receive(.committed("Good morning.")) == "Good morning.")
        #expect(session.isSettled)
        #expect(session.heldDuration == 0)
        #expect(session.receive(.partial("Next")) == "Good morning. Next")
        #expect(session.receive(.started) == nil)
    }

    @Test func aNewConnectionHearsOnlyUnconfirmedAudioAgain() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        _ = session.append(Self.audio(seconds: 45))
        _ = session.receive(.committed("One."))
        _ = session.append(Self.audio(seconds: 45))
        _ = session.append(Self.audio(seconds: 1))
        _ = session.receive(.partial("Two is long"))

        let messages = session.replay()

        #expect(messages.reduce(0) { $0 + $1.duration } == 46)
        #expect(messages.filter(\.commit).count == 1)
        #expect(messages.allSatisfy { $0.duration <= 0.5 })
        #expect(session.text == "One.")
        #expect(session.receive(.partial("Two")) == nil)
        #expect(session.receive(.committed("Two is longer.")) == "One. Two is longer.")
        #expect(session.heldDuration == 1)
    }

    @Test func closingCommitsWhatIsLeftWithEnoughAudio() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        #expect(session.close() == nil)
        _ = session.append(Self.audio(seconds: 0.1))
        let closing = session.close()
        #expect(closing?.commit == true)
        #expect(closing?.duration == 0.5)
        #expect(!session.isSettled)
        _ = session.receive(.committed("Bye."))
        #expect(session.isSettled)
        #expect(session.close() == nil)
    }

    @Test func aCommitTheServerMadeItselfSettlesTheOpenAudio() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        _ = session.append(Self.audio(seconds: 2))
        #expect(session.receive(.committed("Hi.")) == "Hi.")
        #expect(session.heldDuration == 0)
    }

    @Test func unspacedLanguagesAreJoinedWithoutSpaces() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        _ = session.receive(.committed("今日は。"))
        #expect(session.receive(.committed("予算です。")) == "今日は。予算です。")
        #expect(session.receive(.committed(" ")) == "今日は。予算です。")
    }

    @Test func textThatArrivesInPiecesIsPutTogether() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        #expect(session.receive(.addition("Good")) == "Good")
        #expect(session.receive(.addition(" morning")) == "Good morning")
        #expect(session.receive(.committed("Good morning.")) == "Good morning.")
        #expect(session.receive(.addition("Next")) == "Good morning. Next")
    }

    @Test func aProviderSetsItsOwnRateAndLimits() {
        var limits = LiveSpeechLimits()
        limits.maximumSegment = 2
        limits.closingSilence = 1
        var session = LiveSpeechSession(sampleRate: 8_000, limits: limits)
        #expect(session.append(Self.audio(seconds: 1)).duration == 2)
        #expect(session.isSettled == false)
        _ = session.append(Self.audio(seconds: 0.25))
        #expect(session.close()?.audio.count == 16_000)
    }

    @Test func answersOutOfOrderKeepTheSpokenOrder() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        _ = session.append(Self.audio(seconds: 45))
        #expect(session.receive(.opened(item: "a")) == nil)
        _ = session.append(Self.audio(seconds: 45))
        #expect(session.receive(.addition("Two", item: "b")) == "Two")
        #expect(session.receive(.committed("Two.", item: "b")) == "Two.")
        // Nothing is released while the first commit is unanswered.
        #expect(session.heldDuration == 90)
        #expect(session.receive(.addition("One", item: "a")) == "One Two.")
        #expect(session.receive(.committed("One.", item: "a")) == "One. Two.")
        #expect(session.heldDuration == 0)
        #expect(session.isSettled)
        #expect(session.receive(.addition("late", item: "a")) == nil)
        #expect(session.text == "One. Two.")
    }

    @Test func theNextItemsTextSurvivesTheAnswerToTheOneBefore() {
        var session = LiveSpeechSession(sampleRate: 16_000)
        _ = session.append(Self.audio(seconds: 45))
        _ = session.receive(.addition("One", item: "a"))
        _ = session.receive(.addition("Two", item: "b"))
        #expect(session.receive(.committed("One.", item: "a")) == "One. Two")
    }
}
