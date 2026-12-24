//
//  AttachToMeetingViewModel.swift
//  Kurn
//
//  State for `AttachToMeetingView`, the sheet a PDF or audio file shared from
//  another app opens on: the search over meetings, the import in flight, its
//  error, and which meeting the files went into. The use cases themselves are
//  `MeetingFileImporter`'s (`importFiles`, and `importFilesIntoNewMeeting`
//  for "New meeting"); this only sequences them and keeps what the view shows.
//

import Foundation
import KurnCore
import Observation
import SwiftData

@MainActor
@Observable
final class AttachToMeetingViewModel {
    let files: [URL]
    var searchText = ""
    private(set) var isImporting = false
    var error: AppError?
    /// Title of the meeting the files went into, once at least one has.
    private(set) var attachedMeetingTitle: String?

    @ObservationIgnored private let importer: MeetingFileImporter

    init(files: [URL], importer: MeetingFileImporter) {
        self.files = files
        self.importer = importer
    }

    convenience init(files: [URL], modelContext: ModelContext, bitRate: Int) {
        self.init(files: files, importer: MeetingFileImporter(context: modelContext, bitRate: bitRate))
    }

    /// Whether any of the files is audio, which changes what the sheet promises.
    var includesAudio: Bool { files.contains { ImportableFileKind(url: $0) == .audio } }

    var isFinished: Bool { attachedMeetingTitle != nil }

    /// The meetings matching the search, in the order given — the same match
    /// the meetings list uses (title, notes, transcript).
    func matchingMeetings(_ meetings: [Meeting]) -> [Meeting] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return meetings }
        return meetings.filter { $0.matches(search: query) }
    }

    func attach(to meeting: Meeting) async {
        guard !isImporting else { return }
        isImporting = true
        let report = await importer.importFiles(from: files, into: meeting)
        isImporting = false
        finish(meetingTitle: report.importedCount > 0 ? meeting.title : nil, failure: report.firstFailure)
    }

    func attachToNewMeeting() async {
        guard !isImporting else { return }
        isImporting = true
        let (meeting, report) = await importer.importFilesIntoNewMeeting(from: files)
        isImporting = false
        finish(meetingTitle: report.importedCount > 0 ? meeting?.title : nil, failure: report.firstFailure)
    }

    private func finish(meetingTitle: String?, failure: AppError?) {
        if let meetingTitle { attachedMeetingTitle = meetingTitle }
        error = failure
    }
}
