import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

/// G2: the entities other meetings already compiled, offered to an extraction pass so it can name one it refers to
/// (CLAUDE.md, "Knowledge known entities (G2)"). Sending them is egress of material derived from those meetings, so a
/// meeting contributes only when the person's Knowledge controls allow it and its own context passes the same
/// `.extraction` policy check for the destination as the meeting being compiled; its classification then joins
/// the live authorization of every request that carries the list.
struct KnowledgeKnownEntityRead: Sendable, Equatable {
    /// Best first, bounded by the caller's limit.
    let entities: [KnowledgeEntityResolutionValue]
    /// The context classifications of every meeting the entities were drawn from (all of them, conservatively).
    let classifications: [KnowledgeClassification]
    /// The meetings that passed authorization, whatever they contributed.
    let meetingIDs: [UUID]

    static let empty = KnowledgeKnownEntityRead(entities: [], classifications: [], meetingIDs: [])
}

extension KnowledgeStore {
    /// The known entities to offer an extraction of `meetingID`: other meetings of the scope with a current
    /// compilation, newest first, at most `KnowledgeSourceSet.maximumMeetings`, each allowed by `allows` and
    /// authorized for `provider`; then only entities the transcript `texts` mention (`KnowledgeKnownEntities`).
    // swiftlint:disable:next function_parameter_count
    func knownEntities(for meetingID: UUID, scope: String, provider: AIProvider, texts: [String], limit: Int,
                       allows: @Sendable (UUID) -> Bool,
                       authorization: @Sendable () async -> KnowledgeExtractionAuthorization) async throws -> KnowledgeKnownEntityRead {
        let auth = await authorization()
        try Task.checkCancellation()
        guard limit > 0, auth.decision(for: provider).isAllowed else { return .empty }
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        return try KnowledgeKnownEntityRows.read(excluding: meetingID, scope: scope, provider: provider, texts: texts,
                                                 limit: limit, allows: allows, auth: auth, in: context)
    }
}

enum KnowledgeKnownEntityRows {
    /// How many recent extraction jobs are scanned for candidate meetings.
    static let jobScanLimit = 512

    // swiftlint:disable:next function_parameter_count
    static func read(excluding meetingID: UUID, scope: String, provider: AIProvider, texts: [String], limit: Int,
                     allows: (UUID) -> Bool, auth: KnowledgeExtractionAuthorization,
                     in context: ModelContext) throws -> KnowledgeKnownEntityRead {
        let kind = KnowledgeJobKind.extraction.rawValue
        let succeeded = KnowledgeJobState.succeeded.rawValue
        var descriptor = FetchDescriptor<KnowledgeJob>(predicate: #Predicate {
            $0.kindRaw == kind && $0.stateRaw == succeeded && $0.meetingID != meetingID
        }, sortBy: [SortDescriptor(\KnowledgeJob.createdAt, order: .reverse)])
        descriptor.fetchLimit = jobScanLimit
        var candidates: [UUID] = []
        for job in try context.fetch(descriptor) {
            guard let id = job.meetingID, !candidates.contains(id), allows(id),
                  KnowledgeCompilationIdentity(idempotencyKey: job.idempotencyKey)?.scope == scope else { continue }
            candidates.append(id)
            if candidates.count == KnowledgeSourceSet.maximumMeetings { break }
        }
        var sources: [KnowledgeStoreSnapshot] = []
        for id in candidates {
            // A meeting that cannot be read or is not authorized for this destination contributes nothing; it never
            // fails the extraction it would only have helped.
            guard let source = try? KnowledgeStoreRows.readSnapshot(meetingID: id, scope: scope, auth: auth, in: context),
                  (try? KnowledgeStoreRows.authorize(auth, source: source, provider: provider)) != nil else { continue }
            sources.append(source)
        }
        guard !sources.isEmpty else { return .empty }
        let values = try KnowledgeEntityResolutionRows.pool(sources: sources, in: context).values()
        let selected = KnowledgeKnownEntities.select(values, mentionedIn: texts, limit: limit)
        guard !selected.isEmpty else { return KnowledgeKnownEntityRead(entities: [], classifications: [], meetingIDs: sources.map(\.meetingID)) }
        let classifications = Array(Set(sources.map(\.contextClassification))).sorted { $0.rawValue < $1.rawValue }
        return KnowledgeKnownEntityRead(entities: selected, classifications: classifications, meetingIDs: sources.map(\.meetingID))
    }
}
