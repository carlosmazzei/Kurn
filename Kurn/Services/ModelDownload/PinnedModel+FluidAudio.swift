//
//  PinnedModel+FluidAudio.swift
//  Kurn
//
//  The pinned downloads: FluidAudio fetches the files, `PinnedModel.install`
//  checks them, and the app's own local loaders open them. Only an adapter: it
//  needs a real download and the Neural Engine.
//

import Foundation
import KurnCore

#if canImport(FluidAudio)
import FluidAudio

extension PinnedModel {
    static func downloadPyannote(progressHandler: @escaping ProgressHandler) async throws {
        let directory = FluidAudioDiarizationModelRuntime.pyannoteDirectory
        try await pyannote.install(in: directory, download: {
            try await pyannote.fetch(.diarizer, variant: "offline", into: directory, progressHandler: progressHandler)
        }, load: {
            _ = try await FluidAudioDiarizationModelRuntime.loadPyannoteLocal()
        })
    }

    static func downloadParakeetV3(progressHandler: @escaping ProgressHandler) async throws {
        try await parakeetV3.downloadTDT(.parakeetV3, version: .v3, progressHandler: progressHandler)
    }

    static func download(_ model: FluidAudioASRModel, progressHandler: @escaping ProgressHandler) async throws {
        switch model {
        case .parakeetV3: try await downloadParakeetV3(progressHandler: progressHandler)
        case .bark3: try await bark3.downloadTDT(.bark3, version: .bark3, progressHandler: progressHandler)
        case .bark3Clean: try await bark3Clean.downloadTDT(.bark3Clean, version: .bark3Clean, progressHandler: progressHandler)
        case .phonon2: try await phonon2.downloadTDT(.phonon2, version: .phonon2, progressHandler: progressHandler)
        case .nemotronUnified: try await downloadUnifiedBatch(progressHandler: progressHandler)
        case .nemotronTranscribeLite: try await downloadTranscribeLite(progressHandler: progressHandler)
        }
    }

    static func downloadUnifiedStreaming(progressHandler: @escaping ProgressHandler) async throws {
        let directory = FluidAudioASRModelRuntime.unifiedDirectory
        let encoder = Set(FluidAudioASRModelRuntime.unifiedStreamingFiles)
        try await unifiedStreaming.install(in: directory, download: {
            try await unifiedStreaming.fetch(
                .nemotronUnified, variant: "fp16", adding: encoder, into: directory, progressHandler: progressHandler)
        }, load: {
            let manager = StreamingUnifiedAsrManager(
                config: FluidAudioASRModelRuntime.unifiedConfig(.auto),
                encoderPrecision: FluidAudioASRModelRuntime.unifiedPrecision)
            do {
                try await manager.loadModels(from: directory)
            } catch {
                await manager.cleanup()
                throw error
            }
            await manager.cleanup()
        })
    }

    private static func downloadUnifiedBatch(progressHandler: @escaping ProgressHandler) async throws {
        let directory = FluidAudioASRModelRuntime.unifiedDirectory
        try await unifiedBatch.install(in: directory, download: {
            try await unifiedBatch.fetch(
                .nemotronUnified, variant: "offline-fp16", into: directory, progressHandler: progressHandler)
        }, load: {
            let manager = UnifiedAsrManager(
                config: FluidAudioASRModelRuntime.unifiedConfig(.auto),
                encoderPrecision: FluidAudioASRModelRuntime.unifiedPrecision)
            do {
                try await manager.loadModels(from: directory)
            } catch {
                await manager.cleanup()
                throw error
            }
            await manager.cleanup()
        })
    }

    private static func downloadTranscribeLite(progressHandler: @escaping ProgressHandler) async throws {
        let directory = FluidAudioASRModelRuntime.transcribeLiteDirectory
        try await transcribeLite.install(in: directory, download: {
            try await transcribeLite.fetch(
                .nemotron35TranscribeLite, variant: nil, into: directory, progressHandler: progressHandler)
        }, load: {
            _ = try NemotronTranscribeLiteModels.load(
                from: directory, computeUnits: FluidAudioASRModelRuntime.transcribeLiteComputeUnits)
        })
    }

    /// The folder the library appends `folderName` to, which for Unified is two folders deep.
    static func modelsRoot(of repo: Repo, at directory: URL) -> URL {
        repo.folderName.split(separator: "/").reduce(directory) { url, _ in url.deletingLastPathComponent() }
    }

    private func downloadTDT(
        _ repo: Repo, version: AsrModelVersion, progressHandler: @escaping ProgressHandler
    ) async throws {
        let directory = AsrModels.defaultCacheDirectory(for: version)
        try await install(in: directory, download: {
            try await fetch(repo, variant: nil, into: directory, progressHandler: progressHandler)
        }, load: {
            _ = try AsrModels.loadLocal(from: directory, version: version)
        })
    }

    private func fetch(
        _ repo: Repo, variant: String?, adding files: Set<String> = [], into directory: URL,
        progressHandler: @escaping ProgressHandler
    ) async throws {
        ModelRegistry.revisionOverrides[repository] = revision
        let parent = Self.modelsRoot(of: repo, at: directory)
        // The library keeps the upper half of its bar for the load it would do itself.
        try await ModelHub.download(repo, to: parent, variant: variant, additionalModelNames: files, progressHandler: {
            progressHandler(DownloadProgress(fractionCompleted: min(1, $0.fractionCompleted * 2), phase: $0.phase))
        })
        progressHandler(DownloadProgress(fractionCompleted: 1, phase: .compiling(modelName: repository)))
    }
}
#endif
