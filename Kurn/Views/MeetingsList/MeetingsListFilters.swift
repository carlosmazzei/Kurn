import KurnCore
import SwiftUI

extension MeetingsListView {
    var hasListFilters: Bool { filter.isActive || quickFilter != .all }

    /// The quick chips, plus the short confirmation after a Smart Folder is saved from Filters.
    /// Filtering and sorting live in the list options menu, whose icon marks an active filter.
    var libraryFilterControls: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            quickChips
            if let savedSmartFolderName {
                Label(smartFolderSavedText(savedSmartFolderName), systemImage: "checkmark.circle")
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.bottom, Theme.Spacing.s)
                    .accessibilityIdentifier("meetings.filters.saved")
            }
        }
    }

    /// How long the Smart Folder confirmation stays before it leaves on its own.
    var savedSmartFolderDuration: Duration {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(UITestLaunchOptions.holdConfirmations) { return .seconds(60) }
        #endif
        return .seconds(4)
    }

    @ViewBuilder
    func libraryEmptyState(
        libraryIsEmpty: Bool, query: String, onClearSearch: @escaping () -> Void
    ) -> some View {
        if !query.isEmpty {
            VStack(spacing: Theme.Spacing.xs) {
                ContentUnavailableView.search(text: query)
                Button(action: onClearSearch) {
                    Text(NSLocalizedString("meetings.search.clear", comment: "Clear search"))
                        .frame(minHeight: Theme.Metrics.touchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("meetings.search.clear")
            }
        } else if libraryIsEmpty {
            FirstRecordingPrompt {
                saveError = RecordingActionButton.createAndBeginRecording(
                    context: modelContext, settings: settings, session: session
                )
            }
        } else if hasListFilters {
            ContentUnavailableView(
                NSLocalizedString("meetings.empty.filtered.title", comment: "No meetings match"),
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text(NSLocalizedString("meetings.empty.filtered.subtitle", comment: ""))
            )
        } else {
            ContentUnavailableView(
                NSLocalizedString("meetings.empty.scope", comment: "No meetings in this view"),
                systemImage: selectionSystemImage
            )
        }
    }

    func smartFolderSavedText(_ name: String) -> String {
        String(format: NSLocalizedString("smart_folder.saved", comment: "Smart folder saved"), name)
    }
}

func filterDuration(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds)
        .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 1))
}
