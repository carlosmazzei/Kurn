//
//  AudioFileStore.swift
//  Kurn
//
//  Helpers for locating and measuring on-disk audio. Recordings live in a
//  protected subdirectory (`Documents/Recordings/`, with
//  `FileProtectionType.completeUnlessOpen` so the audio is encrypted at rest
//  using a key derived from the device passcode). Files are addressed by file
//  name and resolved against the *current* container, so they keep working
//  even if the app container path changes between launches.
//

import Foundation
import KurnCore

enum AudioFileStore {
    /// The app's Documents directory in the current container.
    static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// The protected subdirectory that holds every `.m4a`.
    /// **Computed only — this does not create or re-stamp anything.**
    /// Writers must go through `ensureRecordingsDirectory()` so that a
    /// recording is never written into a directory whose protection class
    /// could not be created or verified; readers and delete paths can use
    /// this path directly because a missing directory simply yields a
    /// missing file.
    static var recordingsDirectoryURL: URL {
        documentsURL.appendingPathComponent(RecordingProtection.directoryName, isDirectory: true)
    }

    /// Same directory, created and protection-stamped, for writers. Throws a
    /// typed error instead of falling back to an unverified path: if the
    /// protected directory cannot be established, no privacy-sensitive write
    /// may proceed.
    @discardableResult
    static func ensureRecordingsDirectory(fileManager: FileManager = .default) throws -> URL {
        do {
            return try RecordingProtection.ensureProtectedDirectory(at: documentsURL, fileManager: fileManager)
        } catch {
            throw AppError.protectedStorageUnavailable(error.localizedDescription)
        }
    }

    /// Directory holding the derived enhanced listening copies, nested inside the
    /// protected recordings directory so it inherits the same protection class.
    /// **Computed only — this does not create or re-stamp anything.**
    ///
    /// An enhanced copy keeps the *same file name* as the recording it came from;
    /// the directory is what distinguishes them. That makes the mapping an
    /// identity rather than a name-parsing exercise, and keeps the copies out of
    /// every shallow directory scan in the app — see
    /// `RecordingProtection.enhancedDirectoryName` for why that matters.
    ///
    /// Every read and delete path uses this rather than `ensureEnhancedDirectory`,
    /// which performs filesystem work only writers need.
    static var enhancedDirectoryPath: URL {
        documentsURL
            .appendingPathComponent(RecordingProtection.directoryName, isDirectory: true)
            .appendingPathComponent(RecordingProtection.enhancedDirectoryName, isDirectory: true)
    }

    /// Same directory, created and protection-stamped. Only the writer needs
    /// this. Fail-closed like `ensureRecordingsDirectory()`: a derived copy is
    /// still meeting audio and must not land outside verified protected
    /// storage.
    @discardableResult
    static func ensureEnhancedDirectory(fileManager: FileManager = .default) throws -> URL {
        let parent = try ensureRecordingsDirectory(fileManager: fileManager)
        do {
            return try RecordingProtection.ensureProtectedDirectory(
                named: RecordingProtection.enhancedDirectoryName,
                in: parent,
                fileManager: fileManager
            )
        } catch {
            throw AppError.protectedStorageUnavailable(error.localizedDescription)
        }
    }

    /// Absolute URL of a recording's enhanced copy, whether or not it exists yet.
    static func enhancedURL(fileName: String) -> URL {
        enhancedDirectoryPath.appendingPathComponent(fileName)
    }

    /// Whether an enhanced copy is present on disk for this recording.
    static func hasEnhancedAudio(fileName: String) -> Bool {
        FileManager.default.fileExists(atPath: enhancedURL(fileName: fileName).path)
    }

    /// Deterministic file name for a recording: `{meetingID}_{timestamp}.m4a`.
    static func fileName(meetingID: UUID, date: Date = Date()) -> String {
        "\(meetingID.uuidString)_\(date.fileTimestamp).m4a"
    }

    static func fileName(meetingID: UUID, recordingID: UUID) -> String {
        "\(meetingID.uuidString)_\(recordingID.uuidString).m4a"
    }

    /// Resolve a stored file name to its absolute URL, preferring the
    /// protected subdirectory. Pre-migration files still in Documents are
    /// honoured as a fallback so an upgrade-in-progress launch doesn't
    /// lose access to them between the launch and the migration step.
    static func resolveURL(fileName: String) -> URL {
        let protected = recordingsDirectoryURL.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: protected.path) {
            return protected
        }
        let legacy = documentsURL.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: legacy.path) {
            return legacy
        }
        return protected
    }

    /// Total bytes used by every `.m4a` across both the protected directory
    /// and any pre-migration leftovers in Documents.
    static func totalAudioBytes() -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for directory in [recordingsDirectoryURL, documentsURL] {
            guard let items = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
            ) else { continue }
            for url in items where url.pathExtension.lowercased() == "m4a" {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                total += Int64(size)
            }
        }
        return total
    }

    /// Size in bytes of a single stored recording, resolved the same way
    /// `resolveURL` does. Returns 0 when the file is missing or unreadable.
    static func byteSize(fileName: String) -> Int64 {
        let url = resolveURL(fileName: fileName)
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return Int64(size)
    }

    /// Delete a single audio file by name from whichever directory holds it.
    /// Missing files are ignored.
    ///
    /// The enhanced directory is in this list so that *every* caller — deleting a
    /// meeting, deleting one recording, discarding a cancelled take — drops the
    /// derived copy along with the original, without any of them having to know
    /// the copy exists. The same goes for the crash-safe `CaptureJournal` of a
    /// recording that never finalized.
    static func delete(fileName: String) {
        let fm = FileManager.default
        for directory in [recordingsDirectoryURL, enhancedDirectoryPath, documentsURL] {
            let url = directory.appendingPathComponent(fileName)
            try? fm.removeItem(at: url)
        }
        CaptureJournal.delete(for: fileName)
    }

    /// Total bytes used by the derived enhanced copies. Reported separately from
    /// `totalAudioBytes()` — which counts only originals, since its scan is
    /// shallow — so Settings can show what is reclaimable without conflating it
    /// with the recordings themselves.
    static func enhancedAudioBytes() -> Int64 {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: enhancedDirectoryPath,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        ) else { return 0 }
        return items
            .filter { $0.pathExtension.lowercased() == "m4a" }
            .reduce(into: Int64(0)) { total, url in
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
    }

    /// Remove every enhanced copy. They are derived, so this only costs the time
    /// to regenerate them on the next listen.
    static func deleteAllEnhancedAudio() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: enhancedDirectoryPath,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        ) else { return }
        for url in items where url.pathExtension.lowercased() == "m4a" {
            try? fm.removeItem(at: url)
        }
    }

    /// Delete every `.m4a` from the protected directory and from Documents
    /// (used by "Delete All Data"). Returns the number of audio files that
    /// could not be removed and are still on disk, so the caller can report
    /// residuals accurately instead of implying a clean wipe.
    @discardableResult
    static func deleteAllAudio(fileManager: FileManager = .default) -> Int {
        let fm = fileManager
        deleteAllEnhancedAudio()
        var residual = CaptureJournal.deleteAll(fileManager: fm)
        for directory in [recordingsDirectoryURL, documentsURL] {
            guard let items = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
            ) else { continue }
            for url in items where url.pathExtension.lowercased() == "m4a" {
                try? fm.removeItem(at: url)
                if fm.fileExists(atPath: url.path) { residual += 1 }
            }
        }
        return residual
    }

    /// Human-readable byte count, e.g. "12.4 MB".
    static func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// The file a `Recording` row names, resolved here rather than in the model, so
/// Models/ names no Services type (`lower-layer-dependency`).
extension Recording {
    /// Absolute URL of the backing audio file in the current container.
    /// Resolves through `AudioFileStore` so the protected subdirectory is
    /// preferred and any pre-migration leftover in Documents is still found.
    var fileURL: URL {
        AudioFileStore.resolveURL(fileName: fileName)
    }

    /// Re-read the backing file's size from disk. Cheap (one `stat`), so callers
    /// that just wrote or replaced the file should always call it rather than
    /// computing the expected size.
    func refreshFileSize() {
        fileSize = AudioFileStore.byteSize(fileName: fileName)
    }

    /// Whether a usable enhanced copy exists: rendered by the current tuning *and*
    /// still on disk. The on-disk check matters because "Delete all data" and the
    /// storage screen can remove the file without touching the row.
    func hasEnhancedAudio(currentVersion: Int) -> Bool {
        enhancedAudioVersion == currentVersion
            && AudioFileStore.hasEnhancedAudio(fileName: fileName)
    }
}
