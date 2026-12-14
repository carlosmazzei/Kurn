import Foundation
import KurnCore

public enum KnowledgeSearchError: String, Error, Sendable {
    case invalidScope = "knowledge_search_scope_denied"
    case invalidQuery = "knowledge_search_invalid_query"
    case indexLimit = "knowledge_search_index_limit"
}

/// Pure value input shared with the retrieval layer. The embedding flag is a
/// hint, never a capability: the host must still authorize at model admission.
public struct KnowledgeSearchCorpus: Sendable {
    public let pages: [KnowledgeWikiPage]
    public let meetingIDs: Set<UUID>
    public let allowsEmbedding: Bool

    public init(pages: [KnowledgeWikiPage], meetingIDs: Set<UUID>, allowsEmbedding: Bool = false) {
        self.pages = pages
        self.meetingIDs = meetingIDs
        self.allowsEmbedding = allowsEmbedding
    }
}

/// Documents are derivatives, never evidence. Their IDs retain the source
/// type rather than masquerading as transcript chunks with fabricated times.
public struct KnowledgeSearchDocument: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case page, alias, assertion }
    public let id: String
    public let kind: Kind
    public let entityID: UUID
    public let assertionID: UUID?
    public let evidenceID: UUID?
    public let revision: Int
    public let meetingIDs: Set<UUID>
    public let title: String
    public let text: String
    public let displayText: String
    /// What an assertion document states (`KnowledgeCorroboration.statement`), so the same statement said in
    /// several meetings can be shown as one result (G5); nil for pages and aliases.
    public var statement: String?

    public func snippet(query: String) -> String {
        let normalized = KnowledgeEntityResolver.normalizedName(query)
        let lines = displayText.split(separator: "\n").map(String.init)
        let line = lines.first { KnowledgeEntityResolver.normalizedName($0).contains(normalized) } ?? lines.first ?? title
        return line.count > 240 ? String(line.prefix(240)) + "…" : line
    }
}

/// A disposable, explicitly scoped projection of freshly validated pages.
/// No persistent copy or independent revision pipeline is created. Canonical
/// event documents join this vocabulary with the K3 validated temporal reader.
public struct KnowledgeSearchIndex: Sendable {
    public static let documentLimit = 8_192
    public static let byteLimit = 8_388_608
    public static let queryLimit = 256
    public let documents: [KnowledgeSearchDocument]

    public init(pages: [KnowledgeWikiPage], meetingIDs: Set<UUID>) throws {
        guard !meetingIDs.isEmpty, meetingIDs.count <= KnowledgeSourceSet.maximumMeetings,
              pages.count <= KnowledgeWikiProjector.entityLimit,
              Set(pages.map(\.entity.id)).count == pages.count,
              Set(pages.map(\.revision)).count <= 1 else { throw KnowledgeSearchError.invalidScope }
        var perPage: [[Costed]] = []
        // An assertion shown on two pages is built once, by the first page in ID order, as it always was.
        var built: [UUID: KnowledgeWikiPage.Entry] = [:]
        for page in pages.sorted(by: { $0.entity.id.uuidString < $1.entity.id.uuidString }) {
            try Task.checkCancellation()
            perPage.append(try Self.documents(for: page, meetingIDs: meetingIDs, skippingAssertions: &built))
        }
        documents = try Self.assemble(perPage)
    }

    init(documents: [KnowledgeSearchDocument]) { self.documents = documents }

    /// A document with the bytes it costs against `byteLimit`, which include the name of the page it came from.
    typealias Costed = (document: KnowledgeSearchDocument, bytes: Int)

    /// Every document one page contributes. The cache builds every assertion of a page, since a page is reused
    /// whatever its neighbours are; `assemble` keeps one of each.
    static func documents(for page: KnowledgeWikiPage, meetingIDs: Set<UUID>) throws -> [Costed] {
        var none: [UUID: KnowledgeWikiPage.Entry] = [:]
        return try documents(for: page, meetingIDs: meetingIDs, skippingAssertions: &none, keepsAll: true)
    }

    private static func documents(for page: KnowledgeWikiPage, meetingIDs: Set<UUID>, skippingAssertions built: inout [UUID: KnowledgeWikiPage.Entry],
                                  keepsAll: Bool = false) throws -> [Costed] {
        var result: [Costed] = []
        func append(kind: KnowledgeSearchDocument.Kind, id: UUID, entries: [KnowledgeWikiPage.Entry],
                    text: String, display: String, evidence: KnowledgeWikiSnapshot.Evidence? = nil) throws {
            let sources = Set(entries.map { $0.fact.source.meetingID })
            guard !sources.isEmpty, sources.isSubset(of: meetingIDs) else { throw KnowledgeSearchError.invalidScope }
            let assertion = kind == .assertion ? entries.first : nil
            let entity = assertion?.subject ?? page.entity
            let document = KnowledgeSearchDocument(id: kind.rawValue + ":" + id.uuidString.lowercased()
                    + (evidence.map { ":" + $0.id.uuidString.lowercased() } ?? ""), kind: kind,
                entityID: entity.id, assertionID: assertion?.fact.id, evidenceID: evidence?.id,
                revision: page.revision, meetingIDs: sources, title: entity.name, text: text, displayText: display,
                statement: assertion.map { entry in
                    KnowledgeCorroboration.statement(subjectID: entry.subject.id, predicate: entry.fact.predicate,
                                                     objectID: entry.object?.id, value: entry.object == nil ? entry.fact.value : nil,
                                                     polarity: entry.fact.qualifiers.polarity, modality: entry.fact.qualifiers.modality)
                })
            result.append((document, text.utf8.count + display.utf8.count + page.entity.name.utf8.count))
        }
        let entries = page.sections.flatMap(\.entries)
        guard !entries.isEmpty else { throw KnowledgeSearchError.invalidScope }
        let body = entries.map { Self.text($0) }.joined(separator: "\n")
        let quotes = entries.flatMap { $0.fact.source.evidence.map(\.quote) }.joined(separator: "\n")
        try append(kind: .page, id: page.entity.id, entries: entries,
            text: ([page.entity.name] + page.entity.aliases + [body]).joined(separator: "\n"), display: quotes)
        if !page.entity.aliases.isEmpty {
            let aliases = page.entity.aliases.joined(separator: "\n")
            try append(kind: .alias, id: page.entity.id, entries: entries,
                text: page.entity.name + "\n" + aliases, display: aliases)
        }
        for entry in entries {
            if !keepsAll {
                if let previous = built[entry.fact.id] {
                    guard previous == entry else { throw KnowledgeSearchError.invalidScope }
                    continue
                }
                built[entry.fact.id] = entry
            }
            for evidence in entry.fact.source.evidence {
                try append(kind: .assertion, id: entry.fact.id, entries: [entry],
                    text: Self.text(entry, evidence: [evidence]), display: evidence.quote, evidence: evidence)
            }
        }
        return result
    }

    /// The pages' documents in ID order, an assertion document shown on several pages kept once, within the bounds.
    static func assemble(_ perPage: [[Costed]]) throws -> [KnowledgeSearchDocument] {
        var result: [KnowledgeSearchDocument] = []
        var seenAssertions: [String: KnowledgeSearchDocument] = [:]
        var assertionIDs = Set<UUID>()
        var byteCount = 0
        for (document, bytes) in perPage.joined() {
            if document.kind == .assertion {
                if let previous = seenAssertions[document.id] {
                    guard previous == document else { throw KnowledgeSearchError.invalidScope }
                    continue
                }
                seenAssertions[document.id] = document
                if let id = document.assertionID { assertionIDs.insert(id) }
                guard assertionIDs.count <= KnowledgeWikiProjector.factLimit else { throw KnowledgeSearchError.indexLimit }
            }
            byteCount += bytes
            guard result.count < Self.documentLimit, byteCount <= Self.byteLimit else { throw KnowledgeSearchError.indexLimit }
            result.append(document)
        }
        return result.sorted { $0.id < $1.id }
    }

    public func search(query: String, denseOrder: [Int] = [], limit: Int = 40) throws -> [KnowledgeSearchDocument] {
        guard query.count <= Self.queryLimit, query.utf8.count <= 1_024 else { throw KnowledgeSearchError.invalidQuery }
        let normalized = KnowledgeEntityResolver.normalizedName(query)
        guard !normalized.isEmpty, limit > 0 else { return [] }
        try Task.checkCancellation()
        let texts = documents.map { KnowledgeEntityResolver.normalizedName($0.text) }
        let lexical = HybridSearchRanking.bm25Order(query: normalized, texts: texts)
        let names = documents.indices.filter {
            let doc = documents[$0]
            return doc.kind != .assertion && (KnowledgeEntityResolver.normalizedName(doc.title).contains(normalized)
                || (doc.kind == .alias && KnowledgeEntityResolver.normalizedName(doc.displayText).contains(normalized)))
        }
        let literal = texts.indices.filter { texts[$0].contains(normalized) }
        let dense = denseOrder.filter { documents.indices.contains($0) }
        try Task.checkCancellation()
        let ranked = HybridSearchRanking.reciprocalRankFusion([lexical, names, literal, dense])
        return ranked.prefix(min(limit, 100)).map { documents[$0.index] }
    }

    private static func text(_ entry: KnowledgeWikiPage.Entry, evidence: [KnowledgeWikiSnapshot.Evidence]? = nil) -> String {
        let fact = entry.fact
        let value: String
        switch fact.value {
        case let .string(text), let .enumeration(text): value = text
        case let .number(number, unit): value = String(number) + (unit.map { " " + $0 } ?? "")
        case let .boolean(flag): value = String(flag)
        case let .date(date): value = date.text
        case nil: value = ""
        }
        return [entry.subject.name, fact.predicate.rawValue, entry.object?.name ?? value,
            fact.qualifiers.polarity.rawValue, fact.qualifiers.modality.rawValue, fact.qualifiers.claimKind.rawValue,
            fact.qualifiers.validFrom?.text ?? "", fact.qualifiers.validTo?.text ?? "",
            (evidence ?? fact.source.evidence).map(\.quote).joined(separator: "\n")].joined(separator: "\n")
    }
}

/// One search result after the same statement's other claims and passages were folded into it (G5): the best
/// ranked document, then every other assertion document stating the same thing, in rank order.
public struct KnowledgeSearchHit: Equatable, Sendable {
    public let document: KnowledgeSearchDocument
    public let also: [KnowledgeSearchDocument]

    /// The meetings that said it.
    public var meetingIDs: Set<UUID> { ([document] + also).reduce(into: Set<UUID>()) { $0.formUnion($1.meetingIDs) } }
    /// The distinct claims folded into it.
    public var assertionIDs: [UUID] {
        var seen = Set<UUID>()
        return ([document] + also).compactMap(\.assertionID).filter { seen.insert($0).inserted }
    }
    public var isCorroborated: Bool { assertionIDs.count > 1 }
}

extension KnowledgeSearchIndex {
    /// Ranked results with each statement's later assertion documents folded into its first; pages and aliases
    /// are never folded. Nothing is dropped: every folded document stays in its hit's `also`.
    public static func folding(_ results: [KnowledgeSearchDocument]) -> [KnowledgeSearchHit] {
        var order: [String] = []
        var groups: [String: [KnowledgeSearchDocument]] = [:]
        for document in results {
            let key = document.statement.map { "statement:" + $0 } ?? "document:" + document.id
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(document)
        }
        return order.compactMap { key in
            guard let members = groups[key], let first = members.first else { return nil }
            return KnowledgeSearchHit(document: first, also: Array(members.dropFirst()))
        }
    }
}
