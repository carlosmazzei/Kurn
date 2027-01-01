//
//  MeetingsListSearch.swift
//  Kurn
//
//  The meetings list's text search. Titles and notes are matched at once, on every letter; transcripts and passages
//  close in meaning are read by `MeetingLibrarySearch` once typing pauses and join the list when they are ready.
//

import Foundation
import KurnCore
import Observation
import SwiftData

@MainActor @Observable
final class MeetingsListSearch {
    /// Most meetings added for their meaning alone. A hard cap is what keeps search feeling like a filter: without
    /// it, the permissive similarity floor of on-device embeddings floods the list.
    static let semanticResultLimit = 5
    /// Minimum cosine similarity for a passage to count. `NLContextualEmbedding` mean-pooled vectors aren't
    /// zero-centered, so this floor is well above 0.
    static let semanticMinScore: Float = 0.35
    /// Keep only meetings within this margin of the top match, so a query with one clearly relevant meeting
    /// doesn't drag in loosely related ones.
    static let semanticScoreMargin: Float = 0.06

    private struct Results {
        var query: String
        var transcripts: Set<UUID> = []
        /// Meetings found by meaning, most relevant first.
        var related: [UUID] = []
    }

    private var results: Results?
    /// Advances when the store changes while a search is open, so the list asks again.
    private(set) var storeRevision = 0

    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var library: MeetingLibrarySearch?
    @ObservationIgnored private let makeLibrary: (ModelContainer) -> MeetingLibrarySearch
    @ObservationIgnored private let transcriptDelay: Duration
    @ObservationIgnored private let semanticDelay: Duration

    init(
        transcriptDelay: Duration = .milliseconds(150),
        semanticDelay: Duration = .milliseconds(200),
        makeLibrary: @escaping (ModelContainer) -> MeetingLibrarySearch = { MeetingLibrarySearch(container: $0) }
    ) {
        self.transcriptDelay = transcriptDelay
        self.semanticDelay = semanticDelay
        self.makeLibrary = makeLibrary
    }

    /// Whether the transcripts are still being read for `query`: an empty list is not yet "no results".
    func isPending(_ query: String) -> Bool {
        !query.isEmpty && results?.query != query
    }

    /// The meetings of `base` that match `query`, in `order`, then the ones only close to it in meaning.
    func visible(_ base: [Meeting], query: String, order: MeetingsSortOrder) -> [Meeting] {
        guard !query.isEmpty else { return order.apply(to: base) }
        let transcripts = transcriptMatches(for: query)
        let matching = base.filter { transcripts.contains($0.id) || $0.matchesDetails(search: query) }
        guard let results, results.query == query, !results.related.isEmpty else { return order.apply(to: matching) }
        let matchingIDs = Set(matching.map(\.id))
        let byID = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.apply(to: matching) + results.related.compactMap { matchingIDs.contains($0) ? nil : byID[$0] }
    }

    /// Reads the library for `query` after a pause; cancelled by the next letter. `scope` is what the list shows
    /// before the search, among which the meetings close in meaning are chosen.
    func run(query: String, scope: Set<UUID>, container: ModelContainer, semantic: Bool) async {
        isOpen = !query.isEmpty
        guard isOpen else {
            results = nil
            await library?.release()
            return
        }
        let library = self.library ?? makeLibrary(container)
        self.library = library
        do {
            try await Task.sleep(for: transcriptDelay)
            let transcripts = try await library.transcriptMatches(query)
            try Task.checkCancellation()
            let related = results?.query == query ? results?.related ?? [] : []
            results = Results(query: query, transcripts: transcripts, related: semantic ? related : [])
            guard semantic else { return }
            try await Task.sleep(for: semanticDelay)
            let hits = try await library.passages(for: query, in: scope, limit: 30, minScore: Self.semanticMinScore)
            try Task.checkCancellation()
            results?.related = Self.closest(hits)
        } catch {
            // Superseded by another letter, or the list went away: what is shown belongs to the next run.
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            AppLog.ui.atError.error("meetings search failed: \(error.publicLogCode, privacy: .public); titles and notes still match")
            if results?.query != query { results = Results(query: query) }
        }
    }

    /// The store was saved. The text read for the open search may be out of date.
    func storeChanged() async {
        guard isOpen else { return }
        await library?.release()
        storeRevision += 1
    }

    /// While the next letter is being read, the last answer stands in when one query continues the other, so rows
    /// do not vanish and come back with each letter.
    private func transcriptMatches(for query: String) -> Set<UUID> {
        guard let results, query.hasPrefix(results.query) || results.query.hasPrefix(query) else { return [] }
        return results.transcripts
    }

    /// One entry per meeting, only those close to the best match, and only a few.
    static func closest(_ hits: [SemanticSearchService.Hit]) -> [UUID] {
        let best = SemanticSearchService.bestPerMeeting(hits)
        guard let top = best.first?.score else { return [] }
        return best.filter { $0.score >= top - semanticScoreMargin }.prefix(semanticResultLimit).map(\.meetingID)
    }
}
