//
//  OperationLogStore.swift
//  Kurn
//
//  OF1: a durable, content-free log that outlives the process. `os.Logger`
//  entries can be read back only by the process that wrote them, so a crash,
//  a background run or yesterday's failed operation was gone from every
//  exported report. Each launch writes one protected JSON Lines file under
//  Application Support; the last `OperationLogRetention.maxFiles` launches
//  within `maxTotalBytes` are kept and `LogExport` reads them all.
//
//  Records carry fixed codes, counts, durations and `reference(for:)`
//  references only (see `OperationLogRecord`); the log is best-effort and a
//  failure to write never reaches the operation being logged. The reference
//  salt lives in this directory, so "Delete all data" erases both and old
//  references stop matching anything.
//

import Foundation
import KurnCore
import SwiftUI

enum OperationLogStore {
    static let directoryName = "OperationLog"
    private static let saltFileName = "reference.salt"
    private static let filePrefix = "launch-"

    /// Per directory (the app uses one; tests use their own), so a test never
    /// writes into the launch file of the app's real log.
    private struct State {
        var currentURLs: [String: URL] = [:]
        var salts: [String: String] = [:]
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var state = State()

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    // MARK: - Writing

    /// Starts this launch's file (once per process), prunes older launches and
    /// writes the `launch` marker. Calling it again is a no-op.
    static func begin(directory: URL? = nil, now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        _ = startIfNeeded(directory: directory, now: now)
    }

    /// Appends one record, starting the launch file first when needed.
    static func record(_ record: OperationLogRecord, directory: URL? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = startIfNeeded(directory: directory, now: record.at) else { return }
        append(record, to: url)
    }

    /// A log line from a call site that has no `ReliabilityEvent`.
    static func note(
        _ category: String, _ message: String, level: OperationLogRecord.Level = .notice,
        run: String? = nil, directory: URL? = nil
    ) {
        record(OperationLogRecord(category: category, level: level, run: run, message: message), directory: directory)
    }

    /// The lifecycle markers a report reads to tell a crash from a clean exit:
    /// `foreground` when the scene is active, `background` when it leaves.
    static func recordScenePhase(_ phase: ScenePhase, directory: URL? = nil) {
        switch phase {
        case .active: record(.lifecycle("foreground"), directory: directory)
        case .background: record(.lifecycle("background"), directory: directory)
        default: break
        }
    }

    /// The opaque reference to log in place of a meeting (or other) ID.
    static func reference(for id: UUID, directory: URL? = nil) -> String {
        lock.lock()
        defer { lock.unlock() }
        return LogReference.make(id, salt: salt(directory: directory))
    }

    // MARK: - Reading

    /// Every kept launch, oldest first. A malformed line is skipped.
    static func launches(directory: URL? = nil) -> [OperationLogLaunch] {
        lock.lock()
        defer { lock.unlock() }
        guard let dir = try? resolveDirectory(directory) else { return [] }
        return launchFileNames(in: dir).sorted().map { name in
            let text = (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? ""
            let records = text.split(separator: "\n").compactMap { line in
                line.data(using: .utf8).flatMap { try? decoder.decode(OperationLogRecord.self, from: $0) }
            }
            return OperationLogLaunch(name: name, records: records)
        }
    }

    static func currentLaunchName(directory: URL? = nil) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let url = try? location(directory) else { return nil }
        return state.currentURLs[url.path]?.lastPathComponent
    }

    // MARK: - Erasing

    /// Removes every launch file and the salt. Returns whether the directory
    /// is gone. The next write starts a fresh launch file and a new salt.
    @discardableResult
    static func eraseAll(directory: URL? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let url = try? location(directory) else { return true }
        state.currentURLs[url.path] = nil
        state.salts[url.path] = nil
        try? FileManager.default.removeItem(at: url)
        return !FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: - Internals (lock held)

    private static func location(_ directory: URL?) throws -> URL {
        if let directory { return directory }
        let parent = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return parent.appendingPathComponent(directoryName, isDirectory: true)
    }

    private static func resolveDirectory(_ directory: URL?) throws -> URL {
        let url = try location(directory)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            // Something that is not a folder holds the place: nothing can be logged there.
            guard isDirectory.boolValue else { throw CocoaError(.fileWriteFileExists) }
        } else {
            try FileManager.default.createDirectory(
                at: url, withIntermediateDirectories: true,
                attributes: [.protectionKey: RecordingProtection.protectionType]
            )
        }
        return url
    }

    private static func launchFileNames(in dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasPrefix(filePrefix) && $0.hasSuffix(".jsonl") }
    }

    private static func startIfNeeded(directory: URL?, now: Date) -> URL? {
        do {
            let dir = try resolveDirectory(directory)
            if let current = state.currentURLs[dir.path] { return current }
            let stamp = ISO8601DateFormatter().string(from: now)
                .replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
            let name = "\(filePrefix)\(stamp)-\(String(UUID().uuidString.prefix(6))).jsonl"
            let url = dir.appendingPathComponent(name)
            state.currentURLs[dir.path] = url
            append(.lifecycle("launch", at: now), to: url)
            prune(in: dir, keeping: name)
            return url
        } catch {
            AppLog.reliability.atError.error("OperationLogStore: start failed code=\(error.publicLogCode, privacy: .public)")
            return nil
        }
    }

    private static func append(_ record: OperationLogRecord, to url: URL) {
        guard var line = try? encoder.encode(record) else { return }
        line.append(0x0A)
        do {
            if let handle = FileHandle(forWritingAtPath: url.path) {
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
            } else {
                try line.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
                RecordingProtection.apply(to: url)
            }
        } catch {
            AppLog.reliability.atError.error("OperationLogStore: append failed code=\(error.publicLogCode, privacy: .public)")
        }
    }

    private static func prune(in dir: URL, keeping current: String) {
        let infos = launchFileNames(in: dir).map { name -> OperationLogFileInfo in
            let path = dir.appendingPathComponent(name).path
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
            return OperationLogFileInfo(name: name, bytes: size)
        }
        for name in OperationLogRetention.filesToDelete(infos, keeping: current) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    private static func salt(directory: URL?) -> String {
        let resolved = try? resolveDirectory(directory)
        if let resolved, let cached = state.salts[resolved.path] { return cached }
        let value: String
        if let dir = resolved {
            let url = dir.appendingPathComponent(saltFileName)
            if let stored = try? String(contentsOf: url, encoding: .utf8), !stored.isEmpty {
                value = stored
            } else {
                let fresh = LogReference.makeSalt()
                try? Data(fresh.utf8).write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
                value = fresh
            }
        } else {
            value = LogReference.makeSalt()
        }
        if let resolved { state.salts[resolved.path] = value }
        return value
    }
}
