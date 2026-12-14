import Foundation
import KurnCore
import KurnKnowledge

/// A scope label is not an ACL. The host must explicitly authorize every
/// meeting whose entity identities may be read or changed.
struct KnowledgeEntityResolutionAuthorization: Sendable {
    let extraction: KnowledgeExtractionAuthorization
    let meetingIDs: Set<UUID>
}

struct KnowledgeEntityResolutionSnapshot: Sendable {
    struct Source: Codable, Equatable, Sendable {
        let meetingID: UUID
        let fingerprint: String
    }
    let scope: String
    let revision: Int
    let policyRevisionKey: String
    let sources: [Source]
    let entities: [KnowledgeEntityResolutionValue]
    let redirects: [UUID: KnowledgeEntityRedirect]
    let isTruncated: Bool
    var mutation: KnowledgeEntityMutationSnapshot {
        KnowledgeEntityMutationSnapshot(scope: scope, revision: revision, policyRevisionKey: policyRevisionKey, sources: sources)
    }
}

/// A write proof has no names/candidate page, and remains available even when
/// bounded discovery omits old entities. Live authorization is still mandatory.
struct KnowledgeEntityMutationSnapshot: Equatable, Sendable {
    let scope: String
    let revision: Int
    let policyRevisionKey: String
    let sources: [KnowledgeEntityResolutionSnapshot.Source]
}

/// Who ordered a merge: a human in Review, or the host's automatic
/// exact-name/exact-alias rule when the person turned it on (K7.6).
/// Never the model.
/// Stored audits written before the field existed decode as `.review`.
enum KnowledgeEntityMergeOrigin: String, Codable, Sendable {
    case review
    case automaticExactName
    case automaticExactAlias
}

struct KnowledgeEntityMergeRequest: Sendable {
    let operationID: UUID
    let sourceID: UUID
    let targetID: UUID
    let snapshot: KnowledgeEntityMutationSnapshot
    var candidateReviewID: UUID?
    var origin: KnowledgeEntityMergeOrigin = .review

    init(operationID: UUID, sourceID: UUID, targetID: UUID, snapshot: KnowledgeEntityMutationSnapshot, candidateReviewID: UUID? = nil,
         origin: KnowledgeEntityMergeOrigin = .review) {
        self.operationID = operationID
        self.sourceID = sourceID
        self.targetID = targetID
        self.snapshot = snapshot
        self.candidateReviewID = candidateReviewID
        self.origin = origin
    }

    init(operationID: UUID, sourceID: UUID, targetID: UUID, snapshot: KnowledgeEntityResolutionSnapshot, candidateReviewID: UUID? = nil,
         origin: KnowledgeEntityMergeOrigin = .review) {
        self.init(operationID: operationID, sourceID: sourceID, targetID: targetID, snapshot: snapshot.mutation,
                  candidateReviewID: candidateReviewID, origin: origin)
    }
}

struct KnowledgeEntityMergeReceipt: Codable, Equatable, Sendable {
    let operationID: UUID
    let sourceID: UUID
    let targetID: UUID
    let revisionID: UUID
    let revision: Int
    let isUndo: Bool
}

struct KnowledgeEntityResolutionSummary: Codable {
    let profile: KnowledgeEntityResolutionProfile
    var reviewCount = 0
    var poolTruncated = false
    var reviewLimitReached = false
    /// G2: entities the model linked to a known entity, staged as review candidates. Optional for older provenance.
    var knownReferenceCount: Int?
    /// G2: links whose target no longer exists, is hidden or is of another kind.
    var knownReferencesIgnored: Int?
}

struct KnowledgeEntityReviewPayload: Codable {
    var version = 1
    var candidate: Candidate?
    var merge: Merge?
    var resolvedByOperationID: UUID?

    struct Candidate: Codable {
        let scope: String
        let source: KnowledgeEntityResolutionSnapshot.Source
        let policyRevisionKey: String
        let sourceID: UUID
        let match: KnowledgeEntityResolutionMatch
        let profile: KnowledgeEntityResolutionProfile
    }
    struct Merge: Codable {
        let scope: String
        let sources: [KnowledgeEntityResolutionSnapshot.Source]
        let policyRevisionKey: String
        let requestedTargetID: UUID
        let candidateReviewID: UUID?
        let origins: [KnowledgeEntityOrigin]
        let applied: KnowledgeEntityMergeReceipt
        /// Who ordered it. Absent or unrecognised in stored audits is `.review`.
        var origin: KnowledgeEntityMergeOrigin = .review
        var undone: KnowledgeEntityMergeReceipt?
        var undoPolicyRevisionKey: String?

        init(scope: String, sources: [KnowledgeEntityResolutionSnapshot.Source], policyRevisionKey: String,
             requestedTargetID: UUID, candidateReviewID: UUID?, origins: [KnowledgeEntityOrigin],
             applied: KnowledgeEntityMergeReceipt, origin: KnowledgeEntityMergeOrigin = .review) {
            self.scope = scope
            self.sources = sources
            self.policyRevisionKey = policyRevisionKey
            self.requestedTargetID = requestedTargetID
            self.candidateReviewID = candidateReviewID
            self.origins = origins
            self.applied = applied
            self.origin = origin
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            scope = try container.decode(String.self, forKey: .scope)
            sources = try container.decode([KnowledgeEntityResolutionSnapshot.Source].self, forKey: .sources)
            policyRevisionKey = try container.decode(String.self, forKey: .policyRevisionKey)
            requestedTargetID = try container.decode(UUID.self, forKey: .requestedTargetID)
            candidateReviewID = try container.decodeIfPresent(UUID.self, forKey: .candidateReviewID)
            origins = try container.decode([KnowledgeEntityOrigin].self, forKey: .origins)
            applied = try container.decode(KnowledgeEntityMergeReceipt.self, forKey: .applied)
            origin = (try? container.decode(KnowledgeEntityMergeOrigin.self, forKey: .origin)) ?? .review
            undone = try container.decodeIfPresent(KnowledgeEntityMergeReceipt.self, forKey: .undone)
            undoPolicyRevisionKey = try container.decodeIfPresent(String.self, forKey: .undoPolicyRevisionKey)
        }
    }
}

enum KnowledgeEntityStoreError: String, Error {
    case scopeDenied = "entity_scope_denied"
    case staleSnapshot = "entity_snapshot_stale"
    case invalidReview = "invalid_entity_review"
    case unreadablePayload = "unreadable_entity_payload"
    case unsupportedPayload = "unsupported_entity_payload"
    case inactiveEntity = "inactive_entity"
    case alreadyMerged = "entity_already_merged"
    case mergeChanged = "entity_merge_changed"
    case operationUndone = "entity_operation_undone"
}

struct KnowledgeEntityOrigin: Codable, Equatable, Sendable {
    let entityID: UUID
    let meetingID: UUID
    let jobID: UUID
}
