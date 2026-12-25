//
//  LogExport.swift
//  Kurn
//
//  Exports the app's own recent log history (already flowing through AppLog /
//  os.Logger) to a shareable text file, for support/bug-report purposes.
//
//  `OSLogStore(scope: .currentProcessIdentifier)` can only read the *calling
//  process's own* persisted unified-log entries, with no special entitlement
//  required — that's exactly the mechanism this needs, and why this can't
//  (and doesn't try to) export KurnWatch's logs, which live in a different
//  process. Note `OSLogStore.local()` (the macOS-only entry point) is
//  unavailable on iOS; the `scope:` initializer is the iOS-compatible one.
//

import Foundation
import os
import OSLog
import KurnCore

/// A plain snapshot of one log entry, decoupled from `OSLogEntryLog` (an
/// OS-constructed type with no public initializer, and not audited as
/// `Sendable` in a way that's safe to store directly in a `Sendable` struct)
/// so formatting logic can be unit-tested with synthetic data instead of a
/// live `OSLogStore`. `level` is already resolved to a display string at
/// snapshot time, not kept as `OSLogEntryLog.Level`.
struct LogEntrySnapshot: Sendable {
    let date: Date
    let category: String
    let level: String
    let message: String
}

enum LogExport {
    /// Pure formatting: a short header followed by one line per entry,
    /// oldest first (matching the order `OSLogStore` yields them in).
    static func formatText(entries: [LogEntrySnapshot], generatedAt: Date) -> String {
        let formatter = ISO8601DateFormatter()
        var out = "# Kurn log export\n"
        out += "Generated: \(formatter.string(from: generatedAt))\n"
        out += "Entries: \(entries.count)\n\n"
        for entry in entries {
            out += "[\(formatter.string(from: entry.date))] [\(entry.category)] [\(entry.level)] \(entry.message)\n"
        }
        return out
    }

    /// One content-free line per event, with the time it was recorded.
    static func reliabilityText(_ events: [ReliabilityEvent]) -> String {
        guard !events.isEmpty else { return "No reliability events recorded.\n" }
        let formatter = ISO8601DateFormatter()
        return events.map { "[\(formatter.string(from: $0.recordedAt))] \($0.logLine)\n" }.joined()
    }

    private static func levelName(_ level: OSLogEntryLog.Level) -> String {
        switch level {
        case .undefined: return "undefined"
        case .debug: return "debug"
        case .info: return "info"
        case .notice: return "notice"
        case .error: return "error"
        case .fault: return "fault"
        @unknown default: return "unknown"
        }
    }

    /// Read this process's own persisted log entries for `AppLog.subsystem`
    /// from the last `hoursBack` hours.
    static func fetchRecentEntries(hoursBack: Int = 24) throws -> [LogEntrySnapshot] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let cutoff = Date().addingTimeInterval(-Double(hoursBack) * 3600)
        let position = store.position(date: cutoff)
        let predicate = NSPredicate(format: "subsystem == %@", AppLog.subsystem)
        return try store.getEntries(at: position, matching: predicate)
            .compactMap { $0 as? OSLogEntryLog }
            .map { entry in
                LogEntrySnapshot(
                    date: entry.date,
                    category: entry.category,
                    level: levelName(entry.level),
                    message: entry.composedMessage
                )
            }
    }

    /// `fetchRecentEntries` off the caller's actor: reading the system's log takes seconds on a busy day.
    static func recentEntries() async throws -> [LogEntrySnapshot] {
        try await Task.detached(priority: .userInitiated) { try fetchRecentEntries() }.value
    }

    /// `temporaryFile` off the caller's actor, for a screen that shows progress meanwhile.
    static func prepareFile() async throws -> URL {
        try await Task.detached(priority: .userInitiated) { try temporaryFile() }.value
    }

    /// What a reader needs to interpret the lines below: build, system, the
    /// log level in force and free space. Content-free: no title, path, key,
    /// provider name or URL.
    static func environmentHeader(
        bundle: Bundle = .main,
        processInfo: ProcessInfo = .processInfo,
        logLevel: LogLevel = AppLog.minimumLevel,
        freeBytes: Int64? = LogExport.freeDiskBytes()
    ) -> String {
        let info = bundle.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info?["CFBundleVersion"] as? String ?? "unknown"
        let free = freeBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "unknown"
        return LogExportHeader.render([
            ("App", "Kurn \(version) (\(build))"),
            ("System", processInfo.operatingSystemVersionString),
            ("Log level", logLevel.rawValue),
            ("Low power mode", processInfo.isLowPowerModeEnabled ? "on" : "off"),
            ("Free disk", free)
        ])
    }

    /// Space available for important work on the data volume, or nil when the
    /// system will not say.
    static func freeDiskBytes() -> Int64? {
        let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// Fetch, format, and write the result to a shareable temp file via the
    /// same pipeline `MeetingExport` uses (own UUID-named subdirectory,
    /// `RecordingProtection` applied, cleaned up by `ActivityView` once shared).
    static func temporaryFile(hoursBack: Int = 24) throws -> URL {
        let entries = try fetchRecentEntries(hoursBack: hoursBack)
        var text = formatText(entries: entries, generatedAt: Date())
        text += "\n# Environment\n" + environmentHeader()
        text += "\n# Operation log (this and earlier launches)\n"
        text += OperationLogExport.render(
            launches: OperationLogStore.launches(), currentName: OperationLogStore.currentLaunchName()
        )
        text += "\n# Reliability events (newest first)\n"
        text += reliabilityText(ReliabilityEventStore.recentEvents())
        text += "\n# Harness trace (JSONL)\n"
        text += (try? HarnessTraceStore.shared.exportJSONL()) ?? "Harness trace unavailable.\n"
        return try ExportTemporaryFile.write(markdown: text, suggestedName: "kurn-logs-\(Date().timeIntervalSince1970)")
    }
}
