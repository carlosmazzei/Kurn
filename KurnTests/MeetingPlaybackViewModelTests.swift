import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

/// Which file a meeting's player opens and when, without an audio session.
@MainActor
struct MeetingPlaybackViewModelTests {
    private final class TransportStub: RecordingTransport {
        var loadedFileName: String?
        var isPlayingEnhanced = false
        var failure: Error?
        private(set) var calls: [String] = []

        func load(fileName: String, title: String?, subtitle: String?, enhanced: Bool, activateTransport: Bool) async throws {
            calls.append("load \(title ?? "") enhanced=\(enhanced)")
            if let failure { throw failure }
            loadedFileName = fileName
            isPlayingEnhanced = enhanced
        }

        func reload(enhanced: Bool) async throws {
            calls.append("reload \(enhanced)")
            isPlayingEnhanced = enhanced
        }

        func play() { calls.append("play") }
        func togglePlayPause() { calls.append("toggle") }
        func seek(to time: TimeInterval) { calls.append("seek \(time)") }
    }

    private struct HeldRenderer: PlaybackEnhancementRendering {
        func render(fileName: String, onProgress: (@Sendable (Double) -> Void)?) async throws -> Int64 {
            try await Task.sleep(for: .seconds(3_600))
            return 1
        }
    }

    private struct InstantRenderer: PlaybackEnhancementRendering {
        func render(fileName: String, onProgress: (@Sendable (Double) -> Void)?) async throws -> Int64 { 1 }
    }

    private struct OpenFailure: Error {}

    private let container = TestModelContainer.make()
    private let transport = TransportStub()
    private let settings = MeetingFixtures.isolatedSettings()
    private var context: ModelContext { container.mainContext }

    private func makeRecording(captureState: RecordingCaptureState = .ready) throws -> Recording {
        let recording = Recording(fileName: "\(UUID().uuidString).m4a", duration: 60, captureState: captureState)
        context.insert(recording)
        try context.save()
        return recording
    }

    private func makePlayback() -> MeetingPlaybackViewModel { MeetingPlaybackViewModel(transport: transport) }

    private func makeEnhancement(_ renderer: any PlaybackEnhancementRendering = InstantRenderer()) -> PlaybackEnhancementViewModel {
        PlaybackEnhancementViewModel(modelContext: context, renderer: renderer)
    }

    @Test func theFirstTapLoadsAndPlaysAndTheNextOnePauses() async throws {
        let recording = try makeRecording()
        let (playback, enhancement) = (makePlayback(), makeEnhancement())
        settings.playbackEnhancementEnabled = true
        await playback.toggle(recording, title: "Standup", enhancement: enhancement, settings: settings)?.value
        #expect(transport.calls == ["load Standup enhanced=false", "play"], "no enhanced copy on disk: the original plays")
        #expect(playback.toggle(recording, title: "Standup", enhancement: enhancement, settings: settings) == nil)
        #expect(transport.calls.last == "toggle")
    }

    @Test func aRecordingStillBeingWrittenIsNotPlayed() throws {
        let recording = try makeRecording(captureState: .recording)
        let (playback, enhancement) = (makePlayback(), makeEnhancement())
        #expect(playback.toggle(recording, title: "", enhancement: enhancement, settings: settings) == nil)
        playback.toggleEnhancement(of: recording, enhancement: enhancement, settings: settings)
        #expect(!settings.playbackEnhancementEnabled)
        #expect(transport.calls.isEmpty)
    }

    @Test func aRecordingBeingEnhancedIsNotPlayed() async throws {
        let recording = try makeRecording()
        let (playback, enhancement) = (makePlayback(), makeEnhancement(HeldRenderer()))
        try await waitUntil { !RecordingCommandRouter.shared.hasActiveSession }
        enhancement.ensureEnhancedAudio(for: recording)
        defer { enhancement.cancel(recording) }
        #expect(playback.toggle(recording, title: "", enhancement: enhancement, settings: settings) == nil)
        #expect(playback.play(recording, from: 1, title: "", enhancement: enhancement, settings: settings) == nil)
    }

    @Test func playingFromATimeLoadsOnlyAnotherRecording() async throws {
        let recording = try makeRecording()
        let (playback, enhancement) = (makePlayback(), makeEnhancement())
        await playback.play(recording, from: 12, title: "Standup", enhancement: enhancement, settings: settings)?.value
        await playback.play(recording, from: 30, title: "Standup", enhancement: enhancement, settings: settings)?.value
        #expect(transport.calls == ["load Standup enhanced=false", "seek 12.0", "play", "seek 30.0", "play"])
    }

    @Test func aFileThatDoesNotOpenIsReported() async throws {
        let recording = try makeRecording()
        let (playback, enhancement) = (makePlayback(), makeEnhancement())
        transport.failure = AppError.audioError("gone")
        await playback.toggle(recording, title: "", enhancement: enhancement, settings: settings)?.value
        #expect(playback.error?.logCode == AppError.audioError("gone").logCode)
        #expect(!transport.calls.contains("play"))

        playback.error = nil
        transport.failure = OpenFailure()
        await playback.toggle(recording, title: "", enhancement: enhancement, settings: settings)?.value
        #expect(playback.error != nil)
    }

    @Test func enhancementIsRememberedAndSwitchesOnceTheCopyExists() async throws {
        let recording = try makeRecording()
        let (playback, enhancement) = (makePlayback(), makeEnhancement())
        // A copy is not made during a recording, and another suite may have one registered on the shared router.
        try await waitUntil { !RecordingCommandRouter.shared.hasActiveSession }
        playback.toggleEnhancement(of: recording, enhancement: enhancement, settings: settings)
        #expect(settings.playbackEnhancementEnabled)
        try await waitUntil { transport.calls == ["reload true"] }

        playback.toggleEnhancement(of: recording, enhancement: enhancement, settings: settings)
        #expect(!settings.playbackEnhancementEnabled)
        try await waitUntil { transport.calls == ["reload true", "reload false"] }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }
}
