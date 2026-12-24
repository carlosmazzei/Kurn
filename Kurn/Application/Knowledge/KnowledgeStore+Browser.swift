import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

extension KnowledgeStore {
    /// One fresh context, with no suspension between authorization, canonical
    /// evidence validation and reading source metadata/transcript bytes.
    /// With `entityID`, reads only the claims of that entity and its merge group (K8.2) and keeps only its page, without generated narratives.
    /// With `quotingTurns`, also carries the turns each claim cites, timed from the start of the meeting as its transcript shows them.
    func browserRead(meetingIDs: Set<UUID>, selection: KnowledgeEvidenceSelection? = nil, entityID: UUID? = nil, quotingTurns: Bool = false,
                     authorization: @Sendable () async -> KnowledgeSourceAuthorization) async throws -> KnowledgeBrowserRead {
        let auth = await authorization()
        try Task.checkCancellation()
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: "workspace", auth: auth, in: context)
        let snapshot = try entityID.map { try KnowledgeWikiSourceRows.entitySnapshot(entityID: $0, sources: sources, in: context) }
            ?? KnowledgeWikiSourceRows.snapshot(sources: sources, in: context)
        var titles: [UUID: String] = [:], turns: [UUID: [TranscriptSegment]] = [:]
        for id in meetingIDs {
            guard let meeting = try context.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.id == id })).first else {
                throw KnowledgeStoreError.sourceMissing
            }
            titles[id] = meeting.title
            if quotingTurns {
                turns.merge(KnowledgeBrowserSourceRows.turns(of: meeting, wiki: snapshot.wiki, sources: sources)) { first, _ in first }
            }
        }
        let evidence = try selection.map {
            try KnowledgeBrowserSourceRows.read($0, wiki: snapshot.wiki, sources: sources, titles: titles, in: context)
        }
        let allowsEmbedding = (try? auth.authorize(classifications: sources.map(\.contextClassification), operation: .embedding)) != nil
        var contexts: [UUID: KnowledgeBrowserContext] = [:]
        for source in sources {
            guard let contextID = source.contextID else { continue }
            let occasion = try context.fetch(FetchDescriptor<KnowledgeContext>(predicate: #Predicate { $0.id == contextID })).first
            guard let occasion else { throw KnowledgeStoreError.invalidContext }
            contexts[source.meetingID] = KnowledgeBrowserContext(id: contextID, kind: source.contextKind, name: occasion.name,
                                                                  classification: source.contextClassification)
        }
        // Generated narratives come from the published projection, whose read revalidates every claim of the scope:
        // an entity read skips them (its readers use claims only), so it never touches the other entities' claims.
        var narratives: [KnowledgeWikiNarrative] = []
        var communityNarratives: [KnowledgeCommunityNarrative.Narrative] = []
        if entityID == nil {
            let projection = try? KnowledgeWikiProjectionRows.read(meetingIDs: meetingIDs, scope: "workspace", auth: auth,
                                                                   container: modelContainer)
            narratives = projection?.pages.compactMap(\.narrative) ?? []
            communityNarratives = (try? KnowledgeWikiProjectionRows.readableCommunityNarratives(
                meetingIDs: meetingIDs, scope: "workspace", auth: auth, container: modelContainer)) ?? []
        }
        return try KnowledgeBrowserRead(meetingIDs: meetingIDs, wiki: snapshot.wiki, meetingTitles: titles, narratives: narratives,
                                        communityNarratives: communityNarratives,
                                        selectedEvidence: evidence,
            policyRevisionKey: snapshot.policyRevisionKey, allowsEmbedding: allowsEmbedding, meetingContexts: contexts,
            onlyEntity: entityID, citedTurns: turns)
    }
}

private enum KnowledgeBrowserSourceRows {
    /// The segments each claim of `meeting` cites, by evidence ID.
    static func turns(of meeting: Meeting, wiki: KnowledgeWikiSnapshot, sources: [KnowledgeStoreSnapshot]) -> [UUID: [TranscriptSegment]] {
        let recordings = sources.first { $0.meetingID == meeting.id }?.recordings ?? []
        let offsets = Dictionary(uniqueKeysWithValues: meeting.recordings.map { ($0.id, meeting.startOffset(of: $0)) })
        let segments = Dictionary(uniqueKeysWithValues: recordings.map { recording in
            (recording.id, Dictionary(recording.segments.map { ($0.id.uuidString.lowercased(), $0) }) { first, _ in first })
        })
        var turns: [UUID: [TranscriptSegment]] = [:]
        for evidence in wiki.facts.lazy.filter({ $0.source.meetingID == meeting.id }).flatMap(\.source.evidence) {
            turns[evidence.id] = evidence.segmentIDs.compactMap { id in
                guard var segment = segments[evidence.recordingID]?[id], let offset = offsets[evidence.recordingID] else { return nil }
                segment.startTime += offset
                segment.endTime += offset
                return segment
            }
        }
        return turns
    }

    static func read(_ selection: KnowledgeEvidenceSelection, wiki: KnowledgeWikiSnapshot, sources: [KnowledgeStoreSnapshot],
                     titles: [UUID: String], in context: ModelContext) throws -> KnowledgeEvidenceRead {
        let pages = try KnowledgeWikiProjector.project(wiki)
        guard let entry = pages.lazy.flatMap({ $0.sections.flatMap(\.entries) }).first(where: { $0.fact.id == selection.assertionID }),
              let evidence = entry.fact.source.evidence.first(where: { $0.id == selection.evidenceID }),
              let source = sources.first(where: { $0.meetingID == entry.fact.source.meetingID }),
              let recordingSource = source.recordings.first(where: { $0.id == evidence.recordingID }),
              let fingerprint = recordingSource.fingerprint, let title = titles[source.meetingID] else {
            throw KnowledgeWikiStoreError.scopeDenied
        }
        let recordingID = evidence.recordingID
        guard let recording = try context.fetch(FetchDescriptor<Recording>(predicate: #Predicate { $0.id == recordingID })).first,
              recording.meeting?.id == source.meetingID, recording.isReadyForConsumption else { throw KnowledgeStoreError.sourceNotReady }
        return KnowledgeEvidenceRead(entry: entry, evidence: evidence, meetingTitle: title, fileName: recording.fileName,
            transcriptFingerprint: fingerprint, segments: recordingSource.segments)
    }
}
