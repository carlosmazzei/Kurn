import Foundation
import KurnCore
import KurnKnowledge
import Observation

@MainActor @Observable
final class KnowledgeSettingsViewModel {
    enum SettingsAction: Hashable { case preview, coverage, pages }
    struct SettingsOperations {
        var preview: @MainActor (Set<UUID>, Bool) async throws -> KnowledgeBackfillPlan
        var coverage: @MainActor (Set<UUID>) async throws -> KnowledgeScopedMaintenanceReport
        var pages: @MainActor (Set<UUID>) async throws -> Void
    }
    private(set) var plan: KnowledgeBackfillPlan?
    private(set) var coverage: KnowledgeScopedMaintenanceReport?
    private(set) var isBusy = false
    /// The action in flight, so its own row can show a spinner instead of a silent wait.
    private(set) var runningAction: SettingsAction?
    /// Set once "Rebuild saved pages" finished for the current selection, so the result stays visible.
    private(set) var pagesRebuilt = false
    private(set) var isDeletingCorpus = false
    private(set) var corpusDeleted = false
    var error: AppError?
    @ObservationIgnored private var requestID = UUID()

    func invalidate() {
        requestID = UUID()
        plan = nil; coverage = nil; error = nil; isBusy = false; runningAction = nil; pagesRebuilt = false
    }

    func perform(_ action: SettingsAction, meetingIDs: Set<UUID>, rebuild: Bool, settings: AppSettings, operations: SettingsOperations) async {
        guard !Task.isCancelled else { return }
        invalidate()
        let request = requestID
        guard settings.knowledgeEnabled, let controls = settings.knowledgeControls,
              !meetingIDs.isEmpty, meetingIDs.count <= KnowledgeSourceSet.maximumMeetings, meetingIDs.allSatisfy(controls.allows) else { reportError(); return }
        isBusy = true
        runningAction = action
        defer { if requestID == request { isBusy = false; runningAction = nil } }
        do {
            switch action {
            case .preview:
                let result = try await operations.preview(meetingIDs, rebuild)
                guard current(request, controls: controls, settings: settings) else { return }
                guard result.controls == controls, result.read.meetingIDs == meetingIDs,
                      result.read.sources.count == meetingIDs.count else { reportError(); return }
                plan = result
            case .coverage:
                let result = try await operations.coverage(meetingIDs)
                guard current(request, controls: controls, settings: settings) else { return }
                guard result.scope == "workspace", result.sources.count == meetingIDs.count,
                      Set(result.sources.map(\.meetingID)) == meetingIDs else { reportError(); return }
                coverage = result
            case .pages:
                try await operations.pages(meetingIDs)
                guard current(request, controls: controls, settings: settings) else { return }
                pagesRebuilt = true
            }
        } catch { if current(request, controls: controls, settings: settings) { reportError() } }
    }

    /// "Delete Knowledge": the authorization and the durable, resumable purge are
    /// the caller's. A repeated tap while one runs is ignored; a cancelled one
    /// reports nothing, since its tombstone resumes it.
    func deleteCorpus(authorize: @MainActor () async -> Bool, delete: @MainActor () async throws -> Void) async {
        guard !isDeletingCorpus else { return }
        isDeletingCorpus = true
        defer { isDeletingCorpus = false }
        guard await authorize() else { return }
        invalidate()
        corpusDeleted = false
        do {
            try await delete()
            corpusDeleted = true
        } catch is CancellationError {
        } catch {
            self.error = .persistenceFailed(NSLocalizedString("knowledge.settings.delete_failed", comment: "Knowledge deletion failed"))
        }
    }

    func reportError() { error = .resourceUnavailable(NSLocalizedString("knowledge.settings.failed", comment: "Knowledge operation failed")) }

    private func current(_ request: UUID, controls: KnowledgeControls, settings: AppSettings) -> Bool {
        requestID == request && !Task.isCancelled && settings.knowledgeEnabled && settings.knowledgeControls == controls
    }
}
