//
//  FileManager+RemoveIfPresent.swift
//  Kurn
//
//  The best-effort removal "Delete All Data" (`LibraryEraser`) and the store's
//  recovery-copy erase (`ModelStoreBackupManager`) share: it reports what is
//  still on disk instead of throwing, so one stubborn item never stops the
//  rest of an erase.
//

import Foundation

extension FileManager {
    /// Removes `url` (a file or a whole directory). Returns 1 when it is still
    /// there afterwards, 0 when it is gone or never existed.
    nonisolated func removeIfPresent(_ url: URL) -> Int {
        guard fileExists(atPath: url.path) else { return 0 }
        try? removeItem(at: url)
        return fileExists(atPath: url.path) ? 1 : 0
    }
}
