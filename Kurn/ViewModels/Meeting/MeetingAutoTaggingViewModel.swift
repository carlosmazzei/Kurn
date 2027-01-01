import Foundation
import KurnCore
import Observation
import SwiftData

/// "Suggest tags" on a meeting: asks the model, holds the suggestion until it is reviewed, and applies what was kept.
@MainActor
@Observable
final class MeetingAutoTaggingViewModel {
    private(set) var isRunning = false
    /// Waiting to be reviewed in `AutoTagConfirmView`.
    var suggestion: AutoTaggingService.Suggestion?
    var error: AppError?

    @ObservationIgnored private let service: AutoTaggingService

    init(service: AutoTaggingService = AutoTaggingService()) {
        self.service = service
    }

    @discardableResult
    func suggest(for meeting: Meeting, context: ModelContext, provider: AIProvider, model: String) -> Task<Void, Never>? {
        guard !isRunning else { return nil }
        isRunning = true
        let tags = (try? context.fetch(FetchDescriptor<Kurn.Tag>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let available = tags.map { AutoTaggingService.TagInput(id: $0.id, name: $0.name) }
        let title = meeting.title
        let transcript = meeting.recordings.compactMap { $0.transcript?.plainText }.joined(separator: "\n")
        let scope = OperationScope.begin("auto_tagging", subject: OperationLogStore.reference(for: meeting.id))
        return Task {
            defer { isRunning = false }
            do {
                suggestion = try await service.suggestTags(
                    meetingTitle: title, transcript: transcript, availableTags: available, provider: provider, model: model
                )
                scope.succeed()
            } catch is CancellationError {
                scope.cancel()
            } catch let failure {
                scope.fail(code: failure.publicLogCode)
                AppLog.ui.atError.error("Auto-tagging failed code=\(failure.publicLogCode, privacy: .public)")
                error = .autoTaggingFailed(failure.localizedDescription)
            }
        }
    }

    /// Adds what was kept to the meeting, making the new tags and skipping those it already has.
    func apply(_ accepted: AutoTaggingService.Suggestion, to meeting: Meeting, context: ModelContext) {
        do throws(AppError) {
            try MeetingLibrary(context: context).applyTags(ids: accepted.tagIDs, newNames: accepted.newTagNames, to: meeting)
        } catch {
            self.error = error
        }
        suggestion = nil
    }
}
