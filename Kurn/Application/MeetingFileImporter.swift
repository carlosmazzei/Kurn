//
//  MeetingFileImporter.swift
//  Kurn
//
//  Brings the files another app shared into Kurn (or a Files pick) into a
//  meeting, sending each to the importer for its kind: audio becomes a
//  recording segment, a PDF an attachment.
//

import Foundation
import KurnCore
import SwiftData
import UniformTypeIdentifiers

/// What a file handed to the app is, decided by its extension.
enum ImportableFileKind: Equatable, Sendable {
    case document
    case audio

    init?(url: URL) {
        guard url.isFileURL,
              let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if type.conforms(to: .pdf) {
            self = .document
        } else if type.conforms(to: .audio) {
            self = .audio
        } else {
            return nil
        }
    }
}

@MainActor
struct MeetingFileImporter {
    /// How many files went in, and the first failure among the others.
    struct Report {
        var importedCount = 0
        var firstFailure: AppError?
    }

    private let library: MeetingLibrary
    private let attachments: MeetingAttachmentImporter
    private let audio: MeetingAudioImporter
    private let recordEvent: @Sendable (ReliabilityEvent) -> Void

    init(
        library: MeetingLibrary,
        attachments: MeetingAttachmentImporter,
        audio: MeetingAudioImporter,
        recordEvent: @escaping @Sendable (ReliabilityEvent) -> Void = ReliabilityLog.record
    ) {
        self.library = library
        self.attachments = attachments
        self.audio = audio
        self.recordEvent = recordEvent
    }

    init(context: ModelContext, bitRate: Int) {
        let library = MeetingLibrary(context: context)
        self.init(
            library: library,
            attachments: MeetingAttachmentImporter(library: library),
            audio: MeetingAudioImporter(library: library, bitRate: bitRate)
        )
    }

    /// Imports every file in `sources` into `meeting`, carrying on past a file
    /// that fails so one bad file does not cost the others.
    func importFiles(from sources: [URL], into meeting: Meeting) async -> Report {
        var report = Report()
        for source in sources {
            do throws(AppError) {
                if ImportableFileKind(url: source) == .audio {
                    try await audio.importAudio(from: source, into: meeting)
                } else {
                    // The PDF importer is also what refuses anything else.
                    try await attachments.importPDF(from: source, into: meeting)
                }
                report.importedCount += 1
            } catch {
                if report.firstFailure == nil { report.firstFailure = error }
            }
            if Task.isCancelled { break }
        }
        return report
    }

    /// Imports `sources` into a meeting created for them and named after the
    /// first file. The meeting is deleted again when none of the files made it
    /// in, so a failed share leaves no empty meeting behind; it is `nil` in the
    /// result then. A failed deletion returns the retained meeting and reports
    /// the compensation failure instead.
    func importFilesIntoNewMeeting(from sources: [URL]) async -> (meeting: Meeting?, report: Report) {
        let title = sources.first.map { $0.deletingPathExtension().lastPathComponent } ?? ""
        let meeting: Meeting
        do throws(AppError) {
            meeting = try library.createMeeting(title: title)
        } catch {
            return (nil, Report(firstFailure: error))
        }
        var report = await importFiles(from: sources, into: meeting)
        guard report.importedCount == 0 else { return (meeting, report) }
        do throws(AppError) {
            try library.discardNewMeeting(meeting)
            return (nil, report)
        } catch {
            recordEvent(ReliabilityEvent(
                operationID: OperationID(), operation: "file_import", stage: "rollback",
                outcome: .failed, elapsedSeconds: 0, code: "rollback_failed"
            ))
            report.firstFailure = error
            return (meeting, report)
        }
    }
}
