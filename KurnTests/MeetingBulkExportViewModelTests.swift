//
//  MeetingBulkExportViewModelTests.swift
//  KurnTests
//
//  Bulk file preparation, selective retries, cleanup and the copy action.
//

import Foundation
import KurnCore
import SwiftData
import Synchronization
import Testing
@testable import Kurn

@MainActor
struct MeetingBulkExportViewModelTests {

    private struct WriteFailure: Error {}

    /// What the injected pasteboard received; a class so the closure can
    /// record into it without capturing a mutable local.
    @MainActor
    private final class Pasteboard {
        var copied: [String] = []
    }

    private let container: ModelContainer
    private let context: ModelContext

    init() {
        container = TestModelContainer.make()
        context = container.mainContext
        context.autosaveEnabled = false
    }

    private func summarizedMeeting(_ title: String) -> Meeting {
        let meeting = Meeting(title: title)
        context.insert(meeting)
        context.insert(Summary(
            meeting: meeting,
            sections: [SummarySection(title: "Recap", body: "\(title) recap")],
            provider: .openAI
        ))
        return meeting
    }

    @Test func preparationWritesOneFilePerPlannedItem() async {
        let meetings = [summarizedMeeting("Kickoff"), summarizedMeeting("Retro")]
        let model = MeetingBulkExportViewModel(
            meetings: meetings,
            writeFile: { item, _ in URL(fileURLWithPath: "/tmp/\(item.suggestedName).md") }
        )
        #expect(model.canPrepare)

        await model.prepare()

        #expect(model.preparedURLs.count == 2)
        #expect(!model.isPreparing)
        #expect(model.outcome?.state == .succeeded)
        #expect(!model.canPrepare)
    }

    @Test func singleFileGroupingWritesOneFile() async {
        let model = MeetingBulkExportViewModel(
            meetings: [summarizedMeeting("Kickoff"), summarizedMeeting("Retro")],
            writeFile: { item, _ in URL(fileURLWithPath: "/tmp/\(item.suggestedName).pdf") }
        )
        model.export.grouping = .singleFile
        model.export.format = .pdf
        await model.prepare()
        #expect(model.preparedURLs.count == 1)
        #expect(model.outcome?.state == .succeeded)
    }

    @Test func mixedBatchKeepsPreparedFilesAndRetriesOnlyTheFailure() async throws {
        let meetings = [summarizedMeeting("First"), summarizedMeeting("Second"), summarizedMeeting("Third")]
        let failedName = try #require(MeetingBulkExport(meetings: meetings).exportItems().dropFirst().first?.suggestedName)
        let writes = Mutex<[String: Int]>([:])
        let model = MeetingBulkExportViewModel(meetings: meetings, writeFile: { item, _ in
            let count = writes.withLock { counts in
                counts[item.suggestedName, default: 0] += 1
                return counts[item.suggestedName, default: 0]
            }
            if item.suggestedName == failedName, count == 1 { throw CocoaError(.fileWriteOutOfSpace) }
            return try ExportTemporaryFile.write(markdown: "fixture", suggestedName: item.suggestedName)
        })
        defer { model.discardPreparedFiles() }

        await model.prepare()
        let prepared = model.preparedURLs
        #expect(prepared.count == 2)
        #expect(prepared.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(model.failedFiles.map(\.item.suggestedName) == [failedName])
        #expect(model.outcome?.state == .partial(.init(done: 2, failed: 1, reasons: ["storage_full"])))

        await model.prepare(retryingFailures: true)

        #expect(model.preparedURLs.count == 3)
        #expect(Set(prepared).isSubset(of: Set(model.preparedURLs)))
        #expect(model.failedFiles.isEmpty)
        #expect(model.outcome?.state == .succeeded)
        #expect(writes.withLock { $0.filter { $0.value > 1 } } == [failedName: 2])

        let exported = model.preparedURLs
        model.discardPreparedFiles()
        #expect(exported.allSatisfy { !FileManager.default.fileExists(atPath: $0.deletingLastPathComponent().path) })
    }

    @Test func aWriteFailurePublishesTheReasonAndRunID() async {
        let capture = ReliabilityEventCapture()
        capture.install()
        defer { capture.uninstall() }
        let model = MeetingBulkExportViewModel(meetings: [summarizedMeeting("First")], writeFile: { _, _ in
            throw WriteFailure()
        })

        await model.prepare()

        #expect(model.preparedURLs.isEmpty)
        #expect(model.failedFiles.count == 1)
        #expect(model.outcome?.state == .failed(code: "write_failed"))
        #expect(!model.isPreparing)
        let events = capture.recorded.filter { $0.operationID == model.outcome?.operationID }
        #expect(events.map(\.outcome) == [.started, .failed])
        #expect(events.last?.code == "write_failed")
    }

    @Test func cancellingARetryKeepsTheEarlierFilesAndTheFailedItem() async throws {
        let meetings = [summarizedMeeting("First"), summarizedMeeting("Second")]
        let failedName = try #require(MeetingBulkExport(meetings: meetings).exportItems().last?.suggestedName)
        let retryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: retryURL) }
        let attempted = Mutex(false)
        let gate = BlockingWorkGate()
        let model = MeetingBulkExportViewModel(meetings: meetings, writeFile: { item, _ in
            guard item.suggestedName == failedName else {
                return try ExportTemporaryFile.write(markdown: "kept", suggestedName: item.suggestedName)
            }
            let isRetry = attempted.withLock {
                let previous = $0
                $0 = true
                return previous
            }
            guard isRetry else { throw WriteFailure() }
            try Data("discarded".utf8).write(to: retryURL)
            gate.block()
            return retryURL
        })
        defer { model.discardPreparedFiles() }
        await model.prepare()
        let earlierURL = try #require(model.preparedURLs.first)

        let retry = Task { await model.prepare(retryingFailures: true) }
        gate.cancelWhenStarted(retry)
        await retry.value

        #expect(model.outcome?.state == .cancelled)
        #expect(model.preparedURLs == [earlierURL])
        #expect(model.failedFiles.map(\.item.suggestedName) == [failedName])
        #expect(FileManager.default.fileExists(atPath: earlierURL.path))
        #expect(!FileManager.default.fileExists(atPath: retryURL.path))
    }

    @Test func cancellationDuringAWriteRemovesItsFileAndStopsTheBatch() async throws {
        let meetings = [summarizedMeeting("First"), summarizedMeeting("Second")]
        let firstName = try #require(MeetingBulkExport(meetings: meetings).exportItems().first?.suggestedName)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let gate = BlockingWorkGate()
        let model = MeetingBulkExportViewModel(meetings: meetings, writeFile: { item, _ in
            #expect(item.suggestedName == firstName)
            try Data("fixture".utf8).write(to: url)
            gate.block()
            #expect(Task.isCancelled)
            return url
        })
        let work = Task { await model.prepare() }
        gate.cancelWhenStarted(work)
        await work.value
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(model.files.isEmpty)
        #expect(model.outcome?.state == .cancelled)
    }

    @Test func cancellationBeforePreparationWritesNothing() async {
        let model = MeetingBulkExportViewModel(meetings: [summarizedMeeting("First")], writeFile: { _, _ in
            Issue.record("cancelled exports must not write")
            throw WriteFailure()
        })
        let work = Task { await model.prepare() }
        work.cancel()
        await work.value
        #expect(model.outcome?.state == .cancelled)
    }

    @Test func aCleanupFailureIsRecorded() async {
        let url = URL(fileURLWithPath: "/fixture/export.md")
        let fileSystem = FakeFileSystem()
        fileSystem.failRemoval(of: url)
        let capture = ReliabilityEventCapture()
        capture.install()
        defer { capture.uninstall() }
        let model = MeetingBulkExportViewModel(
            meetings: [summarizedMeeting("First")], writeFile: { _, _ in url }
        )
        await model.prepare()
        let id = model.outcome?.operationID

        model.discardPreparedFiles(fileSystem: fileSystem)

        #expect(model.files.isEmpty)
        #expect(fileSystem.removalAttempts == [url])
        #expect(capture.recorded.filter { $0.operationID == id }.last?.code == "cleanup_failed")
    }

    @Test func nothingExportableWritesNothing() async {
        let empty = Meeting(title: "Empty")
        context.insert(empty)
        let model = MeetingBulkExportViewModel(
            meetings: [empty],
            writeFile: { _, _ in
                Issue.record("nothing should be written")
                return URL(fileURLWithPath: "/tmp/x")
            }
        )
        #expect(!model.canPrepare)
        await model.prepare()
        #expect(model.outcome == nil)
    }

    @Test func copyAllPutsEveryMeetingOnThePasteboardAndConfirms() {
        let pasteboard = Pasteboard()
        let model = MeetingBulkExportViewModel(
            meetings: [summarizedMeeting("Kickoff"), summarizedMeeting("Retro")],
            copyToPasteboard: { pasteboard.copied.append($0) },
            copyConfirmation: .seconds(60)
        )
        model.copyAll()
        #expect(pasteboard.copied.count == 1)
        #expect(pasteboard.copied.first?.contains("Kickoff recap") == true)
        #expect(pasteboard.copied.first?.contains("Retro recap") == true)
        #expect(model.didCopy)
    }

    @Test func copyAllWithNothingExportableCopiesNothing() {
        let empty = Meeting(title: "Empty")
        context.insert(empty)
        let pasteboard = Pasteboard()
        let model = MeetingBulkExportViewModel(meetings: [empty], copyToPasteboard: { pasteboard.copied.append($0) })
        model.copyAll()
        #expect(pasteboard.copied.isEmpty)
        #expect(!model.didCopy)
    }

    @Test func theCopyConfirmationClearsItself() async throws {
        let model = MeetingBulkExportViewModel(
            meetings: [summarizedMeeting("Kickoff")],
            copyToPasteboard: { _ in },
            copyConfirmation: .milliseconds(10)
        )
        model.copyAll()
        #expect(model.didCopy)
        for _ in 0..<100 where model.didCopy {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(!model.didCopy)
    }
}
