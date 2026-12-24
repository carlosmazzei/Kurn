//
//  MeetingShareSelection.swift
//  Kurn
//
//  Selection state and export planning behind `MeetingShareSelectionView`:
//  which summaries/transcripts are picked, in which format, and what
//  documents (and file names) that selection turns into. The view owns only
//  the side effects — pasteboard, temporary files, dismissal.
//

import Foundation
import KurnCore

@MainActor
struct MeetingShareSelection {
    typealias ExportItem = MeetingExportItem

    enum Scope: String, Identifiable {
        case meeting, summary

        var id: Self { self }
    }

    struct SourceFile: Identifiable, Sendable {
        enum SourceKind: CaseIterable, Hashable, Sendable {
            case recording, photo, attachment

            var title: String {
                switch self {
                case .recording: NSLocalizedString("detail.recordings", comment: "Recordings")
                case .photo: NSLocalizedString("detail.photos", comment: "Photos")
                case .attachment: NSLocalizedString("detail.attachments", comment: "Attachments")
                }
            }
        }

        struct SourceID: Hashable, Sendable {
            let kind: SourceKind
            let modelID: UUID
        }

        let modelID: UUID
        let kind: SourceKind
        let title: String
        let subtitle: String
        let url: URL

        var id: SourceID { SourceID(kind: kind, modelID: modelID) }

        var isAvailable: Bool {
            FileManager.default.isReadableFile(atPath: url.path)
                && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    static let combinedSeparator = "\n\n---\n\n"

    let meeting: Meeting
    var selectedSummaryIDs: Set<UUID>
    var selectedRecordingIDs: Set<UUID>
    private(set) var selectedSourceIDs: Set<SourceFile.SourceID> = []
    var format: MeetingExportFormat = .standard

    init(meeting: Meeting, preselectedSummary: Summary?, scope: Scope = .meeting) {
        self.meeting = meeting
        selectedSummaryIDs = preselectedSummary.map { [$0.id] } ?? []
        selectedRecordingIDs = scope == .meeting
            ? Set(Self.transcribedRecordings(in: meeting).map(\.recording.id))
            : []
    }

    var sortedSummaries: [Summary] {
        meeting.summaries.sorted { $0.createdAt > $1.createdAt }
    }

    /// Recordings with a transcript, numbered by their position among all of
    /// the meeting's recordings so "Recording N" matches the Recordings tab.
    var transcribedRecordings: [(index: Int, recording: Recording)] {
        Self.transcribedRecordings(in: meeting)
    }

    private static func transcribedRecordings(in meeting: Meeting) -> [(index: Int, recording: Recording)] {
        meeting.recordings
            .sorted { $0.recordedAt < $1.recordedAt }
            .enumerated()
            .filter { $0.element.isReadyForConsumption && $0.element.transcript != nil }
            .map { (index: $0.offset, recording: $0.element) }
    }

    var sourceFiles: [SourceFile] {
        let recordings = meeting.recordings.sorted { $0.recordedAt < $1.recordedAt }
        let ready = recordings.enumerated().filter { $0.element.isReadyForConsumption }
        let audio = ready.map { index, recording in
            SourceFile(modelID: recording.id, kind: .recording, title: Self.transcriptTitle(index: index),
                       subtitle: recording.recordedAt.meetingDisplay, url: recording.fileURL)
        }
        let photos = ready.flatMap { index, recording in
            recording.photos.sorted { $0.capturedAt < $1.capturedAt }.map { photo in
                SourceFile(modelID: photo.id, kind: .photo,
                           title: "\(Self.transcriptTitle(index: index)) · \(photo.capturedAt.clockDisplay)",
                           subtitle: photo.createdAt.meetingDisplay, url: photo.fileURL)
            }
        }
        let documents = meeting.sortedAttachments.map { attachment in
            SourceFile(modelID: attachment.id, kind: .attachment, title: attachment.displayName,
                       subtitle: attachment.detailsText, url: attachment.fileURL)
        }
        return (audio + photos + documents).filter {
            selectedSourceIDs.contains($0.id) || $0.isAvailable
        }
    }

    var selectionCount: Int { selectedSummaryIDs.count + selectedRecordingIDs.count + selectedSourceIDs.count }

    var hasDocumentSelection: Bool { !selectedSummaryIDs.isEmpty || !selectedRecordingIDs.isEmpty }

    var hasSelection: Bool { selectionCount > 0 }

    /// "Share" alone while nothing is selected, "Share (3)" otherwise. The
    /// count is parenthesised rather than written into the sentence so it
    /// needs no plural handling in any of the seven localizations.
    var shareButtonTitle: String {
        let share = NSLocalizedString("share.share_action", comment: "Share")
        return selectionCount > 0 ? "\(share) (\(selectionCount))" : share
    }

    func isSelected(_ summary: Summary) -> Bool { selectedSummaryIDs.contains(summary.id) }

    func isSelected(_ recording: Recording) -> Bool { selectedRecordingIDs.contains(recording.id) }

    func isSelected(_ source: SourceFile) -> Bool { selectedSourceIDs.contains(source.id) }

    mutating func toggle(_ source: SourceFile) {
        if selectedSourceIDs.remove(source.id) == nil { selectedSourceIDs.insert(source.id) }
    }

    func selectedSourceURLs() throws -> [URL] {
        let selected = sourceFiles.filter { selectedSourceIDs.contains($0.id) }
        guard selected.count == selectedSourceIDs.count,
              selected.allSatisfy(\.isAvailable) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return selected.map(\.url)
    }

    mutating func toggle(_ summary: Summary) {
        if selectedSummaryIDs.contains(summary.id) {
            selectedSummaryIDs.remove(summary.id)
        } else {
            selectedSummaryIDs.insert(summary.id)
        }
    }

    mutating func toggle(_ recording: Recording) {
        if selectedRecordingIDs.contains(recording.id) {
            selectedRecordingIDs.remove(recording.id)
        } else {
            selectedRecordingIDs.insert(recording.id)
        }
    }

    static func summaryTitle(for summary: Summary) -> String {
        let name = summary.templateName?.isEmpty == false
            ? summary.templateName!
            : NSLocalizedString("detail.summary.untitled", comment: "Summary")
        return "\(name) · \(summary.createdAt.shortTime)"
    }

    static func transcriptTitle(index: Int) -> String {
        String(format: NSLocalizedString("detail.recording_n", comment: ""), index + 1)
    }

    /// What a row's Copy button puts on the clipboard in the current format.
    func clipboardText(for summary: Summary) -> String {
        format.clipboardText(for: MeetingExport.summaryDocument(for: meeting, summary: summary))
    }

    func clipboardText(for recording: Recording) -> String {
        format.clipboardText(for: MeetingExport.transcriptDocument(for: meeting, recording: recording))
    }

    /// One export per selected item — summaries first (newest first), then
    /// transcripts in recording order — each with the file name the share
    /// sheet should suggest for it.
    func exportItems() -> [ExportItem] {
        var items: [ExportItem] = []
        for summary in sortedSummaries where selectedSummaryIDs.contains(summary.id) {
            let name = "\(meeting.title)-summary-\(summary.templateName ?? "\(items.count + 1)")"
            let document = MeetingExport.summaryDocument(for: meeting, summary: summary)
            items.append(ExportItem(suggestedName: name, document: document, format: format))
        }
        for entry in transcribedRecordings where selectedRecordingIDs.contains(entry.recording.id) {
            let name = "\(meeting.title)-transcript-\(entry.index + 1)"
            let document = MeetingExport.transcriptDocument(for: meeting, recording: entry.recording)
            items.append(ExportItem(suggestedName: name, document: document, format: format))
        }
        return items
    }

    /// Every selected export joined into a single clipboard payload; empty
    /// when nothing is selected.
    func combinedClipboardText() -> String {
        exportItems().map(\.clipboardText).joined(separator: Self.combinedSeparator)
    }
}
