//
//  MeetingsListView.swift
//  Kurn
//
//  Lists all meetings with a search field (full-text across titles, notes and
//  transcripts), a library selector that opens a sidebar drawer (built-in
//  buckets All / Inbox / Favorites / Archive plus user folders), date filters,
//  a configurable sort menu, status/summary chips, leading swipe for
//  favorite/archive, trailing swipe for delete, a long-press context menu
//  (favorite / archive / move to folder / rename / share / select / delete),
//  a selection mode for deleting or exporting several meetings at once (see
//  `MeetingsListSelectionMode.swift`), and entry points for creating a meeting
//  or opening settings.
//

import KurnCore
import SwiftData
import SwiftUI

struct MeetingsListView: View {
    // Several of the members below are deliberately non-private: the toolbar
    // content lives in `MeetingsListToolbar.swift`, and a `private` member is
    // not visible to an extension declared in another file.
    @Environment(\.modelContext) var modelContext
    @Environment(AppSettings.self) var settings
    @Environment(RecordingSessionController.self) var session
    /// Optional so test hosts without the environment object still work —
    /// same pattern `MeetingDetailView` uses.
    @Environment(MeetingDetailTabMemory.self) private var tabMemory: MeetingDetailTabMemory?
    @Query(sort: \Meeting.createdAt, order: .reverse) var meetings: [Meeting]
    @Query private var folders: [Folder]
    @Query(sort: \SmartFolder.name) private var smartFolders: [SmartFolder]

    /// The sheet the person opened. Not `private`: the `MeetingsList*` extensions set it.
    @State var presentedSheet: MeetingsListSheet?
    /// "Import audio" from the list: the picked files go to the same sheet a
    /// shared file does, which asks which meeting they belong to.
    @State var showingAudioImporter = false
    @State private var pendingDelete: Meeting?
    /// Pushed meeting detail (item-based so cards have no disclosure chevron).
    @State private var selectedMeeting: Meeting?
    @State private var savedCaptureMeetingID: UUID?
    /// Set by the context-menu "Share" action; presents `ActivityView`.
    @State private var shareItem: ShareItem?
    @State private var searchText = ""
    @State private var search = MeetingsListSearch()
    @State var filter = MeetingFilter()
    /// The quick chip layered over `filter` and `selection` (All / Favorites /
    /// No summary); app-local, never persisted.
    @State var quickFilter: MeetingQuickFilter = .all
    /// Owned by `ContentView`, not this view — on iPad-regular width the same
    /// binding also drives `FolderSidebarView`'s persistent `NavigationSplitView`
    /// sidebar column, so a folder tap
    /// there updates this list without a sheet round-trip. On compact width
    /// `ContentView` still owns the state, just with no sidebar column reading it.
    @Binding var selection: LibrarySelection
    var onShowLibrarySidebar: (() -> Void)?
    /// Meetings the Knowledge sheet opens on, for deterministic UI-test
    /// captures; empty in the app, where the person chooses them.
    var initialKnowledgeSourceIDs: Set<UUID> = []
    /// The meetings the library's Knowledge reader reads. Kept here so the choice outlasts the sheet.
    @State var knowledgeSourceIDs: Set<UUID> = []
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @State var savedSmartFolderName: String?
    /// Set when a favorite/archive/create/delete persistence op fails, so the
    /// failure surfaces instead of being dropped silently.
    @State var saveError: AppError?
    /// Selection mode: which meetings are picked for a bulk delete or export.
    @State var listSelection = MeetingListSelection()
    @State var pendingBulkDelete = false
    @AccessibilityFocusState var deleteFocus: DeleteFocus?
    enum DeleteFocus: Hashable {
        case meeting(UUID)
        case bulkDelete
        case listActions
    }

    var scope: MeetingsListScope {
        MeetingsListScope(
            selection: selection, quickFilter: quickFilter, filter: filter, folders: folders, smartFolders: smartFolders
        )
    }

    var filtered: [Meeting] {
        search.visible(scope.meetings(in: meetings), query: searchQuery, order: settings.meetingsSortOrder)
    }

    /// What a pass of the search depends on: the text, the meaning search, and a store saved while it is open.
    private struct SearchRequest: Hashable {
        var query: String
        var semantic: Bool
        var storeRevision: Int
    }

    private var searchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func toggleFavorite(_ meeting: Meeting) {
        meeting.isFavorite.toggle()
        saveError = modelContext.saveOrError()
    }

    private func toggleArchive(_ meeting: Meeting) {
        meeting.archivedAt = meeting.isArchived ? nil : Date()
        saveError = modelContext.saveOrError()
    }

    // Authentication is not this view's concern any more. The gate used to be a
    // branch here — `if isLocked { LockedRecordingsView } else { … }` — which
    // destroyed every sheet attached to the unlocked branch on each background
    // transition, so each new sheet became a choice between protecting content
    // and preserving the user's work. The cover now lives in a window above the
    // whole app (`securityCover(…)` in `KurnApp`), so presentations below can be
    // attached wherever reads best.
    /// Date sorts group `filtered` into one section per calendar day; title
    /// and duration sorts keep one flat section whose rows carry the date.
    private var usesDayGrouping: Bool {
        settings.meetingsSortOrder == .dateNewest || settings.meetingsSortOrder == .dateOldest
    }

    var body: some View {
        // Filter once per render: `filtered` walks the whole library.
        let visible = filtered
        List {
            // No chips on the true first-use empty state; they stay whenever
            // meetings exist but a filter/search/chip hides them all.
            if !meetings.isEmpty {
                libraryFilterControls
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.l, bottom: 0, trailing: Theme.Spacing.l))
            }

            if visible.isEmpty, search.isPending(searchQuery) {
                ProgressView(NSLocalizedString("meetings.search.pending", comment: "Searching transcripts"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.xl)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if visible.isEmpty {
                libraryEmptyState(libraryIsEmpty: meetings.isEmpty, query: searchQuery) { searchText = "" }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if usesDayGrouping {
                // Flat rows, not `Section`s: a plain list pins section headers,
                // and the day title is just another row that scrolls away.
                let daySections = DaySections.group(visible, date: { $0.createdAt })
                ForEach(Array(daySections.enumerated()), id: \.element.day) { index, section in
                    dayHeader(for: section.day)
                        .padding(.top, index == 0 ? 0 : Theme.Spacing.l)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.screen, bottom: 0, trailing: Theme.Spacing.screen))
                    ForEach(Array(section.items.enumerated()), id: \.element.id) { itemIndex, meeting in
                        meetingRow(
                            meeting,
                            showsDate: false,
                            position: .init(index: itemIndex, count: section.items.count)
                        )
                    }
                }
            } else {
                ForEach(Array(visible.enumerated()), id: \.element.id) { itemIndex, meeting in
                    meetingRow(
                        meeting,
                        showsDate: true,
                        position: .init(index: itemIndex, count: visible.count)
                    )
                }
            }
        }
        // Each row draws its own rounded surface (`MeetingRowBackground`) so a
        // swiped card moves whole; the system's grouped section mask does not.
        .listStyle(.plain)
        // Search field sits flush above the chips.
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .kurnPageBackground()
        .navigationTitle(listSelection.navigationTitle(visible: visible))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: Text(NSLocalizedString("meetings.search", comment: "Search recordings…"))
        )
        .textInputAutocapitalization(.never)
        .toolbar { listToolbar }
        .hostsRecordingMiniBar()
        .sheet(item: $presentedSheet, content: sheetContent)
        .navigationDestination(item: $selectedMeeting) { meeting in
            MeetingDetailView(meeting: meeting, showSavedCapture: savedCaptureMeetingID == meeting.id)
        }
        .onChange(of: selectedMeeting?.id) { _, id in
            if savedCaptureMeetingID != id { savedCaptureMeetingID = nil }
        }
        .sheet(item: $shareItem) { item in
            ActivityView(items: item.urls)
        }
        .listAudioImporter(isPresented: $showingAudioImporter) { saveError = $0 }
        .task(id: initialKnowledgeSourceIDs) {
            guard !initialKnowledgeSourceIDs.isEmpty else { return }
            knowledgeSourceIDs = initialKnowledgeSourceIDs
            presentedSheet = .knowledge
        }
        .onChange(of: settings.knowledgeEnabled) { _, enabled in
            if !enabled { knowledgeSourceIDs = [] }
        }
        // A kept capture opens its meeting on the Audio tab:
        // pushed from here when the detail isn't already on screen, and
        // switched live through the tab memory when it is.
        .onChange(of: session.lastCapture?.meeting.id) { _, _ in
            guard let (meeting, needsRecovery) = session.consumeLastCapture() else { return }
            savedCaptureMeetingID = needsRecovery ? nil : meeting.id
            tabMemory?.set(.recordings, for: meeting.id)
            if selectedMeeting?.id != meeting.id {
                selectedMeeting = meeting
            }
            if !needsRecovery {
                AccessibilityNotification.Announcement(
                    NSLocalizedString("recorder.saved_announcement", comment: "Announced when a recording finishes saving")
                ).post()
            }
        }
        .task(id: SearchRequest(query: searchQuery, semantic: settings.semanticSearchEnabled, storeRevision: search.storeRevision)) {
            await search.run(query: searchQuery, scope: Set(scope.meetings(in: meetings).map(\.id)), container: modelContext.container,
                             semantic: settings.semanticSearchEnabled)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave).receive(on: RunLoop.main)) { _ in
            Task { await search.storeChanged() }
        }
        .task(id: savedSmartFolderName) {
            guard savedSmartFolderName != nil else { return }
            do { try await Task.sleep(for: savedSmartFolderDuration) } catch { return }
            savedSmartFolderName = nil
        }
        .meetingDeleteDialog(
            pending: $pendingDelete,
            onConfirm: deleteMeeting,
            onCancel: { deleteFocus = .meeting($0.id) }
        )
        .bulkDeleteDialog(
            isPresented: $pendingBulkDelete,
            count: listSelection.selected(from: visible).count,
            onConfirm: deleteSelectedMeetings,
            onCancel: { deleteFocus = .bulkDelete }
        )
        .errorAlert($saveError)
    }

    private func share(_ meeting: Meeting) {
        guard let url = try? MeetingExport.temporaryFile(for: meeting, summary: meeting.latestSummary) else { return }
        shareItem = ShareItem(urls: [url])
    }
}

// MARK: - Subviews (kept out of the struct body to stay under the linter limit)

extension MeetingsListView {

    /// Wrap whole chips when larger text or translated labels need more room.
    var quickChips: some View {
        FlowLayout(horizontalSpacing: Theme.Spacing.s, verticalSpacing: Theme.Spacing.s) {
            ForEach(MeetingQuickFilter.allCases) { option in
                FilterChip(
                    title: option.title,
                    isSelected: quickFilter == option
                ) {
                    quickFilter = option
                }
            }
        }
    }

    /// Day-grouped lists omit the date from each row (the header carries it);
    /// flat sorts pass `showsDate` so the metadata line leads with it.
    func meetingRow(
        _ meeting: Meeting,
        showsDate: Bool,
        position: MeetingRowPosition
    ) -> some View {
        Button {
            if !listSelection.handleTap(on: meeting.id) { selectedMeeting = meeting }
        } label: {
            selectableCard(for: meeting, showsDate: showsDate)
                .padding(.horizontal, MeetingRowBackground.sideMargin + Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.m)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(MeetingCard(meeting: meeting, showsDate: showsDate).accessibilitySummary)
        .accessibilityAddTraits(listSelection.isSelected(meeting.id) ? .isSelected : [])
        .accessibilityIdentifier("meetingCard")
        .accessibilityFocused($deleteFocus, equals: .meeting(meeting.id))
        .listRowBackground(MeetingRowBackground(position: position))
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets())
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button { toggleFavorite(meeting) } label: {
                Label(
                    meeting.isFavorite
                        ? NSLocalizedString("meetings.unfavorite", comment: "Unfavorite")
                        : NSLocalizedString("meetings.favorite", comment: "Favorite"),
                    systemImage: meeting.isFavorite ? "star.slash" : "star"
                )
            }
            .tint(Theme.warning)
            Button { toggleArchive(meeting) } label: {
                Label(
                    meeting.isArchived
                        ? NSLocalizedString("meetings.unarchive", comment: "Unarchive")
                        : NSLocalizedString("meetings.archive", comment: "Archive"),
                    systemImage: meeting.isArchived ? "tray.and.arrow.up" : "archivebox"
                )
            }
            .tint(Theme.info)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { pendingDelete = meeting } label: {
                Label(NSLocalizedString("common.delete", comment: "Delete"), systemImage: "trash")
            }
        }
        .contextMenu { meetingContextMenu(meeting) }
    }

    /// Long-press menu: favourite, rename, tags, move, share, archive, delete.
    /// Select is deliberately absent — it lives in the ⋯ toolbar menu.
    @ViewBuilder
    private func meetingContextMenu(_ meeting: Meeting) -> some View {
        Button { toggleFavorite(meeting) } label: {
            Label(
                meeting.isFavorite
                    ? NSLocalizedString("meetings.unfavorite", comment: "Unfavorite")
                    : NSLocalizedString("meetings.favorite", comment: "Favorite"),
                systemImage: meeting.isFavorite ? "star.slash" : "star"
            )
        }
        Button { presentedSheet = .rename(meeting) } label: {
            Label(
                NSLocalizedString("meetings.rename", comment: "Rename"),
                systemImage: "pencil"
            )
        }
        Button { presentedSheet = .tag(meeting) } label: {
            Label(
                NSLocalizedString("meetings.tag.edit", comment: "Edit tags"),
                systemImage: "tag"
            )
        }
        Button { presentedSheet = .move(meeting) } label: {
            Label(
                NSLocalizedString("folder.move_to", comment: "Move to folder"),
                systemImage: "folder"
            )
        }
        Button { share(meeting) } label: {
            Label(
                NSLocalizedString("detail.share", comment: "Share"),
                systemImage: "square.and.arrow.up"
            )
        }
        Divider()
        Button { toggleArchive(meeting) } label: {
            Label(
                meeting.isArchived
                    ? NSLocalizedString("meetings.unarchive", comment: "Unarchive")
                    : NSLocalizedString("meetings.archive", comment: "Archive"),
                systemImage: meeting.isArchived ? "tray.and.arrow.up" : "archivebox"
            )
        }
        Button(role: .destructive) { pendingDelete = meeting } label: {
            Label(
                NSLocalizedString("common.delete", comment: "Delete"),
                systemImage: "trash"
            )
        }
    }

    private func dayHeader(for day: Date) -> some View {
        let header = MeetingDayTitle(day: day)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(header.title)
                .font(Theme.title3)
                // insetGrouped headers default to grey uppercase; the prototype
                // wants bold ink + a grey date line.
                .foregroundStyle(Theme.textPrimary)
            if let subtitle = header.subtitle {
                Text(subtitle)
                    .font(Theme.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .textCase(nil)
        .padding(.bottom, Theme.Spacing.label)
        .accessibilityAddTraits(.isHeader)
    }
}
