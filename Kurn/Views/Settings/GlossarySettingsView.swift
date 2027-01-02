//
//  GlossarySettingsView.swift
//  Kurn
//
//  The names, acronyms and products the person taught the app to spell, and
//  the sheet that adds, edits or deletes one.
//

import KurnCore
import SwiftUI

/// The way in from both modes of Transcription settings.
struct GlossaryLink: View {
    @Environment(AppSettings.self) private var settings
    /// On a page of cards rather than in a `Form`, which draws the row itself.
    var isCard = false

    var body: some View {
        NavigationLink {
            GlossarySettingsView()
        } label: {
            if isCard {
                row.kurnCard()
            } else {
                row
            }
        }
        .accessibilityIdentifier("settings.transcription.glossary")
    }

    private var row: some View {
        HStack(spacing: Theme.Spacing.m) {
            Text(NSLocalizedString("glossary.title", comment: "Glossary"))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Text(settings.glossary.glossary.terms.count, format: .number)
                .foregroundStyle(Theme.textSecondary)
            if isCard { DisclosureChevron() }
        }
        .contentShape(Rectangle())
    }
}

struct GlossarySettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var editing: GlossaryTerm?

    private var terms: [GlossaryTerm] { settings.glossary.glossary.terms }

    var body: some View {
        Form {
            Section {
                if terms.isEmpty {
                    Text(NSLocalizedString("glossary.empty", comment: "No glossary terms yet"))
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(terms) { term in
                    Button {
                        editing = term
                    } label: {
                        row(term)
                    }
                    .accessibilityIdentifier("glossary.row.\(term.term)")
                }
            } footer: {
                Text(NSLocalizedString("glossary.footer", comment: "When the glossary applies and where it goes"))
            }
        }
        .navigationTitle(NSLocalizedString("glossary.title", comment: "Glossary"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = GlossaryTerm(term: "")
                } label: {
                    Image(systemName: "plus")
                        .accessibilityLabel(NSLocalizedString("glossary.add", comment: "Add Term"))
                }
                .accessibilityIdentifier("glossary.add")
            }
        }
        .sheet(item: $editing) { term in
            NavigationStack { GlossaryTermEditor(original: term) }
        }
    }

    @ViewBuilder
    private func row(_ term: GlossaryTerm) -> some View {
        if term.variants.isEmpty {
            Text(term.term).foregroundStyle(Theme.textPrimary)
        } else {
            SettingsRowLabel(title: term.term, detail: term.variantsText)
                .foregroundStyle(Theme.textPrimary)
        }
    }
}

/// Adds the term when the glossary does not have it yet, else edits it.
private struct GlossaryTermEditor: View {
    let original: GlossaryTerm

    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var term: String
    @State private var variants: String
    @State private var showingDeleteConfirm = false
    @State private var saveError: AppError?

    init(original: GlossaryTerm) {
        self.original = original
        _term = State(initialValue: original.term)
        _variants = State(initialValue: original.variantsText)
    }

    private var draft: GlossaryTerm { GlossaryTerm(id: original.id, term: term, variantsText: variants) }
    private var conflict: GlossaryConflict? { settings.glossary.glossary.conflict(adding: draft) }
    private var isNew: Bool { !original.isValid }

    var body: some View {
        Form {
            Section {
                TextField(NSLocalizedString("glossary.term", comment: "Correct spelling"), text: $term)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("glossary.term")
            } header: {
                Text(NSLocalizedString("glossary.term", comment: "Correct spelling"))
            }
            Section {
                TextField(
                    NSLocalizedString("glossary.variants_placeholder", comment: "Forms separated by commas"),
                    text: $variants,
                    axis: .vertical
                )
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier("glossary.variants")
            } header: {
                Text(NSLocalizedString("glossary.variants", comment: "Misheard as"))
            } footer: {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    if let conflict {
                        Text(conflict.explanation)
                            .foregroundStyle(Theme.destructive)
                            .accessibilityIdentifier("glossary.conflict")
                    }
                    Text(NSLocalizedString("glossary.variants_footer", comment: "How misheard forms are replaced"))
                }
            }
            if !isNew {
                Section {
                    Button(NSLocalizedString("glossary.delete", comment: "Delete Term"), role: .destructive) {
                        showingDeleteConfirm = true
                    }
                    .accessibilityIdentifier("glossary.delete")
                }
            }
        }
        .navigationTitle(isNew
            ? NSLocalizedString("glossary.add", comment: "Add Term")
            : NSLocalizedString("glossary.edit", comment: "Edit Term"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(NSLocalizedString("common.cancel", comment: "Cancel")) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(NSLocalizedString("common.save", comment: "Save")) {
                    commit { try settings.glossary.save(draft) }
                }
                .inkProminent()
                .disabled(!draft.isValid || conflict != nil)
                .accessibilityIdentifier("glossary.save")
            }
        }
        .kurnDialog(
            isPresented: $showingDeleteConfirm,
            iconSystemName: "trash.fill",
            iconTint: Theme.destructive,
            title: NSLocalizedString("glossary.delete.confirm", comment: "Delete this term?"),
            message: original.term,
            primaryTitle: NSLocalizedString("glossary.delete", comment: "Delete Term"),
            primaryRole: .destructive,
            primaryAction: { commit { try settings.glossary.remove(id: original.id) } },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .errorAlert($saveError)
    }

    /// Closes only when the change is on disk.
    private func commit(_ change: () throws -> Void) {
        do {
            try change()
            dismiss()
        } catch {
            saveError = error as? AppError ?? .persistenceFailed(error.localizedDescription)
        }
    }
}

private extension GlossaryConflict {
    var explanation: String {
        switch self {
        case .duplicateTerm(let term):
            String(format: NSLocalizedString("glossary.conflict.duplicate", comment: "Term already listed"), term)
        case .formInUse(let form, let term):
            String(format: NSLocalizedString("glossary.conflict.form", comment: "Form belongs to another term"), form, term)
        }
    }
}
