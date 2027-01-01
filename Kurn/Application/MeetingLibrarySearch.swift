//
//  MeetingLibrarySearch.swift
//  Kurn
//
//  The parts of the meetings list's search that read every transcript and every indexed passage, away from the
//  main actor: on a large library each of them takes long enough to hold the keyboard. It reads the store through
//  contexts of its own, a batch of meetings at a time, so the rows behind a pass are released as it goes.
//
//  The transcript text stays in memory only while a search is open (`release()` drops it), so the letters after the
//  first are compared with text already read.
//

import Foundation
import KurnCore
import SwiftData

actor MeetingLibrarySearch {
    private static let batchSize = 20

    private let container: ModelContainer
    private let service: SemanticSearchService
    private let textLimit: Int
    private var texts: [UUID: [String]] = [:]
    private var textBytes = 0

    /// `textLimit` bounds the text kept between letters; meetings past it are read again each time.
    init(container: ModelContainer, service: SemanticSearchService = SemanticSearchService(), textLimit: Int = 64 * 1_048_576) {
        self.container = container
        self.service = service
        self.textLimit = textLimit
    }

    /// Meetings with a transcript containing `query`, compared as `Meeting.matches(search:)` does.
    func transcriptMatches(_ query: String) throws -> Set<UUID> {
        guard !query.isEmpty else { return [] }
        var found: Set<UUID> = []
        for batch in try meetingIDs().batches(of: Self.batchSize) {
            try Task.checkCancellation()
            let read = try readTexts(of: batch.filter { texts[$0] == nil })
            for id in batch {
                let candidates = texts[id] ?? read[id] ?? []
                if candidates.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { found.insert(id) }
            }
        }
        return found
    }

    /// The best passages for `query` among `scope`, best first. The query is embedded once.
    func passages(
        for query: String, in scope: Set<UUID>, limit: Int, minScore: Float
    ) async throws -> [SemanticSearchService.Hit] {
        let vector = try await service.queryVector(for: query)
        guard !vector.isEmpty else { return [] }
        var best: [SemanticSearchService.Hit] = []
        for batch in scope.sorted(by: { $0.uuidString < $1.uuidString }).batches(of: Self.batchSize) {
            try Task.checkCancellation()
            let candidates = try reading(batch) { $0.semanticChunks.map(\.searchCandidate) }.flatMap { $0 }
            best += service.rank(vector, in: candidates, limit: limit, minScore: minScore)
            best = Array(best.sorted { $0.score > $1.score }.prefix(limit))
        }
        return best
    }

    /// Forgets the text read so far: the search closed, or the store changed.
    func release() {
        texts = [:]
        textBytes = 0
    }

    private func meetingIDs() throws -> [UUID] {
        let context = ModelContext(container)
        return try withExtendedLifetime(context) {
            try context.fetch(FetchDescriptor<Meeting>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])).map(\.id)
        }
    }

    /// Takes values out of the meetings `ids` while the context they were fetched from is alive: a model must not
    /// outlive it.
    private func reading<Value>(_ ids: [UUID], _ value: (Meeting) throws -> Value) throws -> [Value] {
        let context = ModelContext(container)
        return try withExtendedLifetime(context) {
            try context.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { ids.contains($0.id) })).map(value)
        }
    }

    /// Reads the transcripts of `ids`, keeping their text while it fits the limit.
    private func readTexts(of ids: [UUID]) throws -> [UUID: [String]] {
        guard !ids.isEmpty else { return [:] }
        // Decoded here rather than through `TranscriptSegmentsCache`, which a pass over the library would empty of
        // the transcript on screen.
        let fetched = try reading(ids) { meeting -> (UUID, [String]) in
            try Task.checkCancellation()
            return (meeting.id, meeting.recordings.compactMap(\.transcript).map { transcript in
                TranscriptSegmentsCache.plainText(
                    of: JSONStorage.decodeAuthoritative([TranscriptSegment].self, from: transcript.segmentsData).decodedValue ?? []
                )
            })
        }
        var read: [UUID: [String]] = [:]
        for (id, lines) in fetched {
            read[id] = lines
            let bytes = lines.reduce(0) { $0 + $1.utf8.count }
            if textBytes + bytes <= textLimit {
                texts[id] = lines
                textBytes += bytes
            }
        }
        return read
    }
}

private extension Array {
    func batches(of size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
