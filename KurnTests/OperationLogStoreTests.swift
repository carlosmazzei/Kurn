//
//  OperationLogStoreTests.swift
//  KurnTests
//
//  Real round-trips against a per-test directory; the pure rules (retention,
//  sanitizing, references, crash detection) are tested in KurnCore.
//

import Foundation
import SwiftUI
import KurnCore
import Testing
@testable import Kurn

struct OperationLogStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("OperationLogStoreTests-\(UUID().uuidString)", isDirectory: true)

    @Test func beginWritesALaunchMarkerAndRecordsFollow() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        OperationLogStore.begin(directory: directory)
        OperationLogStore.note("Wiki", "generate completed", run: "ab12", directory: directory)
        OperationLogStore.begin(directory: directory)

        let launches = OperationLogStore.launches(directory: directory)
        let launch = try #require(launches.first)
        #expect(launches.count == 1)
        #expect(launch.name == OperationLogStore.currentLaunchName(directory: directory))
        #expect(launch.records.map(\.message) == ["launch", "generate completed"])
        #expect(launch.records[1].run == "ab12")
        #expect(launch.endedUnexpectedly)
    }

    @Test func recordStartsALaunchFileWhenNoneBegan() {
        defer { try? FileManager.default.removeItem(at: directory) }
        OperationLogStore.record(OperationLogRecord(event: ReliabilityEvent(operationID: OperationID("r1"), operation: "op", outcome: .failed, code: "x")), directory: directory)
        let records = OperationLogStore.launches(directory: directory).first?.records ?? []
        #expect(records.count == 2)
        #expect(records.last?.level == .error)
    }

    @Test func lifecycleMarkersTellCleanFromUnexpected() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        OperationLogStore.recordScenePhase(.active, directory: directory)
        OperationLogStore.recordScenePhase(.inactive, directory: directory)
        OperationLogStore.recordScenePhase(.background, directory: directory)
        let launch = try #require(OperationLogStore.launches(directory: directory).first)
        #expect(launch.records.map(\.message) == ["launch", "foreground", "background"])
        #expect(!launch.endedUnexpectedly)
    }

    @Test func referencesAreStableAndEraseResetsTheSalt() {
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        let first = OperationLogStore.reference(for: id, directory: directory)
        #expect(first == OperationLogStore.reference(for: id, directory: directory))
        #expect(OperationLogStore.eraseAll(directory: directory))
        #expect(OperationLogStore.launches(directory: directory).isEmpty)
        #expect(OperationLogStore.reference(for: id, directory: directory) != first)
    }

    @Test func eraseRemovesEveryLaunchFile() {
        OperationLogStore.begin(directory: directory)
        #expect(OperationLogStore.eraseAll(directory: directory))
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func malformedLinesAreSkipped() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        OperationLogStore.begin(directory: directory)
        let name = try #require(OperationLogStore.currentLaunchName(directory: directory))
        let url = directory.appendingPathComponent(name)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{not json\n".utf8))
        try handle.close()
        #expect(OperationLogStore.launches(directory: directory).first?.records.count == 1)
    }

    @Test func exportHasEverySection() {
        let text = LogExport.reliabilityText([ReliabilityEvent(operationID: OperationID("r1"), operation: "op", outcome: .succeeded)])
        #expect(text.contains("op: succeeded run=r1"))
        #expect(LogExport.reliabilityText([]) == "No reliability events recorded.\n")
    }

    // MARK: - Fault injection (OF1)

    /// The log is best effort: a location that cannot be a directory must cost
    /// the operation being logged nothing, and read back as empty.
    @Test func anUnwritableLocationNeverFailsTheCaller() throws {
        let blocker = FileManager.default.temporaryDirectory
            .appendingPathComponent("OperationLogBlocker-\(UUID().uuidString)")
        try Data("not a directory".utf8).write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }

        OperationLogStore.begin(directory: blocker)
        OperationLogStore.note("Wiki", "generate completed", directory: blocker)
        OperationLogStore.recordScenePhase(.background, directory: blocker)
        _ = OperationLogStore.reference(for: UUID(), directory: blocker)

        #expect(OperationLogStore.launches(directory: blocker).isEmpty)
        #expect(OperationLogStore.currentLaunchName(directory: blocker) == nil)
    }

    @Test func aLaunchFileThatDisappearsIsStartedAgainWithoutThrowing() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        OperationLogStore.begin(directory: directory)
        let name = try #require(OperationLogStore.currentLaunchName(directory: directory))
        try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        OperationLogStore.note("Wiki", "after the file vanished", directory: directory)
        let records = OperationLogStore.launches(directory: directory).flatMap(\.records)
        #expect(records.contains { $0.message == "after the file vanished" })
    }

    /// The device-locked case: the file exists but cannot be opened. The line is
    /// lost; what was logged before it must not be.
    @Test func aFileThatCannotBeOpenedKeepsItsEarlierLines() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        OperationLogStore.begin(directory: directory)
        OperationLogStore.note("Recorder", "before", directory: directory)
        let name = try #require(OperationLogStore.currentLaunchName(directory: directory))
        let path = directory.appendingPathComponent(name).path
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: path)
        OperationLogStore.note("Recorder", "while locked", directory: directory)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        OperationLogStore.note("Recorder", "after", directory: directory)

        let messages = OperationLogStore.launches(directory: directory).flatMap(\.records).map(\.message)
        #expect(messages == ["launch", "before", "after"])
    }

    /// A stored salt that cannot be read now is never replaced by a new one.
    @Test func anUnreadableSaltIsKept() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let salt = directory.appendingPathComponent("reference.salt")
        try Data("stored".utf8).write(to: salt)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: salt.path)
        _ = OperationLogStore.reference(for: UUID(), directory: directory)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: salt.path)
        #expect(try String(contentsOf: salt, encoding: .utf8) == "stored")
    }

    @Test func rotationKeepsTheNewestLaunchesAndTheCurrentOne() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for index in 0..<(OperationLogRetention.maxFiles + 3) {
            let name = String(format: "launch-2020010%dT000000Z-old%03d.jsonl", 1, index)
            try Data("{}\n".utf8).write(to: directory.appendingPathComponent(name))
        }
        OperationLogStore.begin(directory: directory)
        let names = OperationLogStore.launches(directory: directory).map(\.name)
        #expect(names.count <= OperationLogRetention.maxFiles)
        #expect(names.contains(OperationLogStore.currentLaunchName(directory: directory) ?? "?"))
    }

    /// Whatever a call site passes, a record is one short line on disk.
    @Test func aRecordCarryingLineBreaksAndLongTextStaysOneShortLine() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let noisy = "first line\nsecond line\r\n" + String(repeating: "x", count: 5_000)
        OperationLogStore.note("Wiki\nInjected", noisy, run: "r1\nr2", directory: directory)
        let name = try #require(OperationLogStore.currentLaunchName(directory: directory))
        let text = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
        let lines = text.split(separator: "\n")
        #expect(lines.count == 2) // launch marker + the note
        #expect(lines.allSatisfy { $0.count < 600 })
        let note = try #require(OperationLogStore.launches(directory: directory).first?.records.last)
        #expect(!note.message.contains("\n"))
        #expect(note.message.count <= OperationLogRecord.maxMessageLength)
    }

    /// A scope's run, subject and code reach the durable log as one line.
    @Test func aScopeEventKeepsItsRunSubjectAndCodeInTheLog() {
        let event = ReliabilityEvent(
            operationID: OperationID("abcd1234"), operation: "wiki_generation", outcome: .failed,
            code: "provider_unavailable", subject: "ab12cd34"
        )
        let record = OperationLogRecord(event: event)
        #expect(record.run == "abcd1234")
        #expect(record.level == .error)
        #expect(record.message.contains("subject=ab12cd34"))
        #expect(record.message.contains("code=provider_unavailable"))
    }
}
