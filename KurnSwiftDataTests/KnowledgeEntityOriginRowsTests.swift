import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
/// K8.2: `prove` pages a meeting's extraction jobs once per read (the shared `ProofCache`), and the
/// entity-narrowed browser read keeps the claims where the entity is the object, not only the subject.
@MainActor
struct KnowledgeEntityOriginRowsTests {
    private struct Seeded {
        let container: ModelContainer
        let meeting: Meeting
        let sources: [KnowledgeStoreSnapshot]
        let entities: [UUID]  // [team, project]
        /// The one policy every read must share: a fresh one has a different revision key, and a
        /// claim committed under another key reads as foreign and is never shown.
        let policy: KnowledgeProcessingPolicy
    }

    /// One meeting committed through the real extraction path: a team entity, a project entity and a
    /// `blocks` claim from the team to the project, so the project is a claim's object.
    private func seed() async throws -> Seeded {
        let schema = KurnModelGraph.schema
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        context.autosaveEnabled = false
        let meeting = Meeting(title: "Example review")
        context.insert(meeting)
        let recording = Recording(meeting: meeting, fileName: "synthetic-\(UUID()).m4a", duration: 2, transcriptionStatus: .done)
        context.insert(recording)
        let transcript = Transcript(recording: recording, segments: [
            TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 2, text: "The team blocks the portal.")
        ], language: "en")
        context.insert(transcript)
        recording.transcript = transcript
        try context.save()

        let store = KnowledgeStore(modelContainer: container)
        let policy = KnowledgeProcessingPolicy()
        let auth = KnowledgeExtractionAuthorization(featureEnabled: true, policies: [policy], sourceClassifications: [.internal])
        let token = try await store.snapshot(meetingID: meeting.id, scope: "workspace", provider: .appleOnDevice,
                                             authorization: { auth })
        let source = try #require(token.recordings.first)
        let segment = try #require(source.segments.first)
        let anchor = segment.id.uuidString.lowercased()
        let wire: [String: Any] = [
            "version": 1,
            "entities": [
                ["ref": "e0", "kind": "team", "name": "Example Team", "aliases": []],
                ["ref": "e1", "kind": "project", "name": "Example Portal", "aliases": []]
            ],
            "assertions": [[
                "ref": "a0", "subject": "e0", "predicate": "blocks", "object": "e1",
                "modality": "reported", "polarity": "positive", "claimKind": "internalStatusReport",
                "authorityStatus": "attributed", "confidence": "low", "attributedToSegmentID": anchor,
                "evidence": [["segmentIDs": [anchor], "quote": segment.text]]
            ]],
            "events": [],
            "examinedSegmentIDs": [anchor]
        ]
        let bytes = try JSONSerialization.data(withJSONObject: wire)
        let document = try KnowledgeExtraction.decode(bytes, segments: KnowledgeTranscriptSnapshot(
            segments: source.segments, language: source.language).sourceSegments)
        let result = KnowledgeExtractionService.Result(transcriptFingerprint: try #require(source.fingerprint),
            strategy: .fullContext, passes: [document], examinedSegmentIDs: [anchor], targetedPassCount: 0)
        let request = KnowledgeCommitRequest(snapshot: token, extractorVersion: "origin-rows-v1", schemaVersion: 1,
            provider: .appleOnDevice,
            compilations: [try KnowledgeRecordingCompilation(recordingID: source.id, result: result)])
        _ = try await store.commit(request, authorization: { auth })

        let read = ModelContext(container)
        let entities = try read.fetch(FetchDescriptor<KnowledgeEntity>())
        #expect(entities.count == 2)
        let team = try #require(entities.first { $0.kindRaw == KnowledgeEntityKind.team.rawValue })
        let project = try #require(entities.first { $0.kindRaw == KnowledgeEntityKind.project.rawValue })
        return Seeded(container: container, meeting: meeting, sources: [token],
                      entities: [team.id, project.id], policy: policy)
    }

    /// A second prove in one read iterates the meeting's cached job IDs and proves the same origins
    /// without fetching a row: it still answers after every extraction job is deleted.
    @Test func secondProveUsesTheCachedJobList() async throws {
        let seeded = try await seed()
        let context = ModelContext(seeded.container)
        context.autosaveEnabled = false
        let required = Set(seeded.entities)
        let cache = KnowledgeEntityOriginRows.ProofCache()
        let first = try KnowledgeEntityOriginRows.prove(required, sources: seeded.sources, cache: cache, in: context)
        #expect(Set(first.map(\.entityID)) == required)
        let meetingID = seeded.meeting.id, kind = KnowledgeJobKind.extraction.rawValue
        let jobs = try context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate {
            $0.meetingID == meetingID && $0.kindRaw == kind
        }))
        #expect(cache.jobIDsByMeeting[seeded.meeting.id]?.count == jobs.count)
        for job in jobs { context.delete(job) }
        try context.save()
        let second = try KnowledgeEntityOriginRows.prove(required, sources: seeded.sources, cache: cache, in: context)
        #expect(second == first)
        // Without the cached lists the deleted rows prove nothing, so this fails rather than silently passing.
        #expect(throws: KnowledgeEntityStoreError.self) {
            try KnowledgeEntityOriginRows.prove(required, sources: seeded.sources,
                                              cache: KnowledgeEntityOriginRows.ProofCache(), in: context)
        }
    }

    /// The entity read keeps the claims where the entity is the object, which `get_timeline`,
    /// `compare_state` and `trace_influence` all need (K8.2).
    @Test func browserReadEntityKeepsClaimsWhereItIsTheObject() async throws {
        let seeded = try await seed()
        let store = KnowledgeStore(modelContainer: seeded.container)
        let auth = KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: [seeded.meeting.id],
                                                policies: [seeded.policy], sourceClassifications: [.internal])
        let rows = try ModelContext(seeded.container).fetch(FetchDescriptor<KnowledgeAssertion>())
        #expect(rows.count == 1)
        let wiki = try await store.wikiProjectionSnapshot(meetingIDs: [seeded.meeting.id], scope: "workspace",
                                                          authorization: { auth })
        #expect(wiki.wiki.facts.count == 1)
        let full = try await store.browserRead(meetingIDs: [seeded.meeting.id], authorization: { auth })
        #expect(full.pages.count == 2)
        let project = try #require(seeded.entities.last)
        let read = try await store.browserRead(meetingIDs: [seeded.meeting.id], entityID: project,
                                               authorization: { auth })
        #expect(read.pages.count == 1)
        let page = try #require(read.pages.first)
        #expect(page.entity.id == project)
        #expect(page.sections.flatMap(\.entries).contains { $0.subject.id == seeded.entities[0] && $0.object?.id == project })
    }
}
}
