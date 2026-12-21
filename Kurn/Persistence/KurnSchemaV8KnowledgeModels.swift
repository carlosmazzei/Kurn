// Frozen V8 (1.7.0) storage shape: the Knowledge Engine's canonical layer.
import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

extension KurnSchemaV8 {
    @Model
    final class KnowledgeEntity {
        #Index<KnowledgeEntity>([\.kindRaw, \.normalizedName], [\.mergedIntoID])
        @Attribute(.unique) var id: UUID
        var kindRaw: String
        var canonicalName: String
        /// Case- and accent-folded name, for lookup during resolution.
        var normalizedName: String
        /// JSON `[String]` of other names the entity is known by.
        var aliasesData: Data
        var reviewStateRaw: String
        /// Set when the entity was merged: a redirect, so the merge is reversible.
        var mergedIntoID: UUID?
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            kind: KnowledgeEntityKind,
            canonicalName: String,
            normalizedName: String,
            aliasesData: Data = Data(),
            reviewState: KnowledgeReviewState = .machineExtracted,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.kindRaw = kind.rawValue
            self.canonicalName = canonicalName
            self.normalizedName = normalizedName
            self.aliasesData = aliasesData
            self.reviewStateRaw = reviewState.rawValue
            self.mergedIntoID = nil
            self.createdAt = createdAt
            self.updatedAt = createdAt
        }
    }

    @Model
    final class KnowledgeAssertion {
        #Index<KnowledgeAssertion>([\.subjectEntityID, \.predicateRaw], [\.objectEntityID], [\.sourceMeetingID], [\.revisionID])
        @Attribute(.unique) var id: UUID
        var subjectEntityID: UUID
        var predicateRaw: String
        /// The registry version the predicate was validated under.
        var predicateRegistryVersion: Int
        var objectEntityID: UUID?
        /// JSON `KnowledgeTypedValue` when the object is a value.
        var valueData: Data?
        var modalityRaw: String
        var polarityRaw: String
        var claimKindRaw: String
        var authorityStatusRaw: String
        var confidenceBandRaw: String
        var reviewStateRaw: String
        /// Valid time: `KnowledgeTemporalValue` text and precision, half-open.
        var validFromText: String?
        var validFromPrecisionRaw: String?
        var validToText: String?
        var validToPrecisionRaw: String?
        /// Transaction time: when the store learned it, and when it stopped
        /// believing it (a later revision superseded or invalidated it).
        var recordedAt: Date
        var retractedAt: Date?
        var sourceMeetingID: UUID
        var contextID: UUID?
        var revisionID: UUID
        var extractorVersion: String

        // swiftlint:disable:next function_parameter_count
        init(
            id: UUID = UUID(),
            subjectEntityID: UUID,
            predicate: KnowledgePredicate,
            objectEntityID: UUID? = nil,
            valueData: Data? = nil,
            modality: KnowledgeModality,
            polarity: KnowledgePolarity = .positive,
            claimKind: KnowledgeClaimKind,
            authorityStatus: KnowledgeAuthorityStatus = .attributed,
            confidenceBand: KnowledgeConfidenceBand,
            reviewState: KnowledgeReviewState = .machineExtracted,
            validFrom: KnowledgeTemporalValue? = nil,
            validTo: KnowledgeTemporalValue? = nil,
            recordedAt: Date = Date(),
            sourceMeetingID: UUID,
            contextID: UUID? = nil,
            revisionID: UUID,
            extractorVersion: String
        ) {
            self.id = id
            self.subjectEntityID = subjectEntityID
            self.predicateRaw = predicate.rawValue
            self.predicateRegistryVersion = KnowledgePredicate.registryVersion
            self.objectEntityID = objectEntityID
            self.valueData = valueData
            self.modalityRaw = modality.rawValue
            self.polarityRaw = polarity.rawValue
            self.claimKindRaw = claimKind.rawValue
            self.authorityStatusRaw = authorityStatus.rawValue
            self.confidenceBandRaw = confidenceBand.rawValue
            self.reviewStateRaw = reviewState.rawValue
            self.validFromText = validFrom?.text
            self.validFromPrecisionRaw = validFrom?.precision.rawValue
            self.validToText = validTo?.text
            self.validToPrecisionRaw = validTo?.precision.rawValue
            self.recordedAt = recordedAt
            self.retractedAt = nil
            self.sourceMeetingID = sourceMeetingID
            self.contextID = contextID
            self.revisionID = revisionID
            self.extractorVersion = extractorVersion
        }
    }

    @Model
    final class KnowledgeEvidence {
        #Index<KnowledgeEvidence>([\.assertionID], [\.meetingID, \.transcriptFingerprint])
        @Attribute(.unique) var id: UUID
        var assertionID: UUID
        var meetingID: UUID
        var recordingID: UUID?
        /// The transcript revision the segments belong to (K1.3).
        var transcriptFingerprint: String
        /// JSON `[String]`: the cited segment anchors, contiguous, in transcript order.
        var segmentIDsData: Data
        var quote: String
        /// SHA-256 of the normalized quote, hex.
        var quoteHash: String
        var startMs: Int
        var endMs: Int
        /// False once the cited transcript revision is gone: the evidence is kept
        /// as a record but can no longer be verified (spec §12.1).
        var isAvailable: Bool
        var createdAt: Date

        // swiftlint:disable:next function_parameter_count
        init(
            id: UUID = UUID(),
            assertionID: UUID,
            meetingID: UUID,
            recordingID: UUID? = nil,
            transcriptFingerprint: String,
            segmentIDsData: Data,
            quote: String,
            quoteHash: String,
            startMs: Int,
            endMs: Int,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.assertionID = assertionID
            self.meetingID = meetingID
            self.recordingID = recordingID
            self.transcriptFingerprint = transcriptFingerprint
            self.segmentIDsData = segmentIDsData
            self.quote = quote
            self.quoteHash = quoteHash
            self.startMs = startMs
            self.endMs = endMs
            self.isAvailable = true
            self.createdAt = createdAt
        }
    }

    @Model
    final class KnowledgeEvent {
        #Index<KnowledgeEvent>([\.entityID], [\.sourceMeetingID])
        @Attribute(.unique) var id: UUID
        var entityID: UUID
        var kindRaw: String
        /// The assertion that states the change, when there is one.
        var assertionID: UUID?
        /// When it happened, at its stated precision; nil when unknown.
        var occurredAtText: String?
        var occurredPrecisionRaw: String?
        var recordedAt: Date
        var sourceMeetingID: UUID
        var contextID: UUID?
        var revisionID: UUID

        init(
            id: UUID = UUID(),
            entityID: UUID,
            kind: KnowledgeEventKind,
            assertionID: UUID? = nil,
            occurredAt: KnowledgeTemporalValue? = nil,
            recordedAt: Date = Date(),
            sourceMeetingID: UUID,
            contextID: UUID? = nil,
            revisionID: UUID
        ) {
            self.id = id
            self.entityID = entityID
            self.kindRaw = kind.rawValue
            self.assertionID = assertionID
            self.occurredAtText = occurredAt?.text
            self.occurredPrecisionRaw = occurredAt?.precision.rawValue
            self.recordedAt = recordedAt
            self.sourceMeetingID = sourceMeetingID
            self.contextID = contextID
            self.revisionID = revisionID
        }
    }

    @Model
    final class KnowledgeRelation {
        #Index<KnowledgeRelation>([\.subjectEntityID], [\.objectEntityID], [\.assertionID])
        @Attribute(.unique) var id: UUID
        var subjectEntityID: UUID
        var predicateRaw: String
        var objectEntityID: UUID
        var assertionID: UUID
        /// Inferred edges are hidden by default (K4).
        var isInferred: Bool
        var revisionID: UUID

        init(
            id: UUID = UUID(),
            subjectEntityID: UUID,
            predicate: KnowledgePredicate,
            objectEntityID: UUID,
            assertionID: UUID,
            isInferred: Bool = false,
            revisionID: UUID
        ) {
            self.id = id
            self.subjectEntityID = subjectEntityID
            self.predicateRaw = predicate.rawValue
            self.objectEntityID = objectEntityID
            self.assertionID = assertionID
            self.isInferred = isInferred
            self.revisionID = revisionID
        }
    }

    @Model
    final class KnowledgeJob {
        #Index<KnowledgeJob>([\.stateRaw, \.createdAt], [\.meetingID])
        @Attribute(.unique) var id: UUID
        /// `scope + meetingID + transcriptFingerprint + extractorVersion +
        /// schemaVersion` (K1.5): the same work is never queued twice.
        @Attribute(.unique) var idempotencyKey: String
        var kindRaw: String
        var stateRaw: String
        var meetingID: UUID?
        var attempts: Int
        /// The pipeline version that produced it (the old `wiki-vN` tag included).
        var pipelineVersion: String
        /// Full context or semantic blocks, and what was covered: recorded, never
        /// a silent truncation (ADR-004).
        var strategyRaw: String?
        var coverageData: Data?
        var checkpointData: Data?
        /// A fixed, log-safe code; never error text.
        var lastErrorCode: String?
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            idempotencyKey: String,
            kind: KnowledgeJobKind,
            meetingID: UUID? = nil,
            pipelineVersion: String,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.idempotencyKey = idempotencyKey
            self.kindRaw = kind.rawValue
            self.stateRaw = KnowledgeJobState.pending.rawValue
            self.meetingID = meetingID
            self.attempts = 0
            self.pipelineVersion = pipelineVersion
            self.createdAt = createdAt
            self.updatedAt = createdAt
        }
    }

    @Model
    final class KnowledgeRevision {
        @Attribute(.unique) var id: UUID
        /// Strictly increasing; re-checked at commit so two writers never race.
        @Attribute(.unique) var number: Int
        var jobID: UUID?
        /// `KnowledgePolicyEvaluator.revisionKey` of the policies it was built under.
        var policyRevisionKey: String
        var assertionCount: Int
        var projectionPending: Bool
        /// The entities the revision changed (K8.3); nil means "everything".
        var dirtyEntitiesData: Data?
        var createdAt: Date

        init(
            id: UUID = UUID(),
            number: Int,
            jobID: UUID? = nil,
            policyRevisionKey: String,
            assertionCount: Int,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.number = number
            self.jobID = jobID
            self.policyRevisionKey = policyRevisionKey
            self.assertionCount = assertionCount
            self.projectionPending = true
            self.createdAt = createdAt
        }
    }

    @Model
    final class KnowledgeReview {
        #Index<KnowledgeReview>([\.stateRaw, \.createdAt])
        @Attribute(.unique) var id: UUID
        var kindRaw: String
        var stateRaw: String
        /// JSON `[UUID]`: the entities or assertions it concerns.
        var subjectIDsData: Data
        /// Kind-specific detail, JSON.
        var payloadData: Data?
        var createdAt: Date
        var resolvedAt: Date?

        init(
            id: UUID = UUID(),
            kind: KnowledgeReviewItemKind,
            subjectIDsData: Data,
            payloadData: Data? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.kindRaw = kind.rawValue
            self.stateRaw = KnowledgeReviewItemState.open.rawValue
            self.subjectIDsData = subjectIDsData
            self.payloadData = payloadData
            self.createdAt = createdAt
            self.resolvedAt = nil
        }
    }

    @Model
    final class KnowledgeContext {
        @Attribute(.unique) var id: UUID
        var kindRaw: String
        var name: String
        /// `KnowledgeClassification` raw value.
        var classificationRaw: Int
        /// The `KnowledgeProcessingPolicy` that governs it, when one is named.
        var policyID: String?
        var startedAt: Date?
        var createdAt: Date

        init(
            id: UUID = UUID(),
            kind: KnowledgeContextKind,
            name: String,
            classification: KnowledgeClassification = .`internal`,
            policyID: String? = nil,
            startedAt: Date? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.kindRaw = kind.rawValue
            self.name = name
            self.classificationRaw = classification.rawValue
            self.policyID = policyID
            self.startedAt = startedAt
            self.createdAt = createdAt
        }
    }

    @Model
    final class SourceContextLink {
        #Index<SourceContextLink>([\.meetingID], [\.contextID])
        @Attribute(.unique) var id: UUID
        var meetingID: UUID
        var contextID: UUID
        /// JSON `[String: [KnowledgeOrganizationRole]]` keyed by organization name:
        /// presence never implies employment.
        var organizationRolesData: Data?
        var createdAt: Date

        init(id: UUID = UUID(), meetingID: UUID, contextID: UUID, organizationRolesData: Data? = nil, createdAt: Date = Date()) {
            self.id = id
            self.meetingID = meetingID
            self.contextID = contextID
            self.organizationRolesData = organizationRolesData
            self.createdAt = createdAt
        }
    }

    /// One rebuildable entity page (K8.3), added by V8.
    @Model
    final class KnowledgePageProjection {
        #Index<KnowledgePageProjection>([\.scopeKey, \.entityID])
        @Attribute(.unique) var key: String
        var scopeKey: String
        var entityID: UUID
        var claimDigest: String
        var schemaVersion: Int
        var pageData: Data
        var updatedAt: Date

        init(scopeKey: String, entityID: UUID, claimDigest: String, schemaVersion: Int = 1, pageData: Data, updatedAt: Date = Date()) {
            self.key = scopeKey + "|" + entityID.uuidString.lowercased()
            self.scopeKey = scopeKey
            self.entityID = entityID
            self.claimDigest = claimDigest
            self.schemaVersion = schemaVersion
            self.pageData = pageData
            self.updatedAt = updatedAt
        }
    }
}
