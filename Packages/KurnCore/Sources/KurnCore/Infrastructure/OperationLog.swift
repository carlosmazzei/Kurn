//
//  OperationLog.swift
//  KurnCore
//
//  The pure half of the durable operation log (OF1): the record one log line
//  is, the salted reference that stands in for a meeting ID, which launch
//  files to keep, whether a launch ended unexpectedly and how the files read
//  back as one export. Like `ReliabilityEvent`, nothing here can carry content:
//  callers pass fixed codes, counts, durations and opaque references, and
//  `OperationLogRecord.sanitize` collapses and clips whatever else arrives.
//  The app target owns the files (`OperationLogStore`).
//

import Foundation

/// One line of a launch's log.
public struct OperationLogRecord: Sendable, Codable, Equatable {
    public enum Level: String, Sendable, Codable {
        case notice
        case error
    }

    /// Category of the lifecycle markers (`launch`, `foreground`, `background`).
    public static let lifecycleCategory = "Lifecycle"
    public static let maxMessageLength = 300

    public let at: Date
    public let category: String
    public let level: Level
    /// The `OperationID` of the run this line belongs to, when it has one.
    public let run: String?
    public let message: String

    public init(at: Date = Date(), category: String, level: Level = .notice, run: String? = nil, message: String) {
        self.at = at
        self.category = Self.sanitize(category, limit: 40)
        self.level = level
        self.run = run.map { Self.sanitize($0, limit: 40) }
        self.message = Self.sanitize(message, limit: Self.maxMessageLength)
    }

    /// A reliability event as a log line: failures are errors, the rest notices.
    public init(event: ReliabilityEvent) {
        self.init(
            at: event.recordedAt, category: "Reliability",
            level: event.outcome == .failed ? .error : .notice,
            run: event.operationID.value, message: event.logLine
        )
    }

    public static func lifecycle(_ name: String, at: Date = Date()) -> OperationLogRecord {
        OperationLogRecord(at: at, category: lifecycleCategory, message: name)
    }

    /// Control characters and line breaks become spaces, runs of spaces
    /// collapse and the text is clipped, so a record is always one short line.
    public static func sanitize(_ text: String, limit: Int) -> String {
        let spaced = String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) ? " " : scalar
        }))
        let collapsed = spaced.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return String(collapsed.prefix(limit))
    }
}

/// A stable, opaque stand-in for an identifier, so lines can be followed
/// across a log without naming the meeting. It is a salted hash: the salt lives
/// beside the log and is erased with it, after which old references match
/// nothing. A correlation aid, not a security boundary.
public enum LogReference {
    public static func make(_ id: UUID, salt: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(salt)|\(id.uuidString.lowercased())".utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return String(String(repeating: "0", count: max(0, 16 - hex.count)) + hex).prefix(8).description
    }

    public static func makeSalt() -> String {
        UUID().uuidString
    }
}

/// One launch's file as read back.
public struct OperationLogLaunch: Sendable, Equatable {
    public let name: String
    public let records: [OperationLogRecord]

    public init(name: String, records: [OperationLogRecord]) {
        self.name = name
        self.records = records
    }

    /// True when the last lifecycle marker is neither `background` nor
    /// `terminate`: the process was last seen in the foreground. A process
    /// killed while already backgrounded still reads as ended cleanly.
    public var endedUnexpectedly: Bool {
        guard let last = records.last(where: { $0.category == OperationLogRecord.lifecycleCategory }) else {
            return !records.isEmpty
        }
        return last.message != "background" && last.message != "terminate"
    }
}

public struct OperationLogFileInfo: Sendable, Equatable {
    public let name: String
    public let bytes: Int

    public init(name: String, bytes: Int) {
        self.name = name
        self.bytes = bytes
    }
}

public enum OperationLogRetention {
    public static let maxFiles = 7
    public static let maxTotalBytes = 2 * 1024 * 1024

    /// Names of the oldest launch files to delete so at most `maxFiles` remain
    /// within `maxTotalBytes`. File names sort by launch time; `current` is
    /// never deleted, even when it alone passes the byte limit.
    public static func filesToDelete(_ files: [OperationLogFileInfo], keeping current: String?) -> [String] {
        let ordered = files.sorted { $0.name < $1.name }
        var remaining = ordered
        var total = ordered.reduce(0) { $0 + $1.bytes }
        var doomed: [String] = []
        while remaining.count > maxFiles || total > maxTotalBytes {
            guard let index = remaining.firstIndex(where: { $0.name != current }),
                  remaining.count > 1 else { break }
            let removed = remaining.remove(at: index)
            total -= removed.bytes
            doomed.append(removed.name)
        }
        return doomed
    }
}

public enum OperationLogExport {
    /// The launches oldest first, one block each, as one text. A launch that
    /// ended in the foreground says so, which is how a crash shows in a report.
    public static func render(launches: [OperationLogLaunch], currentName: String?) -> String {
        let formatter = ISO8601DateFormatter()
        var out = ""
        for launch in launches.sorted(by: { $0.name < $1.name }) {
            var title = "## \(launch.name)"
            if launch.name == currentName {
                title += " (this launch)"
            } else if launch.endedUnexpectedly {
                title += " (ended while in the foreground)"
            }
            out += title + "\n"
            for record in launch.records {
                var line = "[\(formatter.string(from: record.at))] [\(record.category)] [\(record.level.rawValue)]"
                if let run = record.run { line += " run=\(run)" }
                out += line + " " + record.message + "\n"
            }
            out += "\n"
        }
        return out.isEmpty ? "No operation log recorded.\n" : out
    }
}
