//
//  VerboseLogWindow.swift
//  KurnCore
//
//  A time-boxed "log everything" window. Debug logging costs battery and
//  fills the operation log, so the person turns it on to reproduce a problem
//  and it ends by itself: the window remembers the level to go back to and
//  when to do it, and the host restores that level at launch and on
//  activation if the time has passed. Pure Foundation so the arithmetic is
//  tested on Linux.
//

import Foundation

public struct VerboseLogWindow: Codable, Equatable, Sendable {
    /// How long a window lasts.
    public static let duration: TimeInterval = 3600

    /// The `LogLevel` raw value to restore when the window ends.
    public let previousLevel: String
    public let expiresAt: Date

    public init(previousLevel: String, expiresAt: Date) {
        self.previousLevel = previousLevel
        self.expiresAt = expiresAt
    }

    /// A window that starts at `now` and lasts `duration`.
    public static func starting(at now: Date, previousLevel: String) -> VerboseLogWindow {
        VerboseLogWindow(previousLevel: previousLevel, expiresAt: now.addingTimeInterval(duration))
    }

    public func isExpired(at now: Date) -> Bool { now >= expiresAt }

    /// Seconds left, never negative.
    public func remaining(at now: Date) -> TimeInterval { max(0, expiresAt.timeIntervalSince(now)) }

    /// Whole minutes left, rounded up so the last minute reads "1", not "0".
    public func minutesRemaining(at now: Date) -> Int { Int((remaining(at: now) / 60).rounded(.up)) }
}

/// The header of a log export: what a reader needs to interpret the lines
/// below it. Content-free by construction: every value is a fixed label or a
/// number, never a title, path, key or provider URL.
public enum LogExportHeader {
    /// One `name: value` line each, in the given order. Control characters and
    /// newlines in a value are collapsed so a value can never start a new line.
    public static func render(_ fields: [(name: String, value: String)]) -> String {
        guard !fields.isEmpty else { return "" }
        return fields.map { "\($0.name): \(OperationLogRecord.sanitize($0.value, limit: 120))\n" }.joined()
    }
}
