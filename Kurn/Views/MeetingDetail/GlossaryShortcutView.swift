//
//  GlossaryShortcutView.swift
//  Kurn
//
//  Teaches the glossary a word of a transcript line: tap what was misheard,
//  write it right, and optionally correct the meeting on screen too.
//

import KurnCore
import SwiftData
import SwiftUI

struct GlossaryShortcutView: View {
    /// Corrects the meeting the line belongs to.
    private let onCorrectMeeting: (GlossaryTerm) throws -> Void
    private let line: GlossaryWords

    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Speaker> { $0.name != "" }) private var namedSpeakers: [Speaker]
    @State private var selection: ClosedRange<Int>?
    /// Filled by the words tapped, and editable for what a tap cannot say.
    @State private var forms = ""
    @State private var spelling = ""
    @State private var correctsMeeting = true
    @State private var saveError: AppError?

    init(text: String, onCorrectMeeting: @escaping (GlossaryTerm) throws -> Void) {
        line = GlossaryWords(text)
        self.onCorrectMeeting = onCorrectMeeting
    }

    private var glossary: TranscriptGlossary { settings.glossary.glossary }
    private var entry: GlossaryTerm { glossary.entry(correcting: forms, to: spelling) }
    private var conflict: GlossaryConflict? { entry.isValid ? glossary.conflict(adding: entry) : nil }

    /// A spelling alone would change nothing, so it takes a form that differs from it.
    private var canSave: Bool {
        entry.isValid && conflict == nil && !GlossaryTerm(term: entry.term, variantsText: forms).variants.isEmpty
    }

    private var suggestions: [String] {
        GlossarySuggestions.spellings(for: forms, from: glossary.terms.map(\.term) + namedSpeakers.map(\.name))
            .filter { $0 != spelling }
    }

    var body: some View {
        Form {
            Section {
                FlowLayout {
                    ForEach(line.words) { word in
                        FilterChip(title: word.text, isSelected: selection?.contains(word.id) == true) {
                            selection = line.selection(selection, tapping: word.id)
                            forms = line.form(selection)
                        }
                        .accessibilityIdentifier("glossary.shortcut.word.\(word.id)")
                    }
                }
            } header: {
                Text(NSLocalizedString("glossary.shortcut.words", comment: "Tap the wrong words"))
            }
            Section {
                TextField(NSLocalizedString("glossary.variants", comment: "Misheard as"), text: $forms)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("glossary.shortcut.forms")
            } header: {
                Text(NSLocalizedString("glossary.variants", comment: "Misheard as"))
            } footer: {
                Text(NSLocalizedString("glossary.shortcut.forms_footer", comment: "How the form is replaced"))
            }
            spellingSection
            Section {
                Toggle(NSLocalizedString("glossary.shortcut.apply", comment: "Also correct this meeting"), isOn: $correctsMeeting)
                    .accessibilityIdentifier("glossary.shortcut.apply")
            } footer: {
                Text(NSLocalizedString("glossary.shortcut.apply_footer", comment: "What correcting the meeting covers"))
            }
        }
        .navigationTitle(NSLocalizedString("glossary.shortcut.action", comment: "Add to Glossary"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(NSLocalizedString("common.cancel", comment: "Cancel")) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(NSLocalizedString("common.save", comment: "Save"), action: save)
                    .inkProminent()
                    .disabled(!canSave)
                    .accessibilityIdentifier("glossary.shortcut.save")
            }
        }
        .errorAlert($saveError)
    }

    private var spellingSection: some View {
        Section {
            TextField(NSLocalizedString("glossary.term", comment: "Correct spelling"), text: $spelling)
                .autocorrectionDisabled()
                .accessibilityIdentifier("glossary.shortcut.spelling")
            let suggestions = self.suggestions
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(NSLocalizedString("glossary.shortcut.suggestions", comment: "Similar names"))
                        .font(Theme.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    FlowLayout {
                        ForEach(suggestions, id: \.self) { name in
                            ActionChip(title: name) { spelling = name }
                                .accessibilityIdentifier("glossary.shortcut.suggestion.\(name)")
                        }
                    }
                }
            }
        } header: {
            Text(NSLocalizedString("glossary.term", comment: "Correct spelling"))
        } footer: {
            if let conflict {
                Text(conflict.explanation)
                    .foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier("glossary.shortcut.conflict")
            }
        }
    }

    /// Closes only once the entry, and the meeting when asked, are on disk.
    private func save() {
        let entry = self.entry
        do {
            try settings.glossary.save(entry)
            if correctsMeeting { try onCorrectMeeting(entry) }
            dismiss()
        } catch {
            saveError = error as? AppError ?? .persistenceFailed(error.localizedDescription)
        }
    }
}
