//
//  RecordingStatusLine.swift
//  KurnCore
//
//  OF2.4: the one status a recording row shows for its transcription, decided
//  outside the view. A failure names its reason and the next step, a resume in
//  progress says which attempt it is, and a transcript that finished with
//  fallbacks says so on the row and not only in the transcript banner.
//

import Foundation

public enum RecordingStatusLine: Equatable, Sendable {
    /// Nothing to say: not transcribed yet, running, or finished clean.
    case none
    /// Waiting to resume; `attempt` is the one that will run next (1-based).
    case queued(attempt: Int, of: Int)
    /// Gave up, or failed outright. The action is present only while the error
    /// is still in memory; the code also survives a relaunch, read back from the
    /// reliability store.
    case failed(code: String?, action: AppErrorRecoveryAction?)
    /// Finished, with this many stages that fell back or degraded.
    case completedWithWarnings(count: Int)

    public static func decide(
        status: TranscriptionStatus,
        automaticResumeAttempts: Int,
        maximumAttempts: Int,
        error: AppError?,
        persistedFailureCode: String? = nil,
        warningCount: Int
    ) -> RecordingStatusLine {
        switch status {
        case .pending:
            let next = min(max(automaticResumeAttempts, 0) + 1, max(maximumAttempts, 1))
            // A first, untouched wait is not a retry.
            return automaticResumeAttempts > 0 ? .queued(attempt: next, of: max(maximumAttempts, 1)) : .none
        case .failed:
            return .failed(code: error?.logCode ?? persistedFailureCode, action: error?.recoveryAction)
        case .done:
            return warningCount > 0 ? .completedWithWarnings(count: warningCount) : .none
        case .none, .inProgress:
            return .none
        }
    }
}
