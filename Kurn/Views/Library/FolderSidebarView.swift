//
//  FolderSidebarView.swift
//  Kurn
//
//  Drives the `LibrarySelection` shown by `MeetingsListView` — presented as a
//  sheet on compact width (from `MeetingsListView`'s toolbar) and as
//  `ContentView`'s persistent `NavigationSplitView` sidebar column on regular
//  width, both against the same
//  `Binding<LibrarySelection>`. The root level lists every built-in bucket
//  (All / Inbox / Favorites / Archive) and the user's root folders; tapping a
//  folder's row body selects it (and calls `dismiss()`, a no-op when this is
//  the sidebar column rather than a sheet), while tapping the trailing
//  chevron drills into its subfolders (with breadcrumb via the enclosing
//  NavigationStack). "+ New" always creates a folder at the level the user is
//  currently looking at. Deletion uses `.nullify`, so meetings only move back
//  to the Inbox — their audio, transcripts and summaries are preserved.
//

import SwiftData
import KurnCore
import SwiftUI

struct FolderSidebarView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Binding var selection: LibrarySelection
    /// When the sheet can drive the list's tag filter (`MeetingsListView`),
    /// the caller passes it here and a Tags section appears; `ContentView`'s
    /// iPad sidebar passes nil and the section stays hidden.
    var filter: Binding<MeetingFilter>? = nil
    /// The iPad sidebar column is always there, so it has nothing to close;
    /// only the sheet offers Done.
    var isSidebar = false

    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]
    @Query(filter: #Predicate<Folder> { $0.parent == nil }, sort: \Folder.createdAt)
    private var rootFolders: [Folder]
    @Query(sort: \SmartFolder.name) private var smartFolders: [SmartFolder]
    @Query(sort: \Tag.name) private var tags: [Tag]

    /// Chain of folders the user has drilled into, oldest first. Driven by
    /// `NavigationStack(path:)` so the system back gesture / button restores
    /// state automatically.
    @State private var path: [Folder] = []
    /// Set by the "+ New" button. Wraps the parent context (root or current
    /// drill-down folder) so the form knows where to insert the new folder.
    @State private var creating: NewFolderContext?
    @State private var editing: Folder?
    @State private var pendingDelete: Folder?
    @State private var showingAnalytics = false
    @State private var analyticsFolder: Folder?
    /// Set when deleting a folder fails to save, surfaced via `.errorAlert`.
    @State private var saveError: AppError?

    var body: some View {
        NavigationStack(path: $path) {
            rootContent
                .navigationDestination(for: Folder.self) { folder in
                    childrenContent(of: folder)
                }
        }
        .sheet(item: $creating) { ctx in
            FolderFormView(mode: .create(parent: ctx.parent))
        }
        .sheet(item: $editing) { folder in
            FolderFormView(mode: .edit(folder))
        }
        .sheet(isPresented: $showingAnalytics) {
            FolderAnalyticsView(folder: analyticsFolder, meetings: analyticsMeetings)
        }
        .kurnDialog(
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            iconSystemName: "archivebox.fill",
            iconTint: Theme.warning,
            title: NSLocalizedString("folder.delete.confirm", comment: "Delete folder?"),
            message: NSLocalizedString("folder.delete.message", comment: "Meetings go to Inbox"),
            primaryTitle: NSLocalizedString("folder.delete", comment: "Delete"),
            primaryRole: .destructive,
            primaryAction: {
                if let folder = pendingDelete { deleteFolder(folder) }
                pendingDelete = nil
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel"),
            secondaryAction: { pendingDelete = nil }
        )
        .errorAlert($saveError)
    }

    // MARK: - Root level

    private var rootContent: some View {
        List {
            // Flat rows with their own rounded surface (`swipeableCardRow`), so
            // a swiped folder moves as a whole card like the meetings list.
            Text(NSLocalizedString("folder.section.library", comment: "Library")).cardSectionHeader()
            let buckets = Array(MeetingsLibraryBucket.allCases)
            ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                bucketRow(bucket)
                    .swipeableCardRow(position: .init(index: index, count: buckets.count))
            }
            if !smartFolders.isEmpty {
                Text(NSLocalizedString("smart_folder.title", comment: "Smart Folders"))
                    .cardSectionHeader(topPadding: 16)
                ForEach(Array(smartFolders.enumerated()), id: \.element.id) { index, smartFolder in
                    smartFolderRow(smartFolder)
                        .swipeableCardRow(position: .init(index: index, count: smartFolders.count))
                }
            }
            folderSection(folders: rootFolders, parent: nil, topPadding: 16)
            if filter != nil, !tags.isEmpty {
                tagsSection
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(NSLocalizedString("meetings.bucket", comment: "Library"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    analyticsFolder = nil
                    showingAnalytics = true
                } label: {
                    Label(
                        NSLocalizedString("analytics.insights", comment: "Insights"),
                        systemImage: "chart.bar"
                    )
                }
                .tint(Theme.ink)
            }
            if !isSidebar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("common.done", comment: "Done")) { dismiss() }
                }
            }
        }
    }

    private var analyticsMeetings: [Meeting] {
        analyticsFolder?.meetings ?? meetings
    }

    // MARK: - Drilled-in level

    private func childrenContent(of parent: Folder) -> some View {
        List {
            folderSection(folders: parent.children.sorted(by: { $0.createdAt < $1.createdAt }),
                          parent: parent)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(parent.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    selection = .folder(parent.persistentModelID)
                    dismiss()
                } label: {
                    Label(
                        NSLocalizedString("folder.select_this", comment: "Select this folder"),
                        systemImage: "checkmark.circle"
                    )
                }
                .accessibilityLabel(NSLocalizedString("folder.select_this", comment: "Select this folder"))
            }
        }
    }

    // MARK: - Reusable folder section

    @ViewBuilder
    private func folderSection(folders: [Folder], parent: Folder?, topPadding: CGFloat = 0) -> some View {
        HStack {
            Text(parent == nil
                 ? NSLocalizedString("folder.section.folders", comment: "Folders")
                 : NSLocalizedString("folder.section.subfolders", comment: "Subfolders"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Button {
                creating = NewFolderContext(parent: parent)
            } label: {
                Text(NSLocalizedString("folder.new_short", comment: "New"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.link)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(NSLocalizedString("folder.new", comment: "New folder"))
            .accessibilityIdentifier(parent == nil ? "folders.new" : "folders.new_subfolder")
        }
        .padding(.top, topPadding)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 4, trailing: 20))
        if folders.isEmpty {
            Text(NSLocalizedString("folder.empty", comment: "No folders yet"))
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
                .swipeableCardRow(position: .only)
        } else {
            ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                folderRow(folder)
                    .swipeableCardRow(position: .init(index: index, count: folders.count))
                    .swipeActions(edge: .trailing) { folderSwipeActions(folder) }
            }
        }
    }

    // MARK: - Rows

    private func bucketRow(_ bucket: MeetingsLibraryBucket) -> some View {
        let isSelected = selection == .bucket(bucket)
        let count = meetings.lazy.filter { bucket.contains($0) }.count
        return Button {
            selection = .bucket(bucket)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: bucket.systemImage)
                    .frame(width: 26, alignment: .center)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
                Text(bucket.displayName)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(count)")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(Theme.link)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("library.bucket.\(bucket.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func smartFolderRow(_ smartFolder: SmartFolder) -> some View {
        let isSelected = selection == .smartFolder(smartFolder.id)
        let count = smartFolder.meetings(matching: meetings).count
        return Button {
            selection = .smartFolder(smartFolder.id)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: smartFolder.iconName)
                    .frame(width: 26, alignment: .center)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
                Text(smartFolder.name)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(count)")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(Theme.link)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Icon-only actions; the labels stay for VoiceOver.
    @ViewBuilder
    private func folderSwipeActions(_ folder: Folder) -> some View {
        Button(role: .destructive) {
            pendingDelete = folder
        } label: {
            Label(NSLocalizedString("folder.delete", comment: "Delete"), systemImage: "trash")
                .labelStyle(.iconOnly)
        }
        .accessibilityIdentifier("folders.row.delete")
        Button {
            editing = folder
        } label: {
            Label(NSLocalizedString("folder.rename", comment: "Edit"), systemImage: "pencil")
                .labelStyle(.iconOnly)
        }
        .tint(Theme.info)
    }

    private func folderRow(_ folder: Folder) -> some View {
        let isSelected = selection == .folder(folder.persistentModelID)
        let count = folder.meetings.count
        return HStack(spacing: 0) {
            Button {
                selection = .folder(folder.persistentModelID)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: folder.iconName)
                        .frame(width: 26, alignment: .center)
                        .foregroundStyle(Color(hex: folder.colorHex))
                        .accessibilityHidden(true)
                    Text(folder.name)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("\(count)")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(Theme.link)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("folders.row.\(folder.name)")

            Button { path.append(folder) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.leading, 10)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("folder.open_subfolders", comment: "Open subfolders"))
        }
        .contextMenu {
            Button {
                analyticsFolder = folder
                showingAnalytics = true
            } label: {
                Label(
                    NSLocalizedString("analytics.insights", comment: "Insights"),
                    systemImage: "chart.bar"
                )
            }
            Button {
                editing = folder
            } label: {
                Label(
                    NSLocalizedString("folder.rename", comment: "Edit"),
                    systemImage: "pencil"
                )
            }
            Button {
                creating = NewFolderContext(parent: folder)
            } label: {
                Label(
                    NSLocalizedString("folder.new_subfolder", comment: "New subfolder"),
                    systemImage: "folder.badge.plus"
                )
            }
            Divider()
            Button(role: .destructive) {
                pendingDelete = folder
            } label: {
                Label(
                    NSLocalizedString("folder.delete", comment: "Delete"),
                    systemImage: "trash"
                )
            }
        }
    }

    // MARK: - Tags

    /// Outlined chips of every tag; tapping one filters the list to that
    /// single tag and dismisses the sheet.
    private var tagsSection: some View {
        Group {
            Text(NSLocalizedString("tag.title", comment: "Tags")).cardSectionHeader(topPadding: 16)
            FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(tags) { tag in
                    tagChip(tag)
                }
            }
            .swipeableCardRow(position: .only)
        }
    }

    private func tagChip(_ tag: Tag) -> some View {
        let isSelected = filter?.wrappedValue.tagIDs == Set([tag.id])
        return Button {
            filter?.wrappedValue.tagIDs = [tag.id]
            dismiss()
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(hex: tag.colorHex))
                    .frame(width: 6, height: 6)
                Text(tag.name)
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textPrimary)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(Theme.link)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().strokeBorder(Theme.separator))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(tag.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Mutations

    private func deleteFolder(_ folder: Folder) {
        // Relationship rule is .nullify on both sides, so SwiftData detaches
        // child meetings and subfolders automatically.
        if selection == .folder(folder.persistentModelID) {
            selection = .bucket(.all)
        }
        // If the user is currently drilled into this folder, pop back so the
        // navigation stack does not point at a deleted model.
        path.removeAll { $0.persistentModelID == folder.persistentModelID }
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).deleteFolder(folder)
        } catch {
            saveError = error
        }
    }
}

/// Wrapper used to identify the parent context for a folder being created so
/// `sheet(item:)` can drive the create flow with a single state variable for
/// both root and subfolder cases.
private struct NewFolderContext: Identifiable {
    let id = UUID()
    let parent: Folder?
}
