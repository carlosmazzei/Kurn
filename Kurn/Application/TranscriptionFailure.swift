//
//  TranscriptionFailure.swift
//  Kurn
//
//  How a failed transcription run is classified, split out of
//  `TranscriptionCoordinator`: whether the failure pauses the recording for a
//  later resume or fails it, and the failure category its log line names.
//

import Foundation
import KurnCore

enum TranscriptionFailure {
    /// Whether an `AppError` should pause transcription (→ `.pending`) rather
    /// than fail it. Only explicit task cancellation is resumable; a timeout can
    /// mean the provider processed a paid request whose response was lost.
    static func isResumableCancellation(_ error: AppError) -> Bool {
        if case .networkError(let urlError) = error {
            return urlError.code == .cancelled
        }
        return false
    }

    /// A concise, log-friendly description of the failure category so logs and
    /// bug reports can distinguish missing keys, API errors, network issues, etc.
    static func logContext(for error: AppError) -> String {
        switch error {
        case .noAPIKey(let provider):
            return "missing API key for \(provider)"
        case .apiError(let status, let message):
            return "provider API error \(status): \(message)"
        case .networkError(let urlError):
            return "network error \(urlError.code.rawValue): \(urlError.localizedDescription)"
        case .transcriptionFailed(let detail):
            return "transcription engine failed: \(detail)"
        case .audioError(let detail):
            return "audio error: \(detail)"
        case .decodingError(let detail):
            return "decoding error: \(detail)"
        case .resourceUnavailable(let detail):
            return "resource unavailable: \(detail)"
        case .transcriptIntegrityFailed(let reason):
            return "integrity gate rejected output: \(reason)"
        default:
            return error.errorDescription ?? "unknown"
        }
    }
}
