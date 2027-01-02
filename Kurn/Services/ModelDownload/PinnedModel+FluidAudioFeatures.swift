//
//  PinnedModel+FluidAudioFeatures.swift
//  Kurn
//
//  The pinned downloads of the models around the transcript: Nemotron 3
//  diarization, the automatic live preview and Silero. Only an adapter, like
//  `PinnedModel+FluidAudio.swift`.
//

import Foundation
import KurnCore

#if canImport(FluidAudio)
import FluidAudio

extension PinnedModel {
    static func downloadNemotron3(progressHandler: @escaping ProgressHandler) async throws {
        let directory = FluidAudioDiarizationModelRuntime.nemotronDirectory
        let silence = ModelNames.Nemotron3.silenceEmbeddingFile
        try await nemotron3.install(in: directory, download: {
            nemotron3.useRevision()
            // First, because a change of revision here clears the whole folder.
            try await ModelHub.download(
                .nemotron3Diarization, subdirectory: "", to: directory, shouldSkip: { $0 != silence })
            try await ModelHub.download(
                .nemotron3Diarization, subdirectory: FluidAudioDiarizationModelRuntime.nemotronBundle,
                to: directory, progressHandler: progressHandler)
        }, load: {
            _ = try await FluidAudioDiarizationModelRuntime.loadNemotronLocal()
            // What `FluidAudioDiarizationModelRuntime.isInstalled` reads.
            try Data((ModelNames.Nemotron3.weightsVersion + "\n").utf8).write(
                to: directory.appendingPathComponent(ModelNames.Nemotron3.weightsVersionFile), options: .atomic)
        })
    }

    static func downloadLiveEnglish(progressHandler: @escaping ProgressHandler) async throws {
        let directory = FluidAudioAutomaticStreamingRuntime.englishDirectory
        try await liveEnglish.install(in: directory, download: {
            try await liveEnglish.fetch(.parakeetEou160, variant: nil, into: directory, progressHandler: progressHandler)
        }, load: {
            let manager = try await FluidAudioAutomaticStreamingRuntime.loadLocal(.english, language: .english)
            await manager.cleanup()
        })
    }

    static func downloadLiveMultilingual(progressHandler: @escaping ProgressHandler) async throws {
        let directory = FluidAudioAutomaticStreamingRuntime.multilingualDirectory()
        try await liveMultilingual.install(in: directory, download: {
            try liveMultilingual.removeIndexIfIncomplete(
                ModelNames.NemotronMultilingualStreaming.metadata, in: directory)
            liveMultilingual.useRevision()
            // Twice: the first can clear a folder of another revision after deciding that its encoder is there.
            // With every file in place the second fetches nothing.
            for _ in 0..<2 {
                _ = try await StreamingNemotronMultilingualAsrManager.downloadVariant(
                    languageCode: "auto", progressHandler: progressHandler)
            }
        }, load: {
            let manager = try await FluidAudioAutomaticStreamingRuntime.loadLocal(.multilingual, language: .autoDetect)
            await manager.cleanup()
        })
    }

    static func downloadSilero(progressHandler: @escaping ProgressHandler) async throws {
        let directory = FluidAudioVAD.modelDirectory
        try await silero.install(in: directory, download: {
            try await silero.fetch(.vad, variant: nil, into: directory, progressHandler: progressHandler)
        }, load: {
            _ = try FluidAudioVAD.loadLocal()
        })
    }
}
#endif
