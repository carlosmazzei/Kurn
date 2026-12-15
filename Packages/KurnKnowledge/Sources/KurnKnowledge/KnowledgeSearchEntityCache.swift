import Foundation

/// A search index rebuilt per entity (K8.2). Each page's documents are kept under a digest of what the page states,
/// so a new canonical revision rebuilds only the entities whose claims, names or aliases changed and re-stamps the
/// rest. Disposable memory like the index itself: never persisted, never evidence, never a second copy of the
/// canonical store. The scope checks are the index's own (and are repeated for reused documents, since the meeting
/// set may have changed between calls).
public struct KnowledgeSearchEntityCache: Sendable {
    private struct Slot: Sendable {
        let digest: String
        let documents: [KnowledgeSearchIndex.Costed]
    }

    /// What one `index(pages:meetingIDs:)` call did, by entity.
    public struct Update: Equatable, Sendable {
        public let rebuilt: Set<UUID>
        public let reused: Set<UUID>
        public let removed: Set<UUID>
    }

    private var slots: [UUID: Slot] = [:]

    public init() {}

    /// The index over `pages`, built under the same bounds and refusals as `KnowledgeSearchIndex(pages:meetingIDs:)`.
    /// A refusal leaves the cache as it was.
    public mutating func index(pages: [KnowledgeWikiPage], meetingIDs: Set<UUID>) throws
        -> (index: KnowledgeSearchIndex, update: Update) {
        guard !meetingIDs.isEmpty, meetingIDs.count <= KnowledgeSourceSet.maximumMeetings,
              pages.count <= KnowledgeWikiProjector.entityLimit,
              Set(pages.map(\.entity.id)).count == pages.count,
              Set(pages.map(\.revision)).count <= 1 else { throw KnowledgeSearchError.invalidScope }
        var next: [UUID: Slot] = [:]
        var perPage: [[KnowledgeSearchIndex.Costed]] = []
        var rebuilt = Set<UUID>()
        var reused = Set<UUID>()
        for page in pages.sorted(by: { $0.entity.id.uuidString < $1.entity.id.uuidString }) {
            try Task.checkCancellation()
            let digest = try Self.digest(of: page)
            if let slot = slots[page.entity.id], slot.digest == digest,
               slot.documents.allSatisfy({ $0.document.meetingIDs.isSubset(of: meetingIDs) }) {
                let documents = slot.documents.map { costed in
                    (document: costed.document.revision == page.revision ? costed.document : costed.document.restamped(revision: page.revision),
                     bytes: costed.bytes)
                }
                next[page.entity.id] = Slot(digest: digest, documents: documents)
                perPage.append(documents)
                reused.insert(page.entity.id)
            } else {
                let documents = try KnowledgeSearchIndex.documents(for: page, meetingIDs: meetingIDs)
                next[page.entity.id] = Slot(digest: digest, documents: documents)
                perPage.append(documents)
                rebuilt.insert(page.entity.id)
            }
        }
        let assembled = try KnowledgeSearchIndex.assemble(perPage)
        let removed = Set(slots.keys).subtracting(next.keys)
        slots = next
        return (KnowledgeSearchIndex(documents: assembled), Update(rebuilt: rebuilt, reused: reused, removed: removed))
    }

    /// The page's digest (see `KnowledgePageDigest`): the revision and the generated narrative are left out, since
    /// neither changes a document's text and the revision is stamped on reuse.
    static func digest(of page: KnowledgeWikiPage) throws -> String {
        try KnowledgePageDigest.of(page)
    }
}

extension KnowledgeSearchDocument {
    func restamped(revision: Int) -> KnowledgeSearchDocument {
        KnowledgeSearchDocument(id: id, kind: kind, entityID: entityID, assertionID: assertionID, evidenceID: evidenceID,
            revision: revision, meetingIDs: meetingIDs, title: title, text: text, displayText: displayText, statement: statement)
    }
}
