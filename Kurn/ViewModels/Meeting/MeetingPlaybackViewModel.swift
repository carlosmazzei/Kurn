import Foundation
import KurnCore
import Observation

/// What a meeting's screen asks of its player, so the rules below are tested without opening an audio session.
@MainActor
protocol RecordingTransport: AnyObject {
    var loadedFileName: String? { get }
    var isPlayingEnhanced: Bool { get }
    func load(fileName: String, title: String?, subtitle: String?, enhanced: Bool, activateTransport: Bool) async throws
    func reload(enhanced: Bool) async throws
    func play()
    func togglePlayPause()
    func seek(to time: TimeInterval)
}

extension AudioPlayerService: RecordingTransport {}

/// Playing the recordings of one meeting: which file to open, whether the enhanced copy is used, and what went wrong.
@MainActor
@Observable
final class MeetingPlaybackViewModel {
    /// What the player card and the transcript's playhead read.
    let player: AudioPlayerService
    var error: AppError?

    @ObservationIgnored private let transport: any RecordingTransport

    init(player: AudioPlayerService = AudioPlayerService(), transport: (any RecordingTransport)? = nil) {
        self.player = player
        self.transport = transport ?? player
    }

    /// Plays `recording`, or pauses and resumes it when it is the one loaded.
    @discardableResult
    func toggle(
        _ recording: Recording, title: String, enhancement: PlaybackEnhancementViewModel, settings: AppSettings
    ) -> Task<Void, Never>? {
        // A file being rendered is not opened for playing. The shared coordinator keeps this true after the screen is
        // left and opened again.
        guard recording.isReadyForConsumption, !enhancement.isEnhancing(recording) else { return nil }
        if transport.loadedFileName == recording.fileName {
            transport.togglePlayPause()
            return nil
        }
        let enhanced = usesEnhancedCopy(of: recording, enhancement: enhancement, settings: settings)
        return perform { [transport] in
            try await Self.load(recording, title: title, enhanced: enhanced, into: transport)
            transport.play()
        }
    }

    /// Plays `recording` from `time`, loading it first when another one is loaded.
    @discardableResult
    func play(
        _ recording: Recording, from time: TimeInterval, title: String,
        enhancement: PlaybackEnhancementViewModel, settings: AppSettings
    ) -> Task<Void, Never>? {
        guard !enhancement.isEnhancing(recording) else { return nil }
        let enhanced = usesEnhancedCopy(of: recording, enhancement: enhancement, settings: settings)
        return perform { [transport] in
            if transport.loadedFileName != recording.fileName {
                try await Self.load(recording, title: title, enhanced: enhanced, into: transport)
            }
            transport.seek(to: time)
            transport.play()
        }
    }

    /// Switches the recording being played between the original and the enhanced copy, rendering the copy the first
    /// time. The preference is written too, so the choice holds for the next recording.
    func toggleEnhancement(of recording: Recording, enhancement: PlaybackEnhancementViewModel, settings: AppSettings) {
        guard recording.isReadyForConsumption else { return }
        let enhanced = !transport.isPlayingEnhanced
        settings.playbackEnhancementEnabled = enhanced
        guard enhanced else {
            reload(enhanced: false)
            return
        }
        enhancement.ensureEnhancedAudio(for: recording) { [weak self] in self?.reload(enhanced: true) }
    }

    /// Only when the person asked for it and a copy made by the current tuning is on disk; the original plays otherwise.
    private func usesEnhancedCopy(
        of recording: Recording, enhancement: PlaybackEnhancementViewModel, settings: AppSettings
    ) -> Bool {
        settings.playbackEnhancementEnabled && enhancement.hasEnhancedAudio(recording)
    }

    private func reload(enhanced: Bool) {
        perform { [transport] in try await transport.reload(enhanced: enhanced) }
    }

    private static func load(
        _ recording: Recording, title: String, enhanced: Bool, into transport: any RecordingTransport
    ) async throws {
        try await transport.load(
            fileName: recording.fileName,
            title: title,
            subtitle: recording.recordedAt.formatted(date: .abbreviated, time: .shortened),
            enhanced: enhanced,
            activateTransport: true
        )
    }

    @discardableResult
    private func perform(_ work: @escaping @MainActor () async throws -> Void) -> Task<Void, Never> {
        Task {
            do {
                try await work()
            } catch let failure as AppError {
                error = failure
            } catch let failure {
                error = .audioError(failure.localizedDescription)
            }
        }
    }
}
