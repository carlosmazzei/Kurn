//
//  ModelDownloadConsent.swift
//  Kurn
//
//  Single place that downloads FluidAudio's CoreML models after the user
//  consents in Settings. Each `ModelSet` case only triggers its own model
//  family's download — enabling live transcription never fetches the
//  diarization models, and vice versa.
//

import Foundation
import KurnCore

enum ModelDownloadPhase: String, Sendable {
    case preparing
    case downloading
    case compiling
}

struct ModelDownloadStatus: Sendable, Equatable {
    var fractionCompleted: Double
    var phase: ModelDownloadPhase

    /// One step of a download that owns only `lowerBound...upperBound` of the
    /// overall bar (live transcription warms two models, each half of it).
    /// The reported fraction is clamped first, so a library overshooting 1
    /// or reporting a negative value can never move the bar backwards or
    /// past its slice.
    static func scaled(
        _ fraction: Double,
        from lowerBound: Double,
        to upperBound: Double,
        phase: ModelDownloadPhase
    ) -> ModelDownloadStatus {
        let clamped = min(1, max(0, fraction))
        return ModelDownloadStatus(
            fractionCompleted: lowerBound + clamped * (upperBound - lowerBound),
            phase: phase
        )
    }
}

struct ModelDownloadConsent {
    static func validateNetworkIfDownloadNeeded(
        for sets: [ModelSet],
        policy: LargeTransferPolicy,
        network: some NetworkPathSnapshotProviding = NetworkPathObserver.shared,
        isInstalled: @escaping @Sendable (ModelSet) -> Bool = { $0.isInstalled }
    ) throws {
        if sets.contains(where: { !isInstalled($0) }) {
            try policy.validate(network.snapshot)
        }
    }

    /// Fetches, verifies and loads one set. Production is `fetchModels`; tests
    /// inject a script.
    typealias Fetch = @Sendable (
        ModelSet,
        LargeTransferPolicy,
        NetworkPathSnapshot,
        @escaping @Sendable (ModelDownloadStatus) -> Void
    ) async throws -> Void

    /// Free space is required only before anything is fetched: the download
    /// uses that space, so asking again afterwards would report a model that is
    /// already installed as a failure and never apply its consent.
    static func download(
        _ set: ModelSet,
        policy: LargeTransferPolicy = .wifiOnly,
        network: some NetworkPathSnapshotProviding = NetworkPathObserver.shared,
        isInstalled: @escaping @Sendable (ModelSet) -> Bool = { $0.isInstalled },
        requireHeadroom: @Sendable (Int64) async throws -> Void = {
            try await ResourceGuard.requireModelDownloadHeadroom($0)
        },
        fetch: Fetch = { try await fetchModels($0, policy: $1, snapshot: $2, onProgress: $3) },
        onProgress: @escaping @Sendable (ModelDownloadStatus) -> Void = { _ in }
    ) async throws {
        try policy.validate(network.snapshot)
        try await requireHeadroom(set.requiredFreeBytes)
        try await fetch(set, policy, network.snapshot, onProgress)
        try Task.checkCancellation()
    }

    static func fetchModels(
        _ set: ModelSet,
        policy: LargeTransferPolicy,
        snapshot: NetworkPathSnapshot,
        onProgress: @escaping @Sendable (ModelDownloadStatus) -> Void
    ) async throws {
        // Handled before the FluidAudio branch below: whisper.cpp brings its own
        // downloader, so this set must work in a build without FluidAudio linked.
        if case .whisperCppASR(let model) = set {
            try await WhisperCppModelDownloader.download(
                model,
                policy: policy,
                onProgress: onProgress
            )
            return
        }
        // Same reasoning as `.whisperCppASR` above: sherpa-onnx brings its own
        // downloader, unrelated to FluidAudio, so this set must also work in a
        // build without FluidAudio linked.
        if case .sherpaOnnxDiarization = set {
            try await SherpaOnnxModelDownloader.download(
                policy: policy,
                onProgress: onProgress
            )
            return
        }
        if set.isFluidAudioVariant {
            do {
                try await withResourceReservation(.modelLoading) {
                    try await downloadFluidAudioVariant(set, onProgress: onProgress)
                }
            } catch {
                if error is CancellationError { throw error }
                throw downloadFailure(for: error, policy: policy, snapshot: snapshot)
            }
            return
        }
        #if canImport(FluidAudio)
        try await downloadFluidAudioModels(set, policy: policy, snapshot: snapshot, onProgress: onProgress)
        #else
        throw AppError.modelDownloadRequired(
            NSLocalizedString("settings.fluid_audio.package_missing", comment: "FluidAudio package missing")
        )
        #endif
    }

    /// What a failed FluidAudio download surfaces as: an `AppError` unchanged;
    /// a URL failure the transfer policy explains as `.networkPolicyRestricted`
    /// rather than "offline"; a resource failure (disk full) as itself; and
    /// anything else as `.modelDownloadFailed`. Pure so it is tested without a
    /// real download.
    static func downloadFailure(
        for error: Error,
        policy: LargeTransferPolicy,
        snapshot: NetworkPathSnapshot
    ) -> AppError {
        if let appError = error as? AppError { return appError }
        if let restriction = LargeTransferPolicy.restrictionError(for: error, policy: policy, snapshot: snapshot) {
            return restriction
        }
        if let resource = ResourceGuard.appErrorIfResourceFailure(error) { return resource }
        if let urlError = error as? URLError { return .networkError(urlError) }
        return .modelDownloadFailed(error.localizedDescription)
    }
}
