import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

/// Allocation still creates distinct identities. Lexical matches only create
/// review candidates; even an exact person name never reuses a canonical ID.
struct KnowledgeEntityAllocator {
    private let context: ModelContext
    private let snapshot: KnowledgeStoreSnapshot
    private let profile: KnowledgeEntityResolutionProfile
    private var candidates: [KnowledgeEntityResolutionValue]
    private var pairs: Set<String> = []
    private(set) var summary: KnowledgeEntityResolutionSummary

    init(snapshot: KnowledgeStoreSnapshot, context: ModelContext) throws {
        self.snapshot = snapshot
        self.context = context
        profile = try .experimental
        let pool = try KnowledgeEntityResolutionRows.pool(sources: [snapshot], in: context)
        candidates = try pool.values()
        summary = KnowledgeEntityResolutionSummary(profile: profile, poolTruncated: pool.truncated)
    }

    mutating func allocate(_ entities: [KnowledgeExtraction.Entity], at now: Date) throws -> [String: UUID] {
        var identities: [String: UUID] = [:]
        for entity in entities {
            let name = entity.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let id = UUID()
            let value = KnowledgeEntityResolutionValue(id: id, kind: entity.kind, name: name, aliases: entity.aliases)
            context.insert(KnowledgeEntity(id: id, kind: entity.kind, canonicalName: name,
                normalizedName: KnowledgeEntityResolver.normalizedName(name), aliasesData: try KnowledgeStoreRows.authoritativeData(entity.aliases), createdAt: now))
            identities[entity.ref] = id
            // G2: the model's knownEntity first, so its review carries the flag when a lexical match names it too.
            if let reference = entity.knownEntity {
                if let target = try knownTarget(reference),
                   let match = try KnowledgeEntityResolver.knownReference(value, target: target, profile: profile) {
                    try suggest(sourceID: id, match: match, at: now)
                    summary.knownReferenceCount = (summary.knownReferenceCount ?? 0) + 1
                } else {
                    summary.knownReferencesIgnored = (summary.knownReferencesIgnored ?? 0) + 1
                }
            }
            let ranked = try KnowledgeEntityResolver.rank(value, candidates: candidates, profile: profile)
            for match in ranked { try suggest(sourceID: id, match: match, at: now) }
            if candidates.count < KnowledgeEntityResolutionRows.entityLimit { candidates.append(value) }
            else { summary.poolTruncated = true }
        }
        return identities
    }

    /// The entity a `knownEntity` names, followed through merges to the identity it is now, when it still exists
    /// and is visible. Its name is read only to measure the match; the review read discloses it only to a reader
    /// whose selection proves both identities' origins.
    private func knownTarget(_ reference: String) throws -> KnowledgeEntityResolutionValue? {
        guard var id = UUID(uuidString: reference) else { return nil }
        for _ in 0..<64 { // The redirect graph's own default depth.
            let current = id
            guard let row = try context.fetch(FetchDescriptor<KnowledgeEntity>(predicate: #Predicate { $0.id == current })).first else {
                return nil
            }
            if let next = row.mergedIntoID { id = next; continue }
            guard let state = KnowledgeReviewState(rawValue: row.reviewStateRaw), state.isVisible,
                  let kind = KnowledgeEntityKind(rawValue: row.kindRaw),
                  let aliases = try? KnowledgeEntityResolutionRows.decode([String].self, row.aliasesData) else { return nil }
            return KnowledgeEntityResolutionValue(id: row.id, kind: kind, name: row.canonicalName, aliases: aliases)
        }
        return nil
    }

    private mutating func suggest(sourceID: UUID, match: KnowledgeEntityResolutionMatch, at now: Date) throws {
        let key = [sourceID.uuidString, match.entityID.uuidString].sorted().joined(separator: ":")
        guard pairs.insert(key).inserted else { return }
        guard summary.reviewCount < KnowledgeEntityResolutionRows.reviewLimit else { summary.reviewLimitReached = true; return }
        let candidate = KnowledgeEntityReviewPayload.Candidate(scope: snapshot.scope,
            source: .init(meetingID: snapshot.meetingID, fingerprint: snapshot.transcriptFingerprint),
            policyRevisionKey: snapshot.policyRevisionKey, sourceID: sourceID, match: match, profile: profile)
        let payload = KnowledgeEntityReviewPayload(candidate: candidate)
        context.insert(KnowledgeReview(kind: .mergeCandidate, subjectIDsData: try KnowledgeStoreRows.authoritativeData([sourceID, match.entityID]),
            payloadData: try KnowledgeStoreRows.authoritativeData(payload), createdAt: now))
        summary.reviewCount += 1
    }
}
