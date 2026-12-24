import KurnCore
import KurnKnowledge
import SwiftData
import SwiftUI

/// Settings → Knowledge, "Whole library" (K8.5): how many entity pages are stored for the newest meetings, how many updates
/// wait for projection, and a button that brings the pages up to date. Reads counts only, never a claim.
struct KnowledgeLibraryStatusSection: View {
    private enum Phase: Equatable {
        case idle
        case loading
        case ready(KnowledgePageRows.Status)
        case updating
        case failed
    }

    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]
    @Environment(AppSettings.self) private var settings
    @Environment(KnowledgeCompilationCoordinator.self) private var coordinator
    @State private var phase: Phase = .idle

    private var libraryIDs: Set<UUID> {
        Set(meetings.filter { settings.knowledgeControls?.allows($0.id) == true }
            .prefix(KnowledgeSourceSet.libraryMaximumMeetings).map(\.id))
    }

    private var library: KnowledgeLibraryCoordinator { KnowledgeLibraryCoordinator(compilation: coordinator) }

    var body: some View {
        Section {
            // Nothing is read while Knowledge is off or no meeting is allowed, so there is no status to show.
            if phase != .idle {
                HStack {
                    Text(verbatim: statusText).accessibilityIdentifier("knowledge.settings.library.status")
                    if phase == .loading || phase == .updating { Spacer(); ProgressView() }
                }
            }
            Button { Task { await update() } } label: {
                Label(NSLocalizedString("knowledge.settings.library.update", comment: "Update library pages"),
                      systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(!settings.knowledgeEnabled || libraryIDs.isEmpty || phase == .updating || phase == .loading)
            .accessibilityIdentifier("knowledge.settings.library.update")
        } header: {
            Text(NSLocalizedString("knowledge.library.title", comment: "Whole library"))
        } footer: {
            Text(String(format: NSLocalizedString("knowledge.settings.library.detail", comment: "What the update does"),
                        KnowledgeSourceSet.libraryMaximumMeetings))
        }
        .task(id: "\(settings.knowledgeEnabled):\(libraryIDs.hashValue)") { await refresh() }
    }

    private var statusText: String {
        switch phase {
        case .idle, .loading:
            return NSLocalizedString("knowledge.settings.library.loading", comment: "Reading the library status")
        case .updating:
            return NSLocalizedString("knowledge.settings.library.updating", comment: "Updating pages")
        case .failed:
            return NSLocalizedString("knowledge.settings.library.failed", comment: "Status unavailable")
        case let .ready(status):
            let pages = knowledgeCountText("knowledge.count.page", status.storedPages)
            guard status.pendingRevisions > 0 else {
                return pages + " · " + NSLocalizedString("knowledge.settings.library.current", comment: "Nothing waiting")
            }
            let waiting = knowledgeCountText("knowledge.settings.library.waiting", status.pendingRevisions)
            return pages + " · " + waiting
                + (status.pendingIsEverything ? " · " + NSLocalizedString("knowledge.settings.library.all", comment: "Rebuilds every page") : "")
        }
    }

    private func refresh() async {
        guard settings.knowledgeEnabled, !libraryIDs.isEmpty else { phase = .idle; return }
        phase = .loading
        let ids = libraryIDs
        do {
            let status = try await library.status(meetingIDs: ids)
            guard !Task.isCancelled, settings.knowledgeEnabled else { return }
            phase = .ready(status)
        } catch is CancellationError {
            return
        } catch {
            phase = .failed
        }
    }

    private func update() async {
        let ids = libraryIDs
        guard settings.knowledgeEnabled, !ids.isEmpty else { return }
        phase = .updating
        do {
            try await library.publishPending(meetingIDs: ids)
        } catch is CancellationError {
            return
        } catch {
            phase = .failed
            return
        }
        await refresh()
    }
}
