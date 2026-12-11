//
//  KnowledgePageProjectionModel.swift
//  Kurn
//
//  One rebuildable entity page of the Knowledge wiki projection (K8.3, `KurnSchemaV8`). It is a cache,
//  never a source of truth: the canonical rows can always regenerate it, and it is valid only while its
//  `claimDigest` equals the digest of the claims the entity read returns now. Like every other model it
//  lives in the one protected store, so its page text is encrypted at rest with the rest. Related to
//  nothing by relationship; deleted by "Delete Knowledge" and "Delete All Data".
//

import Foundation
import SwiftData

@Model
final class KnowledgePageProjection {
    #Index<KnowledgePageProjection>([\.scopeKey, \.entityID])
    /// `scopeKey` and `entityID` together, lowercase: one page per entity per scope.
    @Attribute(.unique) var key: String
    /// The scope and the policy revision the page was built under.
    var scopeKey: String
    /// The merge root the page describes.
    var entityID: UUID
    /// FNV-1a over the entity and its sections (never the global revision or the narrative).
    var claimDigest: String
    /// The page payload's schema version, so a future shape is refused rather than misread.
    var schemaVersion: Int
    /// A checksummed `JSONStorage` envelope of the page.
    var pageData: Data
    var updatedAt: Date

    init(scopeKey: String, entityID: UUID, claimDigest: String, schemaVersion: Int = 1, pageData: Data, updatedAt: Date = Date()) {
        self.key = Self.key(scopeKey: scopeKey, entityID: entityID)
        self.scopeKey = scopeKey
        self.entityID = entityID
        self.claimDigest = claimDigest
        self.schemaVersion = schemaVersion
        self.pageData = pageData
        self.updatedAt = updatedAt
    }

    static func key(scopeKey: String, entityID: UUID) -> String {
        scopeKey + "|" + entityID.uuidString.lowercased()
    }
}
