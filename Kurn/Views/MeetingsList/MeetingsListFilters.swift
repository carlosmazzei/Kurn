import KurnCore
import SwiftUI

extension MeetingsListView {
    var hasListFilters: Bool { filter.isActive || quickFilter != .all }

    var libraryFilterControls: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            quickChips
            if !listSelection.isActive {
                // Keep labels whole when the sidebar changes the list width.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Spacing.m) { filterActions }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 0) { filterActions }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(Theme.footnoteEmphasized)
                .buttonStyle(.borderless)
            }
            if filter.isActive {
                Text(activeFilterSummary)
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("meetings.filters.summary")
                if !listSelection.isActive {
                    Button { showingSmartFolderSave = true } label: {
                        Label(
                            NSLocalizedString("smart_folder.save", comment: "Save as Smart Folder"),
                            systemImage: "sparkles.square.fill.on.square"
                        )
                        .font(Theme.footnoteEmphasized)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("meetings.filters.save")
                }
            }
            if let savedSmartFolderName {
                Label(smartFolderSavedText(savedSmartFolderName), systemImage: "checkmark.circle")
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("meetings.filters.saved")
            }
        }
    }

    @ViewBuilder
    private var filterActions: some View {
        Button { showingFilterBar = true } label: {
            Label(inlineFilterTitle, systemImage: "line.3.horizontal.decrease")
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("meetings.filters.inline")

        Menu {
            sortPicker
        } label: {
            Label(settings.meetingsSortOrder.displayName, systemImage: "arrow.up.arrow.down")
                .labelStyle(.titleAndIcon)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(
            "\(NSLocalizedString("meetings.sort", comment: "Sort")), \(settings.meetingsSortOrder.displayName)"
        ))
        .accessibilityIdentifier("meetings.sort.inline")

        if hasListFilters {
            Button {
                filter = MeetingFilter()
                quickFilter = .all
            } label: {
                Text(NSLocalizedString("filter.clear", comment: "Clear filters"))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("meetings.filters.clear")
        }
    }

    @ViewBuilder
    func libraryEmptyState(
        libraryIsEmpty: Bool, query: String, onClearSearch: @escaping () -> Void
    ) -> some View {
        if !query.isEmpty {
            VStack(spacing: 4) {
                ContentUnavailableView.search(text: query)
                Button(action: onClearSearch) {
                    Text(NSLocalizedString("meetings.search.clear", comment: "Clear search"))
                        .frame(minHeight: 44)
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

    private var inlineFilterTitle: String {
        let title = NSLocalizedString("filter.title", comment: "Filters")
        return filter.isActive ? "\(title) (\(filter.activeCount))" : title
    }

    private var activeFilterSummary: String {
        var values: [String] = []
        if filter.dateRange != .all { values.append(filter.dateRange.title) }
        if !filter.tagIDs.isEmpty {
            values.append("\(NSLocalizedString("filter.tags", comment: "Tags")) (\(filter.tagIDs.count))")
        }
        let statuses = TranscriptionStatus.allCases.filter { filter.statuses.contains($0) }
        if !statuses.isEmpty {
            values.append(statuses.map(\.displayName).formatted(.list(type: .or)))
        }
        if let hasSummary = filter.hasSummary {
            values.append(hasSummary
                ? NSLocalizedString("filter.with_summary", comment: "With summary")
                : NSLocalizedString("filter.without_summary", comment: "Without summary"))
        }
        if let min = filter.minDuration {
            values.append("\(NSLocalizedString("filter.longer_than", comment: "Longer than")) \(filterDuration(min))")
        }
        if let max = filter.maxDuration {
            values.append("\(NSLocalizedString("filter.shorter_than", comment: "Shorter than")) \(filterDuration(max))")
        }
        return values.joined(separator: " · ")
    }

    func smartFolderSavedText(_ name: String) -> String {
        String(format: NSLocalizedString("smart_folder.saved", comment: "Smart folder saved"), name)
    }
}

func filterDuration(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds)
        .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 1))
}
