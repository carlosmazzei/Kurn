//
//  FluidAudioLiveTranscriber.swift
//  Kurn
//
//  FluidAudio's streaming engines as a `LiveTranscriber`. The model is the one
//  chosen; under "automatic" it follows the meeting language.
//

import KurnCore

extension MeetingLanguage {
    /// English uses the lighter English-only Parakeet EOU streaming model;
    /// everything else — including auto-detect, so a Portuguese speaker who
    /// leaves the meeting on "Auto" still gets sensible output — uses the
    /// multilingual streaming model via `FluidAudioMultilingualStreamingManager`.
    var usesEnglishOnlyStreamingModel: Bool {
        self == .english
    }
}

#if canImport(FluidAudio)
import AVFoundation
import FluidAudio

actor FluidAudioLiveTranscriber: LiveTranscriber {
    private let engine: any StreamingAsrManager

    /// `engine` has its models loaded.
    init(engine: any StreamingAsrManager) {
        self.engine = engine
    }

    /// Local files only: a missing model is an error the recorder shows, never a
    /// download.
    static func load(
        _ model: FluidAudioLiveModel,
        language: MeetingLanguage,
        isUnifiedInstalled: @Sendable () -> Bool = { FluidAudioASRModelRuntime.isUnifiedStreamingInstalled }
    ) async throws -> FluidAudioLiveTranscriber {
        guard model == .nemotronUnified else {
            return FluidAudioLiveTranscriber(engine: try await FluidAudioAutomaticStreamingRuntime.load(language: language))
        }
        guard model.supports(language), isUnifiedInstalled() else {
            throw AppError.modelDownloadRequired(model.displayName)
        }
        let unified = FluidAudioUnifiedStreamingManager(language: language)
        try await unified.loadModels()
        return FluidAudioLiveTranscriber(engine: unified)
    }

    func onText(_ handler: @escaping @Sendable (String) -> Void) async {
        await engine.setPartialTranscriptCallback(handler)
    }

    func transcribe(_ buffer: sending AVAudioPCMBuffer) async throws {
        try await engine.appendAudio(buffer)
        try await engine.processBufferedAudio()
    }

    func finish() async throws -> String {
        do {
            let text = try await engine.finish()
            await engine.cleanup()
            return text
        } catch {
            await engine.cleanup()
            throw error
        }
    }

    /// The engines settle their decoder in `finish`, so it runs even when the
    /// text is not wanted.
    func discard() async {
        do {
            _ = try await finish()
        } catch {
            AppLog.transcription.atError.error("FluidAudioLiveTranscriber: finish failed code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
        }
    }
}
#endif
