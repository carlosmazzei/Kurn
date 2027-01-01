import Foundation
import KurnCore

#if canImport(FluidAudio)
import FluidAudio

extension FluidAudioASRModelRuntime {
    static func download(
        _ model: FluidAudioASRModel,
        onProgress: @escaping @Sendable (ModelDownloadStatus) -> Void
    ) async throws {
        onProgress(ModelDownloadStatus(fractionCompleted: 0, phase: .preparing))
        try await PinnedModel.download(model, progressHandler: progressHandler(onProgress))
        onProgress(ModelDownloadStatus(fractionCompleted: 1, phase: .compiling))
    }

    static func downloadUnifiedStreaming(
        onProgress: @escaping @Sendable (ModelDownloadStatus) -> Void
    ) async throws {
        onProgress(ModelDownloadStatus(fractionCompleted: 0, phase: .preparing))
        try await PinnedModel.downloadUnifiedStreaming(progressHandler: progressHandler(onProgress))
        onProgress(ModelDownloadStatus(fractionCompleted: 1, phase: .compiling))
    }

    static func progressHandler(
        _ onProgress: @escaping @Sendable (ModelDownloadStatus) -> Void
    ) -> ProgressHandler {
        { onProgress(downloadStatus(for: $0)) }
    }
}
#endif
