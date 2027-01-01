//
//  PinnedModel+FluidAudio.swift
//  Kurn
//
//  The two pinned downloads: FluidAudio fetches the files, `PinnedModel.install`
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
        let directory = AsrModels.defaultCacheDirectory(for: .v3)
        try await parakeetV3.install(in: directory, download: {
            try await parakeetV3.fetch(.parakeetV3, variant: nil, into: directory, progressHandler: progressHandler)
        }, load: {
            _ = try AsrModels.loadLocal(from: directory, version: .v3)
        })
    }

    private func fetch(
        _ repo: Repo, variant: String?, into directory: URL, progressHandler: @escaping ProgressHandler
    ) async throws {
        ModelRegistry.revisionOverrides[repository] = revision
        let parent = directory.deletingLastPathComponent()
        // The library keeps the upper half of its bar for the load it would do itself.
        try await ModelHub.download(repo, to: parent, variant: variant, progressHandler: {
            progressHandler(DownloadProgress(fractionCompleted: min(1, $0.fractionCompleted * 2), phase: $0.phase))
        })
        progressHandler(DownloadProgress(fractionCompleted: 1, phase: .compiling(modelName: repository)))
    }
}
#endif
