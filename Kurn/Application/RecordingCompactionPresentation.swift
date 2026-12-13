//
//  RecordingCompactionPresentation.swift
//  Kurn
//
//  OF2.6: the words and icon of the "Compact recordings" result dialog,
//  decided from a `RecordingCompactionResult` so a stop or a failure part-way
//  no longer reads as a success. Outside `Views/` so the coverage gate sees it.
//

import Foundation
import KurnCore

struct RecordingCompactionPresentation: Equatable {
    let icon: String
    let isWarning: Bool
    let title: String
    let message: String

    static let empty = RecordingCompactionPresentation(icon: "checkmark.circle.fill", isWarning: false, title: "", message: "")

    init(icon: String, isWarning: Bool, title: String, message: String) {
        self.icon = icon
        self.isWarning = isWarning
        self.title = title
        self.message = message
    }

    init(_ result: RecordingCompactionResult?, formatBytes: (Int64) -> String) {
        guard let result else { self = .empty; return }
        let freed = formatBytes(result.bytesFreed)
        switch result.kind {
        case .nothingToDo:
            self.init(
                icon: "checkmark.circle.fill", isWarning: false,
                title: NSLocalizedString("settings.compact.nothing_title", comment: "Nothing to compact"),
                message: NSLocalizedString("settings.compact.nothing_message", comment: "Everything is already small enough")
            )
        case .complete:
            self.init(
                icon: "checkmark.circle.fill", isWarning: false,
                title: NSLocalizedString("settings.compact.done", comment: "Recordings compacted"),
                message: String(format: NSLocalizedString("settings.compact.result", comment: "Compaction result"), freed)
            )
        case .stoppedEarly:
            self.init(
                icon: "exclamationmark.triangle.fill", isWarning: true,
                title: NSLocalizedString("settings.compact.stopped_title", comment: "Compaction stopped early"),
                message: String(
                    format: NSLocalizedString("settings.compact.stopped_message", comment: "n of m compacted, freed"),
                    result.compacted, result.total, freed
                )
            )
        case .stoppedWithNothingDone:
            self.init(
                icon: "exclamationmark.triangle.fill", isWarning: true,
                title: NSLocalizedString("settings.compact.none_title", comment: "Nothing was compacted"),
                message: NSLocalizedString("settings.compact.none_message", comment: "Stopped before any recording was re-encoded; originals are untouched")
            )
        }
    }
}
