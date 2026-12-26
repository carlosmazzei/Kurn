import Foundation

/// Versioned model output, never a store write. References are local to one
/// response; the host namespaces them per pass before resolution (K1.7).
public struct KnowledgeExtraction: Codable, Sendable {
    public let version: Int
    public let entities: [Entity]
    public let assertions: [Assertion]
    public let events: [Event]
    /// Explicitly inspected anchors, including segments yielding no assertions.
    public let examinedSegmentIDs: [String]

    public struct Entity: Codable, Sendable {
        public let ref: String
        public let kind: KnowledgeEntityKind
        public let name: String
        public let aliases: [String]
        /// G2: the ID of a known entity the host offered this pass, when the transcript refers to that same entity.
        /// A review suggestion at commit, never a merge. Absent when nothing was offered or nothing matched.
        public let knownEntity: String?
    }

    public struct Assertion: Codable, Sendable {
        public let ref: String
        public let subject: String
        public let predicate: KnowledgePredicate
        public let object: String?
        public let value: KnowledgeTypedValue?
        public let modality: KnowledgeModality
        public let polarity: KnowledgePolarity
        public let claimKind: KnowledgeClaimKind
        public let authorityStatus: KnowledgeAuthorityStatus
        public let confidence: KnowledgeConfidenceBand
        /// Attribution is an original segment anchor, never an invented person.
        public let attributedToSegmentID: String
        public let validFrom: StatedDate?
        public let validTo: StatedDate?
        public let evidence: [Citation]
    }

    public struct StatedDate: Codable, Sendable {
        public let text: String
        public let precision: KnowledgeTemporalPrecision
        public var parsed: KnowledgeTemporalValue? { KnowledgeTemporalValue(text: text, precision: precision) }
    }

    public struct Citation: Codable, Sendable {
        public let segmentIDs: [String]
        public let quote: String
        public let startMs: Int?
        public let endMs: Int?
        public var claim: KnowledgeEvidenceClaim {
            KnowledgeEvidenceClaim(segmentIDs: segmentIDs, quote: quote, startMs: startMs, endMs: endMs)
        }
    }

    public struct Event: Codable, Sendable {
        public let ref: String
        public let entity: String
        public let assertion: String
        public let kind: KnowledgeEventKind
        public let occurredAt: StatedDate?
    }
}

/// Content-free errors: do not log provider replies or decoding diagnostics.
public enum KnowledgeExtractionError: String, Error, Sendable {
    case invalidJSON = "invalid_json"
    case invalidSchema = "invalid_schema"
    case unsupportedVersion = "unsupported_version"
    case duplicateReference = "duplicate_reference"
    case unknownReference = "unknown_reference"
    case invalidAssertion = "invalid_assertion"
    case invalidEvidence = "invalid_evidence"
    case invalidDate = "invalid_date"
    case invalidCoverage = "invalid_coverage"
    case responseTooLarge = "response_too_large"
}

extension KnowledgeExtraction {
    /// Strict decoding with partial acceptance (user decision, 2026-11-22).
    /// Whole-pass rejections — the reply cannot be trusted: unknown fields or
    /// vocabularies outside an assertion, most assertions malformed, duplicate
    /// or unresolved refs, coverage outside the supplied segments, and any
    /// fabricated, stitched or misattributed quote in a well-formed assertion.
    /// Discarded individually — a malformed assertion among well-formed ones
    /// (`KnowledgeExtractionShape.keepingWellFormedFacts`), or one that is
    /// well-formed and cited but breaks a domain rule: a predicate/kind/value mismatch, an inferred modality where
    /// an explicit statement is required, an unsupported authority status, an
    /// invalid date, and events that are inconsistent or point at a discarded
    /// assertion. Use `decodeReport` to learn how many were dropped.
    ///
    /// `keepingVerifiedFacts` (user decision, 2026-12-26) is for a reply nothing more can be asked of: a fact whose
    /// citation does not hold is dropped like one that breaks a rule, and the proven ones stay. A reply with no proven
    /// fact is still rejected, since an empty result would replace the Knowledge the meeting had.
    ///
    /// `knownEntities` (G2) is the set of known entities offered to the pass, by ID with its kind: a `knownEntity`
    /// outside it is an unresolved reference and rejects the pass, while one of another kind is only dropped (the
    /// entity stays). Nil checks only that the value is an ID, as the commit does: the host checks the target in the
    /// store there.
    public static func decode(_ data: Data, segments: [KnowledgeSourceSegment],
                              knownEntities: [UUID: KnowledgeEntityKind]? = nil) throws -> Self {
        try decodeReport(data, segments: segments, knownEntities: knownEntities).extraction
    }

    public static func decodeReport(_ data: Data, segments: [KnowledgeSourceSegment],
                                    knownEntities: [UUID: KnowledgeEntityKind]? = nil, keepingVerifiedFacts: Bool = false) throws
        -> (extraction: Self, discardedAssertions: Int, discardedEvents: Int) {
        guard data.count <= 2_000_000 else { throw KnowledgeExtractionError.responseTooLarge }
        do {
            let reply = KnowledgeExtractionShape.keepingWellFormedFacts(data)
            try KnowledgeExtractionShape.check(reply.data)
            let result = try JSONDecoder().decode(Self.self, from: reply.data)
            let report = try result.resolvingKnownEntities(knownEntities).validated(segments: segments, keepingVerifiedFacts: keepingVerifiedFacts)
            return (report.extraction, report.discardedAssertions + reply.assertions, report.discardedEvents + reply.events)
        } catch let error as KnowledgeExtractionError {
            throw error
        } catch {
            throw KnowledgeExtractionError.invalidSchema
        }
    }

    private func validated(segments: [KnowledgeSourceSegment], keepingVerifiedFacts: Bool) throws
        -> (extraction: Self, discardedAssertions: Int, discardedEvents: Int) {
        guard version == 1 else { throw KnowledgeExtractionError.unsupportedVersion }
        let refs = entities.map(\.ref) + assertions.map(\.ref) + events.map(\.ref)
        guard refs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }), Set(refs).count == refs.count else {
            throw KnowledgeExtractionError.duplicateReference
        }
        let known = Set(segments.map(\.id))
        let examined = Set(examinedSegmentIDs)
        guard known.count == segments.count, examined.count == examinedSegmentIDs.count, examined.isSubset(of: known) else {
            throw KnowledgeExtractionError.invalidCoverage
        }
        let entitiesByID = Dictionary(uniqueKeysWithValues: entities.map { ($0.ref, $0) })
        let assertionsByID = Dictionary(uniqueKeysWithValues: assertions.map { ($0.ref, $0) })
        guard entities.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw KnowledgeExtractionError.invalidSchema
        }
        let validator = KnowledgeEvidenceValidator(segments: segments)
        var kept: [Assertion] = []
        var hasUnverified = false
        for assertion in assertions {
            guard let subject = entitiesByID[assertion.subject],
                  assertion.object == nil || entitiesByID[assertion.object ?? ""] != nil else {
                throw KnowledgeExtractionError.unknownReference
            }
            guard Self.isVerified(assertion, examined: examined, validator: validator) else {
                guard keepingVerifiedFacts else { throw KnowledgeExtractionError.invalidEvidence }
                hasUnverified = true
                continue
            }
            let ruleHolds = assertion.predicate.violation(subjectKind: subject.kind,
                objectKind: assertion.object.flatMap { entitiesByID[$0]?.kind }, value: assertion.value) == nil
                && !(assertion.predicate.rule.requiresExplicitStatement && assertion.modality == .inferred)
                && [.attributed, .unverified, .disputed].contains(assertion.authorityStatus)
                && (try? Self.checkDates(from: assertion.validFrom, to: assertion.validTo)) != nil
            if ruleHolds { kept.append(assertion) }
        }
        if hasUnverified, kept.isEmpty { throw KnowledgeExtractionError.invalidEvidence }
        let keptRefs = Set(kept.map(\.ref))
        var keptEvents: [Event] = []
        for event in events {
            guard let assertion = assertionsByID[event.assertion] else { throw KnowledgeExtractionError.unknownReference }
            guard keptRefs.contains(assertion.ref),
                  event.entity == (event.kind == .superseded ? assertion.object : assertion.subject),
                  (try? Self.checkDates(from: event.occurredAt, to: nil)) != nil,
                  Self.eventMatches(event.kind, assertion) else { continue }
            keptEvents.append(event)
        }
        // Entities only some dropped fact used stay: an entity alone asserts nothing.
        let extraction = KnowledgeExtraction(version: version, entities: entities, assertions: kept,
                                             events: keptEvents, examinedSegmentIDs: examinedSegmentIDs)
        return (extraction, assertions.count - kept.count, events.count - keptEvents.count)
    }

    /// Every quote is in the segments it cites, which the pass examined, the speaker's among them.
    private static func isVerified(_ assertion: Assertion, examined: Set<String>, validator: KnowledgeEvidenceValidator) -> Bool {
        let cited = Set(assertion.evidence.flatMap(\.segmentIDs))
        guard !assertion.evidence.isEmpty, cited.isSubset(of: examined), cited.contains(assertion.attributedToSegmentID) else { return false }
        return assertion.evidence.allSatisfy { if case .success = validator.validate($0.claim) { true } else { false } }
    }

    /// Checks every `knownEntity` against what was offered and drops a hint whose kind differs.
    private func resolvingKnownEntities(_ offered: [UUID: KnowledgeEntityKind]?) throws -> Self {
        guard entities.contains(where: { $0.knownEntity != nil }) else { return self }
        let checked = try entities.map { entity -> Entity in
            guard let reference = entity.knownEntity else { return entity }
            guard let id = UUID(uuidString: reference) else { throw KnowledgeExtractionError.unknownReference }
            guard let offered else { return entity }
            guard let kind = offered[id] else { throw KnowledgeExtractionError.unknownReference }
            guard kind == entity.kind else {
                return Entity(ref: entity.ref, kind: entity.kind, name: entity.name, aliases: entity.aliases, knownEntity: nil)
            }
            return entity
        }
        return KnowledgeExtraction(version: version, entities: checked, assertions: assertions, events: events,
                                   examinedSegmentIDs: examinedSegmentIDs)
    }

    private static func eventMatches(_ kind: KnowledgeEventKind, _ assertion: Assertion) -> Bool {
        switch kind {
        case .created: return true
        case .statusChanged: return assertion.predicate == .hasStatus
        case .assigned: return assertion.predicate == .assignedTo
        case .dueDateChanged: return assertion.predicate == .dueOn
        case .metricReported: return assertion.predicate == .reportsMetric
        case .superseded: return assertion.predicate == .supersedes
        case .reopened: return assertion.predicate == .hasStatus && assertion.value == .enumeration("reopened")
        case .merged, .contextLinked: return false
        }
    }

    private static func checkDates(from: StatedDate?, to: StatedDate?) throws {
        guard from == nil || from?.parsed != nil, to == nil || to?.parsed != nil else { throw KnowledgeExtractionError.invalidDate }
        // Different precisions do not establish an exact ordering; the temporal
        // reducer handles possible/definite intervals. Equal-precision intervals
        // are half-open and must have positive width.
        if let from, let to, from.precision == to.precision, from.text >= to.text {
            throw KnowledgeExtractionError.invalidDate
        }
    }
}
