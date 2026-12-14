//
//  TagManagementView.swift
//  Kurn
//
//  Settings screen for managing all user-defined tags: rename, recolor, merge,
//  delete. Deleting a tag detaches it from every meeting without deleting the
//  meetings themselves.
//

import SwiftData
import KurnCore
import SwiftUI

struct TagManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Tag.name) private var tags: [Tag]

    @State private var newTagName = ""
    @State private var editingTag: Tag?
    @State private var pendingDelete: Tag?
    @State private var mergeSource: Tag?
    /// Set when a tag create/delete/merge save fails, surfaced via `.errorAlert`.
    @State private var saveError: AppError?

    var body: some View {
        NavigationStack {
            List {
                // Flat rows with their own rounded surface (`swipeableCardRow`),
                // so a swiped tag moves as a whole card like the meetings list.
                listHeader(NSLocalizedString("tag.new", comment: "New tag"))
                HStack(spacing: 12) {
                    TextField(
                        NSLocalizedString("tag.name_placeholder", comment: "Tag name"),
                        text: $newTagName
                    )
                    .accessibilityIdentifier("tags.new_name")
                    .submitLabel(.done)
                    .onSubmit(createTag)
                    Button {
                        createTag()
                    } label: {
                        Text(NSLocalizedString("tag.add", comment: "Add"))
                    }
                    .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("tags.add")
                }
                .swipeableCardRow(position: .only)

                listHeader(NSLocalizedString("tag.title", comment: "Tags"))
                    .padding(.top, 16)
                if tags.isEmpty {
                    Text(NSLocalizedString("tag.empty", comment: "No tags yet"))
                        .foregroundStyle(Theme.textSecondary)
                        .swipeableCardRow(position: .only)
                } else {
                    ForEach(Array(tags.enumerated()), id: \.element.id) { index, tag in
                        tagRow(tag)
                            .swipeableCardRow(position: .init(index: index, count: tags.count))
                            .swipeActions(edge: .trailing) { tagSwipeActions(tag) }
                    }
                }
                Text(NSLocalizedString("tag.delete.message", comment: "Deleting removes from all meetings"))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 4)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 0, trailing: 20))
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .navigationTitle(NSLocalizedString("tag.manage", comment: "Manage Tags"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("common.done", comment: "Done")) { dismiss() }
                }
            }
        }
        .sheet(item: $editingTag) { tag in
            TagEditorView(tag: tag)
        }
        .sheet(item: $mergeSource) { source in
            TagMergeView(source: source, tags: tags) { target in
                merge(source: source, into: target)
            }
        }
        .kurnDialog(
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            iconSystemName: "trash.fill",
            iconTint: Theme.destructive,
            title: NSLocalizedString("tag.delete.confirm", comment: "Delete tag?"),
            message: NSLocalizedString("tag.delete.message", comment: "Removed from all meetings"),
            primaryTitle: NSLocalizedString("tag.delete", comment: "Delete"),
            primaryRole: .destructive,
            primaryAction: {
                if let tag = pendingDelete { deleteTag(tag) }
                pendingDelete = nil
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel"),
            secondaryAction: { pendingDelete = nil }
        )
        .errorAlert($saveError)
    }

    private func tagRow(_ tag: Tag) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color(hex: tag.colorHex))
                .frame(width: 10, height: 10)
            Text(tag.name)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Text("\(tag.meetings.count)")
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tags.row.\(tag.name)")
    }

    private func listHeader(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 4, trailing: 20))
    }

    /// Icon-only actions: a text label is squeezed to nothing at swipe width.
    /// The label stays for VoiceOver; each action has its own colour.
    @ViewBuilder
    private func tagSwipeActions(_ tag: Tag) -> some View {
        Button(role: .destructive) {
            pendingDelete = tag
        } label: {
            Label(NSLocalizedString("tag.delete", comment: "Delete"), systemImage: "trash")
                .labelStyle(.iconOnly)
        }
        .accessibilityIdentifier("tags.row.delete")
        Button {
            editingTag = tag
        } label: {
            Label(NSLocalizedString("tag.edit", comment: "Edit"), systemImage: "pencil")
                .labelStyle(.iconOnly)
        }
        .tint(Theme.info)
        Button {
            mergeSource = tag
        } label: {
            Label(NSLocalizedString("tag.merge", comment: "Merge"), systemImage: "arrow.merge")
                .labelStyle(.iconOnly)
        }
        .tint(Theme.success)
    }

    private func createTag() {
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).createTag(named: newTagName)
        } catch {
            saveError = error
        }
        newTagName = ""
    }

    private func deleteTag(_ tag: Tag) {
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).deleteTag(tag)
        } catch {
            saveError = error
        }
    }

    private func merge(source: Tag, into target: Tag) {
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).mergeTag(source, into: target)
        } catch {
            saveError = error
        }
        mergeSource = nil
    }
}

/// Inline editor for a tag's name and color.
struct TagEditorView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let tag: Tag

    @State private var name = ""
    @State private var colorHex = ""
    /// Set when saving the edited tag fails, so the failure surfaces.
    @State private var saveError: AppError?

    var body: some View {
        NavigationStack {
            Form {
                Section(NSLocalizedString("tag.name_placeholder", comment: "Name")) {
                    TextField(
                        NSLocalizedString("tag.name_placeholder", comment: "Tag name"),
                        text: $name
                    )
                }
                Section(NSLocalizedString("tag.color", comment: "Color")) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
                        ForEach(TagColorPalette.colors, id: \.self) { hex in
                            Button {
                                colorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 32, height: 32)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white, lineWidth: colorHex == hex ? 3 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(TagColorPalette.accessibleName(for: hex))
                            .accessibilityAddTraits(colorHex == hex ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle(NSLocalizedString("tag.edit", comment: "Edit Tag"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("common.save", comment: "Save")) { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                name = tag.name
                colorHex = tag.colorHex
            }
            .errorAlert($saveError)
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        tag.name = trimmed
        tag.colorHex = colorHex
        if let failure = modelContext.saveOrError() {
            saveError = failure
            return
        }
        dismiss()
    }
}

/// Sheet that lets the user pick a target tag to merge the source tag into.
struct TagMergeView: View {
    @Environment(\.dismiss) private var dismiss

    let source: Tag
    let tags: [Tag]
    let onMerge: (Tag) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(tags.filter { $0.persistentModelID != source.persistentModelID }) { tag in
                        Button {
                            onMerge(tag)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(Color(hex: tag.colorHex))
                                    .frame(width: 10, height: 10)
                                Text(tag.name)
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(
                        String(
                            format: NSLocalizedString("tag.merge_into", comment: "Merge into"),
                            source.name
                        )
                    )
                }
            }
            .navigationTitle(NSLocalizedString("tag.merge_title", comment: "Merge Tag"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "Cancel")) { dismiss() }
                }
            }
        }
    }
}
