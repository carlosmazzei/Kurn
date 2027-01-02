//
//  DeviceBackupScope.swift
//  Kurn
//
//  Which of the app's files an iCloud or computer backup of the device takes.
//  Meetings are part of it unless the person leaves them out; what is derived,
//  or a second copy of what is already there, never is.
//
//  iOS reads the exclusion from the file system, and a flag on a directory
//  covers everything inside it, files created or swapped later included. So
//  audio, photos and attachments need one flag, on the recordings directory.
//  The store sits beside unrelated files and is flagged file by file, which a
//  restore, a fresh start or SQLite recreating a sidecar undoes: `apply` runs
//  again whenever a store opens and each time the app leaves the foreground,
//  since backups happen while the device is locked.
//

import Foundation

struct DeviceBackupScope: Sendable {
    let documents: URL
    let appSupport: URL
    /// The write itself, replaced in tests to fail part way.
    var setExcluded: @Sendable (Bool, URL) throws -> Void = { excluded, url in
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = excluded
        try target.setResourceValues(values)
    }

    static var app: DeviceBackupScope {
        DeviceBackupScope(
            documents: AudioFileStore.documentsURL,
            appSupport: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        )
    }

    private var recordings: URL {
        documents.appendingPathComponent(RecordingProtection.directoryName, isDirectory: true)
    }

    private var storeRecovery: URL {
        appSupport.appendingPathComponent(ModelStoreBackupManager.rootDirectoryName, isDirectory: true)
    }

    private var glossary: URL {
        appSupport.appendingPathComponent(GlossaryFile.directoryName, isDirectory: true)
    }

    /// Everything that holds meetings, and the names in the glossary. The recordings quarantine and a
    /// quarantined store are in here rather than below: each may be the only
    /// copy left of what it holds.
    var meetingItems: [URL] {
        [recordings, storeRecovery, glossary] + ([""] + ModelStoreProtection.sidecarSuffixes).map {
            appSupport.appendingPathComponent(ModelStoreProtection.baseName + $0)
        }
    }

    /// Enhanced listening copies, deleted files waiting for their purge, and
    /// the copies of the store taken before an update.
    var alwaysExcludedItems: [URL] {
        [
            recordings.appendingPathComponent(RecordingProtection.enhancedDirectoryName, isDirectory: true),
            recordings.appendingPathComponent(RecordingProtection.trashDirectoryName, isDirectory: true),
            storeRecovery.appendingPathComponent(ModelStoreBackupManager.backupsDirectoryName, isDirectory: true)
        ]
    }

    /// Flags what exists; the rest is flagged on a later pass, once created.
    func apply(includesMeetings: Bool) throws {
        for (items, excluded) in [(meetingItems, !includesMeetings), (alwaysExcludedItems, true)] {
            for url in items where FileManager.default.fileExists(atPath: url.path) {
                try setExcluded(excluded, url)
            }
        }
    }
}
