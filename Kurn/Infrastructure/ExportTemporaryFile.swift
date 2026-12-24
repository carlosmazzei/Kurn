//
//  ExportTemporaryFile.swift
//  Kurn
//
//  Writes an export (a meeting, a document, logs, a salvage) to a protected
//  temporary file the share sheet can hand on. Content-neutral: the caller
//  renders the bytes, this only names, protects and places the file.
//

import Foundation

enum ExportTemporaryFile {
    /// Each call gets its own UUID-named subdirectory under the temp
    /// directory (rather than writing `<title>.md` straight into the shared
    /// temp root) so two exports with the same or empty title — sharing
    /// twice in quick succession, or two meetings that both fall back to
    /// "meeting.md" — never collide on the same path while one share sheet
    /// is still open and the other's `.atomic` write or later cleanup runs.
    /// Every such folder starts with this prefix; see `TempFileCleaner`.
    static let directoryPrefix = "kurn_export_"

    /// Write arbitrary Markdown to a temporary `.md` file, named after
    /// `suggestedName` (sanitized), and return its URL.
    static func write(markdown text: String, suggestedName: String) throws -> URL {
        try write(data: Data(text.utf8), suggestedName: suggestedName, fileExtension: "md")
    }

    /// Write an export of any format to a temporary file named after
    /// `suggestedName` (sanitized) with `fileExtension`, and return its URL.
    /// See `directoryPrefix` for why each call gets its own UUID-named
    /// subdirectory.
    ///
    /// The file is written protected (`.completeFileProtectionUnlessOpen`)
    /// rather than stamped after the fact, and the folder carries
    /// `directoryPrefix` so `TempFileCleaner` removes it once it is an
    /// hour old: an export is meeting content, and the share sheet only needs
    /// it for as long as it is open.
    static func write(data: Data, suggestedName: String, fileExtension: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(directoryPrefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(fileName(for: suggestedName, fileExtension: fileExtension))
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        RecordingProtection.apply(to: url)
        return url
    }

    /// `suggestedName` reduced to alphanumeric words joined by dashes, with
    /// `meeting` standing in when nothing survives.
    static func fileName(for suggestedName: String, fileExtension: String) -> String {
        let safeName = suggestedName
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        return (safeName.isEmpty ? "meeting" : safeName) + "." + fileExtension
    }
}
