//
//  GlossaryStore.swift
//  Kurn
//
//  The glossary the person edits in Settings → Transcription, observable for
//  the UI and read into every `PipelineConfiguration`. A change shows only
//  once it is on disk. Its terms are names from the person's work, so they
//  are never logged.
//

import Foundation
import KurnCore
import Observation

@MainActor
@Observable
final class GlossaryStore {
    /// In alphabetical order.
    private(set) var glossary = TranscriptGlossary()

    /// False while the file could not be read, when saving would replace a
    /// list that is still there.
    @ObservationIgnored private var isLoaded = false
    private let file: GlossaryFile

    init(file: GlossaryFile = .app) {
        self.file = file
        loadIfNeeded()
    }

    /// Retries a read that failed, as before the first unlock after a restart.
    func loadIfNeeded() {
        guard !isLoaded else { return }
        do {
            try load()
        } catch {
            AppLog.persistence.atError.error(
                "glossary: could not be read, transcriptions run without it until it can code=\(error.publicLogCode, privacy: .public)"
            )
        }
    }

    /// Adds the entry, or replaces the one with its id.
    func save(_ term: GlossaryTerm) throws {
        try update { terms in
            terms.removeAll { $0.id == term.id }
            terms.append(term)
            terms.sort { $0.term.localizedStandardCompare($1.term) == .orderedAscending }
        }
    }

    func remove(id: GlossaryTerm.ID) throws {
        try update { $0.removeAll { $0.id == id } }
    }

    /// Deletes the file, readable or not.
    func removeAll() throws {
        do {
            try file.remove()
        } catch {
            throw AppError.persistenceFailed(error.localizedDescription)
        }
        glossary = TranscriptGlossary()
        isLoaded = true
    }

    private func load() throws {
        glossary = TranscriptGlossary(terms: try file.load())
        isLoaded = true
    }

    private func update(_ change: (inout [GlossaryTerm]) -> Void) throws {
        do {
            if !isLoaded { try load() }
            var terms = glossary.terms
            change(&terms)
            try file.save(terms)
            glossary = TranscriptGlossary(terms: terms)
        } catch {
            AppLog.persistence.atError.error(
                "glossary: change not saved, the list stays as it was code=\(error.publicLogCode, privacy: .public)"
            )
            throw AppError.persistenceFailed(error.localizedDescription)
        }
    }
}
