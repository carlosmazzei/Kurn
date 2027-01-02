//
//  GlossaryFile.swift
//  Kurn
//
//  The glossary on disk: one JSON file in a directory of its own, so the
//  backup exclusion flagged on the directory covers every later write. It is
//  readable from the first unlock after a restart, like the settings, because
//  a transcription can start in the background while the device is locked.
//

import Foundation
import KurnCore

struct GlossaryFile: Sendable {
    static let directoryName = "Glossary"

    let directory: URL

    static var app: GlossaryFile {
        GlossaryFile(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(directoryName, isDirectory: true))
    }

    var url: URL { directory.appendingPathComponent("glossary.json") }

    /// Empty when nothing was saved yet; throws when the file is there and
    /// cannot be read, so the caller never mistakes one for the other.
    func load() throws -> [GlossaryTerm] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([GlossaryTerm].self, from: Data(contentsOf: url))
    }

    func save(_ terms: [GlossaryTerm]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(terms).write(
            to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    func remove() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.removeItem(at: directory)
    }
}
