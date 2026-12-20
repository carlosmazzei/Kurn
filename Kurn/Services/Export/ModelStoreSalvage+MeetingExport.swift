//
//  ModelStoreSalvage+MeetingExport.swift
//  Kurn
//
//  The salvage the app runs: Persistence/ owns opening the copied store,
//  Services/ owns how a meeting reads as Markdown, so the two meet here.
//

import Foundation

extension ModelStoreSalvage {
    /// Salvage with each recovered meeting rendered as the meeting export's
    /// Markdown, latest summary included.
    static func attempt(
        appSupportDirectory: URL,
        fileManager: FileManager = .default
    ) -> (result: ModelStoreSalvageResult, exportMarkdown: String?) {
        attempt(appSupportDirectory: appSupportDirectory, fileManager: fileManager) { meeting in
            MeetingExport.markdown(for: meeting, summary: meeting.latestSummary)
        }
    }
}
