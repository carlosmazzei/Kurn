//
//  RecordingLauncher+MeetingLibrary.swift
//  Kurn
//
//  How `RecordingLauncher` (Services/) creates the meeting a Siri, Shortcuts or
//  Control Center request records into: through `MeetingLibrary`, the one owner
//  of library mutations. Lives in Application/ so the launcher itself names no
//  type of a layer above it (`lower-layer-dependency`).
//

import KurnCore
import SwiftData

extension RecordingLauncher {
    /// Creates each requested meeting with `MeetingLibrary` in `modelContext`,
    /// in the language `settings` names when the request arrives.
    func configure(modelContext: ModelContext, settings: AppSettings) {
        configure { () throws(AppError) -> Meeting in
            try MeetingLibrary(context: modelContext)
                .createMeeting(title: "", language: settings.defaultLanguage)
        }
    }
}
