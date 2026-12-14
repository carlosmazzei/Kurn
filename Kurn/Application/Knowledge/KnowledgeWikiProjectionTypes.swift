import Foundation
import KurnCore
import KurnKnowledge

/// Scope names never grant access. The host supplies a fresh source-ID ACL on
/// every read/publication; deterministic projections require no provider.
struct KnowledgeSourceAuthorization: Sendable {
    var featureEnabled: Bool
    var meetingIDs: Set<UUID>
    var policies: [KnowledgeProcessingPolicy]
    var sourceClassifications: [KnowledgeClassification]

    var extraction: KnowledgeExtractionAuthorization {
        KnowledgeExtractionAuthorization(featureEnabled: featureEnabled, policies: policies, sourceClassifications: sourceClassifications)
    }

    func authorize(classifications: [KnowledgeClassification], operation: KnowledgeOperation = .pageNarrative) throws {
        let request = KnowledgeProcessingRequest(operation: operation, destination: .onDevice,
            sourceClassifications: sourceClassifications + classifications, userConsentedToRemote: false)
        guard KnowledgePolicyEvaluator.evaluate(request, under: policies, featureEnabled: featureEnabled).isAllowed else {
            throw KnowledgeWikiStoreError.scopeDenied
        }
    }
}

typealias KnowledgeWikiAuthorization = KnowledgeSourceAuthorization

struct KnowledgeWikiProjectionSnapshot: Sendable {
    let scope: String
    let policyRevisionKey: String
    let sources: [KnowledgeEntityResolutionSnapshot.Source]
    let wiki: KnowledgeWikiSnapshot
}

struct KnowledgeWikiProjection: Codable, Equatable, Sendable {
    var version = 1
    let scope: String
    let policyRevisionKey: String
    let sources: [KnowledgeEntityResolutionSnapshot.Source]
    let snapshot: KnowledgeWikiSnapshot
    let pages: [KnowledgeWikiPage]
    /// K7.2: the dated changes the pages' claims state, a pure function of `pages` that is checked on every read.
    /// Absent in a projection published before it existed; the next publication writes it.
    var events: [KnowledgeEventDerivation.Event]?
    /// K7.5: the generated, cited narratives of the communities these pages tie together. Optional and a cache like
    /// the page narratives: every read keeps only those still current for the communities the pages detect now.
    var communityNarratives: [KnowledgeCommunityNarrative.Narrative]?
}

extension KnowledgeWikiProjection {
    enum CodingKeys: String, CodingKey { case version, scope, policyRevisionKey, sources, snapshot, pages, events, communityNarratives }

    /// `events` is derived data (`KnowledgeWikiProjectionRows.payload` replaces it on every read), so a stored list
    /// this build cannot decode, for instance one written with an older event shape, is dropped rather than making
    /// the whole payload unreadable. Everything else still decodes strictly.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        scope = try values.decode(String.self, forKey: .scope)
        policyRevisionKey = try values.decode(String.self, forKey: .policyRevisionKey)
        sources = try values.decode([KnowledgeEntityResolutionSnapshot.Source].self, forKey: .sources)
        snapshot = try values.decode(KnowledgeWikiSnapshot.self, forKey: .snapshot)
        pages = try values.decode([KnowledgeWikiPage].self, forKey: .pages)
        events = try? values.decodeIfPresent([KnowledgeEventDerivation.Event].self, forKey: .events)
        communityNarratives = try? values.decodeIfPresent([KnowledgeCommunityNarrative.Narrative].self, forKey: .communityNarratives)
    }
}

enum KnowledgeWikiStoreError: String, Error, Sendable {
    case scopeDenied = "wiki_scope_denied"
    case staleSnapshot = "wiki_snapshot_stale"
    case invalidCanonical = "wiki_invalid_canonical"
    case unreadableProjection = "wiki_unreadable_projection"
    case unsupportedProjection = "wiki_unsupported_projection"
}
