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
}
