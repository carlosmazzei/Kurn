import Foundation
import KurnCore
import KurnKnowledge

/// Compiled knowledge as part of the transcript search: under the passages a query found, what the meetings established
/// about the things it names, in the order it was stated and each with the words it rests on.
///
/// One search then answers what used to take a search per layer and a read per fact, and the model sees a claim beside
/// the turn it came from, so it neither misses the reason said there nor reports that nobody gave one.
struct ChatKnowledgeFacts: Sendable {
    let source: ChatKnowledgeSource
    let meetings: Set<UUID>
    let provider: AIProvider
    /// One run's searches share the index of entities whose claims did not change between calls (K8.2).
    private let cache = SearchIndexCache()

    init(source: ChatKnowledgeSource, meetings: Set<UUID>, provider: AIProvider) {
        self.source = source
        self.meetings = meetings
        self.provider = provider
    }

    static let entityLimit = 4
    static let claimLimit = 8
    /// What one entity's facts may take, so four of them leave room for the passages in a result's 18,000 bytes.
    static let entityBytes = 2_000

    /// Everything the facts of one search may take.
    static let totalBytes = 8_000

    /// What the query names, found once; the search renders it against the page it ends up showing. A refused or failed read
    /// never fails the search.
    func found(query: String) async throws -> Found {
        do {
            let read = try await ChatKnowledgeTools.authorizedRead(source: source, meetings: meetings, provider: provider, quoted: true)
            let index = try cache.index(pages: read.pages, meetingIDs: read.meetingIDs)
            var seen = Set<UUID>()
            let named = try index.search(query: String(query.prefix(KnowledgeSearchIndex.queryLimit)), limit: 12)
                .map(\.entityID).filter { seen.insert($0).inserted }.prefix(Self.entityLimit)
            return .pages(named.compactMap { id in read.pages.first { $0.entity.id == id } }, read)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            return .unavailable
        }
    }

    enum Found: Sendable {
        case pages([KnowledgeWikiPage], KnowledgeBrowserRead)
        case unavailable

        /// The lines to add under a search page, `[]` when nothing compiled matches. `shown` is the page's own text, so a
        /// turn already there is not sent twice; `spoken` are the meetings whose transcript the run may read, the only ones
        /// quoted beyond the claim's own words.
        func lines(shown: [ChatSourceToolText.Rendered], spoken: Set<UUID>) -> [ChatSourceToolText.Rendered] {
            guard case .pages(let pages, let read) = self else {
                return [.init(text: "compiled facts: unavailable for this search")]
            }
            let text = shown.map(\.text).joined(separator: "\n")
            var lines: [ChatSourceToolText.Rendered] = [], bytes = 0
            for page in pages {
                let facts = ChatKnowledgeFacts.lines(page, read: read, shown: text, spoken: spoken)
                bytes += facts.reduce(0) { $0 + $1.text.utf8.count }
                guard bytes <= ChatKnowledgeFacts.totalBytes else { break }
                lines += facts
            }
            return lines.isEmpty ? [] : [.init(text: ChatKnowledgeFacts.header)] + lines
        }
    }

    static let header = "compiled facts about what the query names, oldest first (when | fact | how it was said | meeting, time and words):"

    /// An entity's newest facts within its bounds, shown oldest first so the last line is what holds now.
    static func lines(_ page: KnowledgeWikiPage, read: KnowledgeBrowserRead, shown: String,
                      spoken: Set<UUID>) -> [ChatSourceToolText.Rendered] {
        let entries = page.sections.flatMap(\.entries).sorted {
            (when($0), $0.fact.id.uuidString) > (when($1), $1.fact.id.uuidString)
        }
        var facts: [ChatSourceToolText.Rendered] = [], bytes = 0
        for entry in entries.prefix(claimLimit) {
            let line = line(entry, read: read, shown: shown, spoken: spoken)
            bytes += line.text.utf8.count
            guard facts.isEmpty || bytes <= entityBytes else { break }
            facts.insert(line, at: 0)
        }
        let name = ChatSourceToolText.renderedField(page.entity.name, limit: 200)
        let note = facts.count < entries.count ? " | the \(facts.count) latest of \(entries.count) facts" : ""
        return [.init(text: "\(name.text) (\(page.entity.kind.rawValue))\(note)", omittedScalars: name.omittedScalars)] + facts
    }

    /// The stated date, else the day it was said.
    private static func when(_ entry: KnowledgeWikiPage.Entry) -> String {
        entry.fact.qualifiers.validFrom?.text ?? entry.fact.source.observedAt.map { String(ChatSourceToolText.date($0).prefix(10)) } ?? ""
    }

    private static func line(_ entry: KnowledgeWikiPage.Entry, read: KnowledgeBrowserRead, shown: String,
                             spoken: Set<UUID>) -> ChatSourceToolText.Rendered {
        let meeting = entry.fact.source.meetingID, date = when(entry)
        let claim = ChatSourceToolText.renderedField(ChatKnowledgeToolText.claimText(entry), limit: 400)
        let title = ChatSourceToolText.renderedField(read.meetingTitles[meeting] ?? "", limit: 200)
        let until = entry.fact.qualifiers.validTo.map { " to \($0.text)" } ?? ""
        var line = "- \(date.isEmpty ? "undated" : date)\(until) | \(claim.text) | \(entry.fact.qualifiers.modality.rawValue) | \(title.text)"
        var omitted = claim.omittedScalars + title.omittedScalars
        for evidence in entry.fact.source.evidence.prefix(2) {
            let turns = read.citedTurns[evidence.id] ?? []
            var quoted = turns.map { (time: $0.startTime, speaker: $0.speakerLabel, words: $0.text) }
            if turns.isEmpty || !spoken.contains(meeting) {
                quoted = [(turns.first?.startTime ?? Double(evidence.startMs) / 1_000, evidence.attributedSpeaker, evidence.quote)]
            }
            for turn in quoted {
                let words = ChatSourceToolText.renderedField(turn.words, limit: 600)
                let speaker = ChatSourceToolText.field(turn.speaker, limit: 100)
                let isShown = shown.contains("\(ChatSourceToolText.timestamp(turn.time)) \(speaker): \(words.text)")
                line += " \(ChatSourceToolText.timestamp(turn.time)) \(speaker): " + (isShown ? "(above)" : "\"\(words.text)\"")
                omitted += isShown ? 0 : words.omittedScalars
            }
        }
        return .init(text: line, omittedScalars: omitted)
    }
}
