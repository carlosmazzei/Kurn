import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
@MainActor
struct AutomaticLinkingIntegrationTests {
    private struct Fixture {
        let container: ModelContainer
        let store: KnowledgeStore
        let settings: AppSettings
        let queue: KnowledgeJobQueue
        let coordinator: KnowledgeCompilationCoordinator
        let auth: KnowledgeExtractionAuthorization
    }

    private func fixture() async throws -> Fixture {
        let schema = KurnModelGraph.schema
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        container.mainContext.autosaveEnabled = false
        let defaults = try #require(UserDefaults(suiteName: "knowledge-auto-links-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults)
        settings.knowledgeEnabled = true
        let queue = KnowledgeJobQueue(container: container)
        let store = KnowledgeStore(modelContainer: container)
        let auth = KnowledgeExtractionAuthorization(featureEnabled: true, policies: [.defaultDeny()], sourceClassifications: [.internal])
        let coordinator = KnowledgeCompilationCoordinator(queue: queue, settings: settings, authorization: { auth })
        return Fixture(container: container, store: store, settings: settings, queue: queue, coordinator: coordinator, auth: auth)
    }

    /// A meeting with one recording/transcript committed through the real
    /// canonical boundary, each entry minting one entity with one assertion.
    private struct Seed {
        let name: String
        let kind: KnowledgeEntityKind
        var aliases: [String] = []
    }

    private func commit(_ fx: Fixture, title: String, entities: [(name: String, kind: KnowledgeEntityKind)]) async throws -> Meeting {
        try await commit(fx, title: title, seeded: entities.map { Seed(name: $0.name, kind: $0.kind) })
    }

    private func commit(_ fx: Fixture, title: String, seeded entities: [Seed]) async throws -> Meeting {
        let context = fx.container.mainContext
        let meeting = Meeting(title: title)
        context.insert(meeting)
        let recording = Recording(meeting: meeting, fileName: "synthetic-\(UUID()).m4a", duration: 2, transcriptionStatus: .done)
        context.insert(recording)
        let transcript = Transcript(recording: recording,
            segments: [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 2,
                text: entities.map(\.name).joined(separator: ", ") + " are open.")], language: "en")
        context.insert(transcript)
        recording.transcript = transcript
        try context.save()
        let token = try await fx.store.snapshot(meetingID: meeting.id, scope: "workspace", provider: .appleOnDevice,
            authorization: { fx.auth })
        let source = try #require(token.recordings.first)
        let segment = try #require(source.segments.first)
        let anchor = segment.id.uuidString.lowercased()
        let wire: [String: Any] = ["version": 1,
            "entities": entities.enumerated().map { ["ref": "e\($0.offset)", "kind": $0.element.kind.rawValue,
                "name": $0.element.name, "aliases": $0.element.aliases] },
            "assertions": entities.indices.map { ["ref": "a\($0)", "subject": "e\($0)", "predicate": "hasStatus",
                "value": ["type": "enum", "value": "open"], "modality": "reported", "polarity": "positive",
                "claimKind": "internalStatusReport", "authorityStatus": "attributed", "confidence": "low",
                "attributedToSegmentID": anchor, "evidence": [["segmentIDs": [anchor], "quote": segment.text]]] },
            "events": [], "examinedSegmentIDs": [anchor]]
        let bytes = try JSONSerialization.data(withJSONObject: wire)
        let document = try KnowledgeExtraction.decode(bytes,
            segments: KnowledgeTranscriptSnapshot(segments: source.segments, language: source.language).sourceSegments)
        let result = KnowledgeExtractionService.Result(transcriptFingerprint: try #require(source.fingerprint),
            strategy: .fullContext, passes: [document], examinedSegmentIDs: [anchor], targetedPassCount: 0)
        let request = KnowledgeCommitRequest(snapshot: token, extractorVersion: "auto-links-fixture-v1", schemaVersion: 1,
            provider: .appleOnDevice, compilations: [try KnowledgeRecordingCompilation(recordingID: source.id, result: result)])
        _ = try await fx.store.commit(request, authorization: { fx.auth })
        return meeting
    }

    private func automaticMerges(_ fx: Fixture) throws -> [KnowledgeEntityReviewPayload.Merge] {
        try ModelContext(fx.container).fetch(FetchDescriptor<KnowledgeReview>()).compactMap {
            try? KnowledgeEntityResolutionRows.reviewPayload($0).merge
        }.filter { $0.origin != .review }
    }

    private func values(_ fx: Fixture, meetingIDs: Set<UUID>) async throws -> [KnowledgeEntityResolutionValue] {
        let auth = KnowledgeEntityResolutionAuthorization(extraction: fx.auth, meetingIDs: meetingIDs)
        return try await fx.store.entityResolutionSnapshot(meetingIDs: meetingIDs, scope: "workspace",
            authorization: { auth }).entities
    }

    private func kindCounts(_ fx: Fixture, meetingIDs: Set<UUID>, kind: KnowledgeEntityKind) async throws -> Int {
        try await values(fx, meetingIDs: meetingIDs).filter { $0.kind == kind }.count
    }

    @Test func anExactlySameNamedEntityLinksAutomaticallyAndUndoRestoresIt() async throws {
        let fx = try await fixture()
        let a = try await commit(fx, title: "Example kickoff",
            entities: [("Project Orion", .project), ("Alex Moreno", .person)])
        fx.settings.knowledgeAutomaticExactLinks = true
        let b = try await commit(fx, title: "Example follow-up",
            entities: [("project orion", .project), ("Alex Moreno", .person), ("Project Orion Mobile", .project)])
        await fx.coordinator.applyAutomaticExactLinks(meetingID: b.id, scope: "workspace")
        let scope: Set<UUID> = [a.id, b.id]
        let merges = try automaticMerges(fx)
        #expect(merges.count == 1)
        #expect(merges.first?.origin == .automaticExactName)
        // One merged project pair; the person and the look-alike stay separate.
        #expect(try await kindCounts(fx, meetingIDs: scope, kind: .project) == 2)
        #expect(try await kindCounts(fx, meetingIDs: scope, kind: .person) == 2)
        let read = ModelContext(fx.container)
        let aID = a.id, bID = b.id
        let aEntities = Set(try read.fetch(FetchDescriptor<KnowledgeAssertion>(predicate: #Predicate {
            $0.sourceMeetingID == aID })).map(\.subjectEntityID))
        let bEntities = Set(try read.fetch(FetchDescriptor<KnowledgeAssertion>(predicate: #Predicate {
            $0.sourceMeetingID == bID })).map(\.subjectEntityID))
        #expect(merges.first.map { aEntities.contains($0.applied.targetID) } == true)
        #expect(merges.first.map { bEntities.contains($0.applied.sourceID) } == true)
        // The inbox lists it under the automatic origin and the review undo path restores it.
        let inbox = try await fx.coordinator.readKnowledgeReview(meetingIDs: scope)
        let merge = try #require(inbox.merges.first { $0.origin == .automaticExactName })
        try await fx.coordinator.decideKnowledgeReview(.undo(merge.id), snapshot: inbox.snapshot)
        #expect(try await kindCounts(fx, meetingIDs: scope, kind: .project) == 3)
        #expect(try automaticMerges(fx).first?.undone != nil)
    }

    @Test func withTheSettingOffNothingLinks() async throws {
        let fx = try await fixture()
        fx.settings.knowledgeAutomaticExactLinks = false
        _ = try await commit(fx, title: "Example kickoff", entities: [("Project Orion", .project)])
        let b = try await commit(fx, title: "Example follow-up", entities: [("project orion", .project)])
        await fx.coordinator.applyAutomaticExactLinks(meetingID: b.id, scope: "workspace")
        #expect(try automaticMerges(fx).isEmpty)
        #expect(try await kindCounts(fx, meetingIDs: [b.id], kind: .project) == 1)
    }

    @Test func aSingleTokenNameIsNeverLinkedAutomatically() async throws {
        let fx = try await fixture()
        let a = try await commit(fx, title: "Example kickoff", entities: [("Budget", .project)])
        let b = try await commit(fx, title: "Example follow-up", entities: [("budget", .project)])
        await fx.coordinator.applyAutomaticExactLinks(meetingID: b.id, scope: "workspace")
        #expect(try automaticMerges(fx).isEmpty)
        #expect(try await kindCounts(fx, meetingIDs: [a.id, b.id], kind: .project) == 2)
    }

    @Test func twoSameNamedExistingEntitiesLeaveTheNewOneForReview() async throws {
        let fx = try await fixture()
        let a = try await commit(fx, title: "Example kickoff", entities: [("Project Orion", .project)])
        let b = try await commit(fx, title: "Example sync", entities: [("project orion", .project)])
        fx.settings.knowledgeAutomaticExactLinks = true
        let c = try await commit(fx, title: "Example follow-up", entities: [("PROJECT ORION", .project)])
        await fx.coordinator.applyAutomaticExactLinks(meetingID: c.id, scope: "workspace")
        #expect(try automaticMerges(fx).isEmpty)
        #expect(try await kindCounts(fx, meetingIDs: [a.id, b.id, c.id], kind: .project) == 3)
    }

    @Test func anAliasOnTheExistingEntityLinksWithTheAliasOrigin() async throws {
        let fx = try await fixture()
        let a = try await commit(fx, title: "Example kickoff", seeded: [
            Seed(name: "Project Kestrel Lagoon", kind: .project, aliases: ["Kestrel Lagoon"])])
        fx.settings.knowledgeAutomaticExactLinks = true
        let b = try await commit(fx, title: "Example follow-up",
            entities: [("Kestrel Lagoon", .project), ("Project Kestrel Meadow", .project)])
        await fx.coordinator.applyAutomaticExactLinks(meetingID: b.id, scope: "workspace")
        let scope: Set<UUID> = [a.id, b.id]
        let merges = try automaticMerges(fx)
        #expect(merges.count == 1)
        #expect(merges.first?.origin == .automaticExactAlias)
        // The name link folds B's "Kestrel Lagoon" into A's project; the look-alike stays.
        #expect(try await kindCounts(fx, meetingIDs: scope, kind: .project) == 2)
        let inbox = try await fx.coordinator.readKnowledgeReview(meetingIDs: scope)
        let merge = try #require(inbox.merges.first { $0.origin == .automaticExactAlias })
        try await fx.coordinator.decideKnowledgeReview(.undo(merge.id), snapshot: inbox.snapshot)
        #expect(try await kindCounts(fx, meetingIDs: scope, kind: .project) == 3)
        #expect(try automaticMerges(fx).first?.undone != nil)
    }
}
}
