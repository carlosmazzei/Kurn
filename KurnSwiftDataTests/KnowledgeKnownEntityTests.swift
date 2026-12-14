import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
/// G2: entities other meetings compiled, offered to an extraction and turned into review suggestions at commit.
/// Synthetic names only.
@MainActor
struct KnowledgeKnownEntityTests {
    private let auth = KnowledgeExtractionAuthorization(featureEnabled: true, policies: [.defaultDeny()], sourceClassifications: [.internal])

    private struct Fixture {
        let container: ModelContainer
        let store: KnowledgeStore
        let meetings: [Meeting]
    }

    /// One meeting per text, each with one segment; nothing compiled yet.
    private func fixture(_ texts: [String]) throws -> Fixture {
        let schema = KurnModelGraph.schema
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        context.autosaveEnabled = false
        let meetings = texts.map { text -> Meeting in
            let meeting = Meeting(title: "Example known entities")
            context.insert(meeting)
            let recording = Recording(meeting: meeting, fileName: "synthetic-\(UUID()).m4a", duration: 2, transcriptionStatus: .done)
            context.insert(recording)
            let transcript = Transcript(recording: recording,
                segments: [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 2, text: text)], language: "en")
            context.insert(transcript)
            recording.transcript = transcript
            return meeting
        }
        try context.save()
        return Fixture(container: container, store: KnowledgeStore(modelContainer: container), meetings: meetings)
    }

    /// Compiles `meeting` with one project entity named `name` (and `knownEntity` when given) and one status claim.
    @discardableResult
    private func compile(_ f: Fixture, _ index: Int, name: String, knownEntity: UUID? = nil,
                         offered: [UUID: KnowledgeEntityKind]? = nil) async throws -> KnowledgeCommitReceipt {
        let auth = auth
        let token = try await f.store.snapshot(meetingID: f.meetings[index].id, scope: "workspace", provider: .appleOnDevice,
                                               authorization: { auth })
        let source = try #require(token.recordings.first)
        let segment = try #require(source.segments.first)
        let anchor = segment.id.uuidString.lowercased()
        var entity: [String: Any] = ["ref": "e1", "kind": "project", "name": name, "aliases": []]
        if let knownEntity { entity["knownEntity"] = knownEntity.uuidString }
        let wire: [String: Any] = ["version": 1, "entities": [entity], "assertions": [[
            "ref": "a1", "subject": "e1", "predicate": "hasStatus", "value": ["type": "enum", "value": "open"],
            "modality": "reported", "polarity": "positive", "claimKind": "internalStatusReport", "authorityStatus": "attributed",
            "confidence": "low", "attributedToSegmentID": anchor, "evidence": [["segmentIDs": [anchor], "quote": segment.text]]]],
            "events": [], "examinedSegmentIDs": [anchor]]
        let segments = try KnowledgeTranscriptSnapshot(segments: source.segments, language: source.language).sourceSegments
        let document = try KnowledgeExtraction.decode(JSONSerialization.data(withJSONObject: wire), segments: segments,
                                                      knownEntities: offered)
        let result = KnowledgeExtractionService.Result(transcriptFingerprint: try #require(source.fingerprint), strategy: .fullContext,
            passes: [document], examinedSegmentIDs: [anchor], targetedPassCount: 0)
        let request = KnowledgeCommitRequest(snapshot: token, extractorVersion: "known-fixture-v1", schemaVersion: 1,
            provider: .appleOnDevice, compilations: [try KnowledgeRecordingCompilation(recordingID: source.id, result: result)])
        return try await f.store.commit(request, authorization: { auth })
    }

    private func entityID(_ f: Fixture, _ index: Int) throws -> UUID {
        let id = f.meetings[index].id
        let rows = try ModelContext(f.container).fetch(FetchDescriptor<KnowledgeAssertion>(predicate: #Predicate { $0.sourceMeetingID == id }))
        return try #require(rows.first).subjectEntityID
    }

    private func known(_ f: Fixture, for index: Int, provider: AIProvider = .appleOnDevice,
                       allows: @escaping @Sendable (UUID) -> Bool = { _ in true },
                       auth: KnowledgeExtractionAuthorization? = nil) async throws -> KnowledgeKnownEntityRead {
        let auth = auth ?? self.auth
        let texts = try #require(f.meetings[index].recordings.first?.transcript?.segments.map(\.text))
        return try await f.store.knownEntities(for: f.meetings[index].id, scope: "workspace", provider: provider, texts: texts,
            limit: KnowledgeKnownEntities.maximumEntities, allows: allows, authorization: { auth })
    }

    @Test func offersAnotherMeetingsMentionedEntityOnlyWhenAllowed() async throws {
        let f = try fixture(["Example Billing Portal is open.", "The Example Billing Portal shipped.", "Nothing relevant."])
        try await compile(f, 0, name: "Example Billing Portal")
        let portal = try entityID(f, 0)

        let read = try await known(f, for: 1)
        #expect(read.entities.map(\.id) == [portal])
        #expect(read.entities.first?.name == "Example Billing Portal")
        #expect(read.classifications == [.internal])
        #expect(read.meetingIDs == [f.meetings[0].id])
        // Its own meeting is never a source, and a transcript that mentions nothing is offered nothing.
        #expect(try await known(f, for: 0).entities.isEmpty)
        #expect(try await known(f, for: 2).entities.isEmpty)
        // A meeting the Knowledge controls exclude contributes nothing.
        let excluded = f.meetings[0].id
        #expect(try await known(f, for: 1, allows: { $0 != excluded }) == .empty)
        // A cloud provider the policy does not name gets nothing at all.
        #expect(try await known(f, for: 1, provider: .openAI) == .empty)
        let off = KnowledgeExtractionAuthorization(featureEnabled: false, policies: [.defaultDeny()], sourceClassifications: [.internal])
        #expect(try await known(f, for: 1, auth: off) == .empty)
    }

    @Test func aKnownEntityBecomesAFlaggedReviewSuggestionNeverAMerge() async throws {
        let f = try fixture(["Example Billing Portal is open.", "The billing portal shipped."])
        try await compile(f, 0, name: "Example Billing Portal")
        let portal = try entityID(f, 0)
        try await compile(f, 1, name: "Billing portal", knownEntity: portal, offered: [portal: .project])
        let newer = try entityID(f, 1)
        #expect(newer != portal)

        let read = ModelContext(f.container)
        #expect(try read.fetch(FetchDescriptor<KnowledgeEntity>()).allSatisfy { $0.mergedIntoID == nil })
        let reviews = try read.fetch(FetchDescriptor<KnowledgeReview>())
        #expect(reviews.count == 1)
        let review = try #require(reviews.first)
        #expect(review.stateRaw == "open")
        let candidate = try #require(try KnowledgeEntityResolutionRows.reviewPayload(review).candidate)
        #expect(candidate.sourceID == newer)
        #expect(candidate.match.entityID == portal)
        #expect(candidate.match.knownReference == true)
        #expect(candidate.match.requiresHumanReview)

        let meetingID = f.meetings[1].id
        let job = try #require(read.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.meetingID == meetingID })).first)
        let checkpoint = try #require(job.checkpointData)
        let provenance = try #require(JSONStorage.decodeAuthoritative(KnowledgeCommitProvenance.self, from: checkpoint).decodedValue)
        #expect(provenance.resolutionSummary?.knownReferenceCount == 1)
        #expect(provenance.resolutionSummary?.knownReferencesIgnored == nil)
    }

    @Test func aKnownEntityThatNoLongerExistsIsIgnored() async throws {
        let f = try fixture(["Example Billing Portal is open."])
        let gone = UUID()
        try await compile(f, 0, name: "Example Billing Portal", knownEntity: gone, offered: [gone: .project])
        let read = ModelContext(f.container)
        #expect(try read.fetchCount(FetchDescriptor<KnowledgeReview>()) == 0)
        let job = try #require(read.fetch(FetchDescriptor<KnowledgeJob>()).first)
        let checkpoint = try #require(job.checkpointData)
        let provenance = try #require(JSONStorage.decodeAuthoritative(KnowledgeCommitProvenance.self, from: checkpoint).decodedValue)
        #expect(provenance.resolutionSummary?.knownReferencesIgnored == 1)
        #expect(provenance.resolutionSummary?.knownReferenceCount == nil)
    }
}
}
