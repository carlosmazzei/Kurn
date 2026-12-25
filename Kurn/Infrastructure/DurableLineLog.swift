//
//  DurableLineLog.swift
//  Kurn
//
//  Appends one line to an on-device, content-free log (`OperationLogStore`,
//  `ReliabilityEventStore`). Both once wrote under `.completeUnlessOpen`, whose
//  closed files cannot be opened while the device is locked, and read "cannot
//  open" as "does not exist": every line logged behind the lock screen replaced
//  the whole file, so a recording made with the phone locked left one line.
//  Two rules follow. These logs use a class that stays writable after the first
//  unlock (they hold fixed codes and counts, never meeting content), and
//  creating a file never replaces one that is already there.
//

import Foundation

enum DurableLineLog {
    static let protectionType: FileProtectionType = .completeUntilFirstUserAuthentication

    /// Appends `line`, creating the file when it does not exist. Throws, and
    /// leaves the file as it is, when it exists but cannot be opened.
    static func append(_ line: Data, to url: URL) throws {
        if let handle = FileHandle(forWritingAtPath: url.path) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
            relaxProtectionIfNeeded(of: url)
        } else {
            try line.write(to: url, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// A file an earlier version created keeps its stricter class until it is
    /// changed, which needs the file's key: possible exactly when it opens.
    static func relaxProtectionIfNeeded(of url: URL) {
        let manager = FileManager.default
        let current = try? manager.attributesOfItem(atPath: url.path)[.protectionKey] as? FileProtectionType
        guard let current, current != protectionType else { return }
        try? manager.setAttributes([.protectionKey: protectionType], ofItemAtPath: url.path)
    }
}
