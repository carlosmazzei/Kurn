import Foundation

/// Why the recording sink stopped writing. Raised by `RecordingSink`
/// (Services/) and stored as a `CaptureRecoveryReason`, so it lives with the
/// capture state it maps to.
enum AudioSinkFailure: String, Equatable, Error, Sendable {
    case conversion = "conversion_failed"
    case write = "write_failed"
    case finalDrain = "final_drain_failed"
    case stalled = "frame_progress_stalled"
}

enum RecordingCaptureState: String, Codable, Sendable {
    case preparing
    case recording
    case finalizing
    case ready
    case recoveryNeeded
}

enum CaptureRecoveryReason: String, Codable, Sendable {
    case interruptedBeforeStart
    case interruptedDuringCapture
    case interruptedDuringFinalization
    case conversionFailed
    case writeFailed
    case finalDrainFailed
    case frameProgressStalled
    case fileMissing
    case emptyFile
    case unreadableFile
    case invalidDuration
    case protectionFailed

    init(_ failure: AudioSinkFailure) {
        switch failure {
        case .conversion: self = .conversionFailed
        case .write: self = .writeFailed
        case .finalDrain: self = .finalDrainFailed
        case .stalled: self = .frameProgressStalled
        }
    }
}

extension CaptureRecoveryReason {
    /// Localization key for the message shown when a recording ends needing
    /// recovery. Only failures that can come from a full or failing disk talk
    /// about space; the rest say the audio was kept and where to recover it.
    var partialSavedMessageKey: String {
        switch self {
        case .writeFailed, .finalDrainFailed, .frameProgressStalled, .conversionFailed:
            "recorder.partial_saved"
        case .interruptedBeforeStart, .interruptedDuringCapture, .interruptedDuringFinalization,
             .fileMissing, .emptyFile, .unreadableFile, .invalidDuration, .protectionFailed:
            "recorder.partial_saved.recoverable"
        }
    }
}
