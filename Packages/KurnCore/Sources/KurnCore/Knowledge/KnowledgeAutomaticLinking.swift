//
//  KnowledgeAutomaticLinking.swift
//  KurnCore
//
//  The K7.6 automatic, reversible link rule: entities a fresh commit
//  introduces may be linked to exactly one existing entity of the same kind
//  whose normalized name is identical. People are never linked, ambiguity is
//  left to review, and aliases play no part. Whether any link is applied is
//  the host's setting-gated decision; this rule only proposes them.
//

import Foundation

public enum KnowledgeAutomaticLinking {
    /// One proposed redirect: `sourceID` (the newly introduced entity) folds
    /// into `targetID` (the already-existing one).
    public struct Link: Equatable, Sendable {
        public let sourceID: UUID
        public let targetID: UUID
        public init(sourceID: UUID, targetID: UUID) {
            self.sourceID = sourceID
            self.targetID = targetID
        }
    }

    /// One link per `new` non-person entity that has exactly one `existing`
    /// entity of the same kind with the same normalized name (case,
    /// diacritics and whitespace folded by `KnowledgeEntityResolver`).
    /// Zero matches or more than one means no link — the pair is left for
    /// review. Deterministic: the result is sorted by source then target ID.
    public static func exactNameLinks(new: [KnowledgeEntityResolutionValue],
                                      existing: [KnowledgeEntityResolutionValue]) -> [Link] {
        let pool = existing.sorted { $0.id.uuidString < $1.id.uuidString }
        var links: [Link] = []
        for entity in new.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where entity.kind != .person {
            let name = KnowledgeEntityResolver.normalizedName(entity.name)
            guard !name.isEmpty else { continue }
            let matches = pool.filter {
                $0.kind == entity.kind && $0.id != entity.id
                    && KnowledgeEntityResolver.normalizedName($0.name) == name
            }
            if matches.count == 1, let target = matches.first {
                links.append(Link(sourceID: entity.id, targetID: target.id))
            }
        }
        return links
    }
}
