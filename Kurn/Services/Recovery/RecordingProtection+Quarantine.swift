//
//  RecordingProtection+Quarantine.swift
//  Kurn
//
//  The legacy-recording migration the app runs: Infrastructure/ owns moving
//  and protecting the files, Services/ owns quarantine, so the two meet here.
//

import Foundation

extension RecordingProtection {
    /// `migrateLegacyRecordings` with a name collision quarantined as
    /// `.legacyCollision`.
    static func migrateLegacyRecordings(documentsURL: URL, recordingsURL: URL) {
        migrateLegacyRecordings(documentsURL: documentsURL, recordingsURL: recordingsURL) { legacy in
            _ = RecordingQuarantine.quarantine(fileAt: legacy, reason: .legacyCollision)
        }
    }
}
