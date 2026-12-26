//
//  LogExportTests.swift
//  KurnTests
//
//  Tests LogExport.formatText against synthetic snapshots — deliberately does
//  not touch a live OSLogStore (unreliable/slow in a test target); the live
//  OSLogStore.local() path (fetchRecentEntries) is exercised manually/in CI's
//  real app environment instead.
//

import Foundation
import Testing
@testable import Kurn

struct LogExportTests {
    @Test func formatTextIncludesHeaderAndEntryCount() {
        let entries = [
            LogEntrySnapshot(date: Date(timeIntervalSince1970: 1), category: "Recorder", level: "notice", message: "started"),
            LogEntrySnapshot(date: Date(timeIntervalSince1970: 2), category: "UI", level: "error", message: "failed")
        ]
        let text = LogExport.formatText(entries: entries, generatedAt: Date(timeIntervalSince1970: 3))
        #expect(text.contains("Entries: 2"))
        #expect(text.contains("Recorder"))
        #expect(text.contains("started"))
        #expect(text.contains("UI"))
        #expect(text.contains("failed"))
    }

    @Test func formatTextPreservesEntryOrder() throws {
        let entries = [
            LogEntrySnapshot(date: Date(timeIntervalSince1970: 1), category: "A", level: "info", message: "first"),
            LogEntrySnapshot(date: Date(timeIntervalSince1970: 2), category: "B", level: "info", message: "second")
        ]
        let text = LogExport.formatText(entries: entries, generatedAt: Date())
        let firstRange = try #require(text.range(of: "first"))
        let secondRange = try #require(text.range(of: "second"))
        #expect(firstRange.lowerBound < secondRange.lowerBound)
    }

    @Test func formatTextHandlesEmptyEntries() {
        let text = LogExport.formatText(entries: [], generatedAt: Date())
        #expect(text.contains("Entries: 0"))
    }

    /// The live path: this process's own unified-log entries, read back and
    /// written to a shareable file. Which entries come back depends on the
    /// simulator's log store, so only the export's own shape is asserted.
    @Test func temporaryFileWritesTheFormattedExport() throws {
        AppLog.persistence.atError.error("LogExportTests: export probe")
        AppLog.persistence.atNotice.notice("LogExportTests: export probe")

        let url = try LogExport.temporaryFile(hoursBack: 1)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.hasPrefix("# Kurn log export"))
        #expect(text.contains("Entries: "))
    }

    @Test func aScreenGetsTheSameFileWithoutBlockingItsActor() async throws {
        let url = try await LogExport.prepareFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(try String(contentsOf: url, encoding: .utf8).contains("# Environment"))
        _ = try await LogExport.recentEntries()
    }

    @Test func environmentHeaderStatesBuildLevelAndDiskWithoutContent() {
        let text = LogExport.environmentHeader(logLevel: .debug, freeBytes: 2_000_000_000)
        #expect(text.contains("App: Kurn"))
        #expect(text.contains("System: "))
        #expect(text.contains("Log level: debug"))
        #expect(text.contains("Free disk: "))
        #expect(!text.contains("Free disk: unknown"))
    }

    @Test func environmentHeaderSaysWhenDiskIsUnknown() {
        #expect(LogExport.environmentHeader(freeBytes: nil).contains("Free disk: unknown"))
    }
}
