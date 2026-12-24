//
//  MeetingBulkExportViewModel.swift
//  Kurn
//
//  Screen state behind `MeetingBulkExportView`: the export plan
//  (`MeetingBulkExport`) the controls edit, writing the files off the main
//  actor and retaining the results while the export sheet is open.
//

import Foundation
import KurnCore
import Observation

@MainActor
@Observable
final class MeetingBulkExportViewModel {
    typealias FileWriter = @Sendable (MeetingExportItem, ExportPageSize) throws -> URL

    /// The plan the toggles and pickers edit.
    var export: MeetingBulkExport
    struct File: Identifiable, Sendable {
        enum PreparationState: Sendable {
            case pending
            case ready(URL)
            case failed(FileWriteFailure)
        }

        enum FileWriteFailure: String, Sendable {
            case write = "write_failed"
            case diskFull = "storage_full"
        }

        let id: Int
        let item: MeetingExportItem
        var state: PreparationState = .pending

        var url: URL? {
            if case .ready(let url) = state { return url }
            return nil
        }

        var failure: FileWriteFailure? {
            if case .failed(let failure) = state { return failure }
            return nil
        }
    }

    private(set) var files: [File] = []
    private(set) var outcome: OperationOutcome?
    var isPreparing: Bool { outcome?.isRunning == true }
    var preparedURLs: [URL] { files.compactMap(\.url) }
    var failedFiles: [File] { files.filter { $0.failure != nil } }
    /// True for a moment after Copy All, so the button can confirm it.
    private(set) var didCopy = false

    @ObservationIgnored private let writeFile: FileWriter
    @ObservationIgnored private let copyToPasteboard: @MainActor (String) -> Void
    @ObservationIgnored private let pageSize: ExportPageSize
    @ObservationIgnored private let copyConfirmation: Duration

    init(
        meetings: [Meeting],
        writeFile: @escaping FileWriter = { try $0.writeTemporaryFile(pageSize: $1) },
        copyToPasteboard: @escaping @MainActor (String) -> Void = { MeetingPasteboard.copy($0) },
        pageSize: ExportPageSize = .preferred(forRegion: Locale.current.region?.identifier),
        copyConfirmation: Duration = .seconds(1.5)
    ) {
        export = MeetingBulkExport(meetings: meetings)
        self.writeFile = writeFile
        self.copyToPasteboard = copyToPasteboard
        self.pageSize = pageSize
        self.copyConfirmation = copyConfirmation
    }

    var canPrepare: Bool { files.isEmpty && !isPreparing && export.canExport }

    /// Everything exportable on the clipboard, grouped by meeting.
    func copyAll() {
        let text = export.clipboardText()
        guard !text.isEmpty else { return }
        copyToPasteboard(text)
        didCopy = true
        Task { [copyConfirmation] in
            try? await Task.sleep(for: copyConfirmation)
            self.didCopy = false
        }
    }

    /// A retry uses the same documents and file indexes as the original run.
    /// Successful files stay in place. Each attempt owns only its new files.
    func prepare(retryingFailures: Bool = false, fileSystem: any FileSystem = SystemFileSystem()) async {
        guard !isPreparing else { return }
        if !retryingFailures {
            guard canPrepare else { return }
            files = export.exportItems().enumerated().map { File(id: $0.offset, item: $0.element) }
        }
        let attempt = retryingFailures ? failedFiles : files
        guard !attempt.isEmpty else { return }

        let scope = OperationScope.begin("bulk_export")
        guard !Task.isCancelled else {
            finishCancellation(retryingFailures: retryingFailures, scope: scope)
            return
        }
        publishProgress(0, total: attempt.count, scope: scope)
        let writeFile = writeFile
        let pageSize = pageSize
        let work = Task.detached(priority: .userInitiated) { [weak self] in
            var results: [File] = []
            for var file in attempt {
                if Task.isCancelled { break }
                do {
                    file.state = .ready(try writeFile(file.item, pageSize))
                } catch is CancellationError {
                    return (results, true)
                } catch {
                    let failure = error as NSError
                    let diskFull = failure.domain == NSCocoaErrorDomain
                        && failure.code == CocoaError.fileWriteOutOfSpace.rawValue
                    file.state = .failed(diskFull ? .diskFull : .write)
                }
                results.append(file)
                await self?.publishProgress(results.count, total: attempt.count, scope: scope)
            }
            return (results, Task.isCancelled)
        }
        let (results, cancelled) = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        if cancelled || Task.isCancelled {
            Self.removeExports(results.compactMap(\.url), fileSystem: fileSystem, operationID: scope.id)
            finishCancellation(retryingFailures: retryingFailures, scope: scope)
            return
        }

        for file in results { files[file.id] = file }
        let failures = failedFiles.compactMap(\.failure)
        let tally = OperationOutcome.Tally(
            done: preparedURLs.count, failed: failures.count, reasons: failures.map(\.rawValue)
        )
        if let failure = failures.first {
            scope.fail(code: tally.done == 0 ? failure.rawValue : "partial", stage: "write")
        } else {
            scope.succeed(stage: "write")
        }
        outcome = .batch(scope.operation, tally: tally, operationID: scope.id, finishedAt: Date())
    }

    private func finishCancellation(retryingFailures: Bool, scope: OperationScope) {
        if !retryingFailures { files = [] }
        scope.cancel()
        outcome = OperationOutcome(
            operation: scope.operation, state: .cancelled, operationID: scope.id, finishedAt: Date()
        )
    }

    private func publishProgress(_ completed: Int, total: Int, scope: OperationScope) {
        outcome = OperationOutcome(
            operation: scope.operation, state: .running(step: nil, completed: completed, total: total),
            operationID: scope.id
        )
    }

    func discardPreparedFiles(fileSystem: any FileSystem = SystemFileSystem()) {
        Self.removeExports(preparedURLs, fileSystem: fileSystem, operationID: outcome?.operationID)
        if isPreparing {
            // The view cancels the attempt before leaving. Retain indexes
            // until the task settles, but relinquish the files we removed.
            for index in files.indices where files[index].url != nil { files[index].state = .pending }
        } else {
            files = []
            outcome = nil
        }
    }

    private static func removeExports(
        _ urls: [URL], fileSystem: any FileSystem, operationID: OperationID?
    ) {
        for url in urls {
            let directory = url.deletingLastPathComponent()
            let isExportDirectory = directory.lastPathComponent.hasPrefix(ExportTemporaryFile.directoryPrefix)
                && directory.deletingLastPathComponent().standardizedFileURL
                    == FileManager.default.temporaryDirectory.standardizedFileURL
            let cleanupURL = isExportDirectory ? directory : url
            do {
                try fileSystem.removeItem(at: cleanupURL)
            } catch {
                if let operationID {
                    ReliabilityLog.record(ReliabilityEvent(
                        operationID: operationID, operation: "bulk_export", stage: "cleanup",
                        outcome: .failed, code: "cleanup_failed"
                    ))
                }
            }
        }
    }
}
