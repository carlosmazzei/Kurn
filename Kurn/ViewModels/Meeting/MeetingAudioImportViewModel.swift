//
//  MeetingAudioImportViewModel.swift
//  Kurn
//
//  State for "Import audio" in a meeting's Audio tab: the Files picker, the
//  conversion in flight and its error. The view only renders this; importing is
//  `MeetingFileImporter`.
//

import Foundation
import KurnCore
import Observation
import SwiftData

@MainActor
@Observable
final class MeetingAudioImportViewModel {
    typealias MakeImporter = @MainActor (ModelContext, _ bitRate: Int) -> MeetingFileImporter

    var isShowingImporter = false
    private(set) var isImporting = false
    var error: AppError?

    @ObservationIgnored private let makeImporter: MakeImporter

    init(makeImporter: @escaping MakeImporter = { MeetingFileImporter(context: $0, bitRate: $1) }) {
        self.makeImporter = makeImporter
    }

    func requestImport() {
        guard !isImporting else { return }
        isShowingImporter = true
    }

    /// The Files picker's result: imports the chosen files into `meeting`,
    /// surfacing the first failure. A picker failure is reported the same way.
    func importPicked(
        _ result: Result<[URL], any Error>,
        into meeting: Meeting,
        context: ModelContext,
        bitRate: Int
    ) async {
        switch result {
        case .failure(let failure):
            error = .audioImportFailed(failure.localizedDescription)
        case .success(let urls):
            guard !urls.isEmpty, !isImporting else { return }
            isImporting = true
            let report = await makeImporter(context, bitRate).importFiles(from: urls, into: meeting)
            isImporting = false
            if let failure = report.firstFailure { error = failure }
        }
    }
}
