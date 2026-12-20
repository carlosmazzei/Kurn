//
//  MeetingExportItem.swift
//  Kurn
//
//  One rendered export file: the share sheet and the bulk export both plan
//  their selection into these, and render and write them off the main actor.
//

import Foundation
import KurnCore

/// One file the share sheet will produce: a document, the format to render
/// it in, and the name to suggest for it. Kept outside the main-actor
/// `MeetingShareSelection` so rendering and writing can run in the background.
struct MeetingExportItem: Equatable, Sendable {
    let suggestedName: String
    let document: ExportDocument
    let format: MeetingExportFormat

    /// Markdown in the selected flavour, whatever the file format.
    var markdown: String {
        MarkdownExportRenderer.render(document, obsidianStyle: format.isObsidianStyle)
    }

    var clipboardText: String { format.clipboardText(for: document) }

    /// Renders the file and writes it to a protected temporary location.
    /// Nonisolated so the share sheet can do it off the main actor.
    func writeTemporaryFile(pageSize: ExportPageSize) throws -> URL {
        try ExportTemporaryFile.write(
            data: format.data(for: document, pageSize: pageSize),
            suggestedName: suggestedName,
            fileExtension: format.fileExtension
        )
    }
}
