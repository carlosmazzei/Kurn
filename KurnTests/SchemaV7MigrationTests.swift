//
//  SchemaV7MigrationTests.swift
//  KurnTests
//
//  V8 (1.7.0) adds `KnowledgePageProjection`, one rebuildable entity page per
//  scope. A store written by the frozen V7 graph must open through the
//  migration plan with its meetings and canonical knowledge intact, start with
//  no page rows, accept them, and reopen with them. "Delete all data" removes them.
//

import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

@MainActor
struct SchemaV7MigrationTests {
    @Test func realV7DiskUpgradeKeepsKnowledgeAndAcceptsPageRows() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("KnowledgeV8-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("v7.store")
        let entityID = UUID()
        try writeV7(url, entityID: entityID)

        let entityKey = KnowledgePageProjection.key(scopeKey: "scope-a", entityID: entityID)
        try withOpen(url) { context in
            let meeting = try #require(try context.fetch(FetchDescriptor<Meeting>()).first)
            #expect(meeting.title == "Before page rows")
            let entity = try #require(try context.fetch(FetchDescriptor<KnowledgeEntity>(predicate: #Predicate { $0.id == entityID })).first)
            #expect(entity.canonicalName == "Example Portal")
            for type in KnowledgeTestRows.modelTypes {
                #expect(try KnowledgeTestRows.count(type, in: context) == KnowledgeTestRows.insertedCount(of: type), "\(type) lost in the upgrade")
            }
            #expect(try context.fetchCount(FetchDescriptor<KnowledgePageProjection>()) == 0)
            context.insert(KnowledgePageProjection(
                scopeKey: "scope-a", entityID: entityID, claimDigest: "0123456789abcdef", pageData: Data("{}".utf8)
            ))
            try context.save()
        }

        try withOpen(url) { context in
            let rows = try context.fetch(FetchDescriptor<KnowledgePageProjection>())
            #expect(rows.count == 1)
            #expect(rows.first?.key == entityKey && rows.first?.claimDigest == "0123456789abcdef")
            #expect(rows.first?.schemaVersion == 1 && rows.first?.entityID == entityID)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeEntity>()) == 2)
        }
    }

    @Test func aPageIsStoredOncePerScopeAndEntity() throws {
        let schema = KurnModelGraph.schema
        let key = schema.entities.first { $0.name == "KnowledgePageProjection" }?.attributes.first { $0.name == "key" }
        #expect(key?.options.contains(.unique) == true)
        #expect(KnowledgePageProjection.key(scopeKey: "S", entityID: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!)
            == "S|aaaaaaaa-0000-0000-0000-000000000001")
    }

    @Test func frozenV7KeepsKnowledgeAndOnlyV8HasPageRows() {
        #expect(KurnModelGraph.currentSchemaVersion == Schema.Version(1, 7, 0))
        let v7Names = Set(Schema(versionedSchema: KurnSchemaV7.self).entities.map(\.name))
        #expect(v7Names.contains("KnowledgeEntity") && v7Names.contains("SourceContextLink"))
        #expect(!v7Names.contains("KnowledgePageProjection"))
        let added = Set(KurnModelGraph.schema.entities.map(\.name)).subtracting(v7Names)
        #expect(added == ["KnowledgePageProjection"])
    }

    @Test func deleteAllDataRemovesPageRows() throws {
        let container = TestModelContainer.make()
        let context = ModelContext(container)
        context.insert(KnowledgePageProjection(
            scopeKey: "scope-a", entityID: UUID(), claimDigest: "abc", pageData: Data("{}".utf8)
        ))
        try context.save()
        try LibraryEraser.eraseModels(in: context)
        #expect(try context.fetchCount(FetchDescriptor<KnowledgePageProjection>()) == 0)
    }

    // MARK: - Fixture

    private func withOpen<T>(_ url: URL, _ body: (ModelContext) throws -> T) throws -> T {
        let container = try ModelContainer(
            for: KurnModelGraph.schema, migrationPlan: KurnModelGraph.migrationPlan,
            configurations: [ModelConfiguration(schema: KurnModelGraph.schema, url: url)]
        )
        return try withExtendedLifetime(container) { try body(container.mainContext) }
    }

    private func writeV7(_ url: URL, entityID: UUID) throws {
        let schema = Schema(versionedSchema: KurnSchemaV7.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        try withExtendedLifetime(container) {
            let context = container.mainContext
            let meeting = seedMeeting(context)
            _ = seedHarness(context)
            seedKnowledge(meetingID: meeting.id, entityID: entityID, in: context)
            try context.save()
        }
    }

    private func seedKnowledge(meetingID: UUID, entityID: UUID, in context: ModelContext) {
        let revisionID = UUID()
        let project = KurnSchemaV7.KnowledgeEntity(id: entityID, kind: .project, canonicalName: "Example Portal", normalizedName: "example portal")
        let team = KurnSchemaV7.KnowledgeEntity(kind: .team, canonicalName: "Platform", normalizedName: "platform")
        let occasion = KurnSchemaV7.KnowledgeContext(kind: .internalMeeting, name: "Weekly sync")
        let job = KurnSchemaV7.KnowledgeJob(
            idempotencyKey: "meeting:\(meetingID):fingerprint:extractor-v1:1.6.0",
            kind: .extraction, meetingID: meetingID, pipelineVersion: "extractor-v1"
        )
        let assertion = KurnSchemaV7.KnowledgeAssertion(
            subjectEntityID: team.id, predicate: .owns, objectEntityID: project.id,
            modality: .agreed, claimKind: .internalDecision, confidenceBand: .high,
            validFrom: KnowledgeTemporalValue(text: "2026-11", precision: .month),
            sourceMeetingID: meetingID, contextID: occasion.id, revisionID: revisionID,
            extractorVersion: "extractor-v1"
        )
        context.insert(project)
        context.insert(team)
        context.insert(occasion)
        context.insert(job)
        context.insert(assertion)
        context.insert(KurnSchemaV7.KnowledgeEvidence(
            assertionID: assertion.id, meetingID: meetingID, transcriptFingerprint: "fingerprint",
            segmentIDsData: JSONStorage.encode(["s1"]), quote: "Platform owns the portal.",
            quoteHash: "hash", startMs: 0, endMs: 4_000
        ))
        context.insert(KurnSchemaV7.KnowledgeEvent(
            entityID: project.id, kind: .assigned, assertionID: assertion.id,
            occurredAt: KnowledgeTemporalValue(text: "2026-11-05", precision: .day),
            sourceMeetingID: meetingID, revisionID: revisionID
        ))
        context.insert(KurnSchemaV7.KnowledgeRelation(
            subjectEntityID: team.id, predicate: .owns, objectEntityID: project.id,
            assertionID: assertion.id, revisionID: revisionID
        ))
        context.insert(KurnSchemaV7.KnowledgeRevision(id: revisionID, number: 1, jobID: job.id, policyRevisionKey: "default:1", assertionCount: 1))
        context.insert(KurnSchemaV7.KnowledgeReview(kind: .mergeCandidate, subjectIDsData: JSONStorage.encode([project.id, team.id])))
        context.insert(KurnSchemaV7.SourceContextLink(meetingID: meetingID, contextID: occasion.id))
    }

    private func seedHarness(_ context: ModelContext) -> KurnSchemaV7.ChatSession {
        let session = KurnSchemaV7.ChatSession(meeting: nil, title: "V7 chat", turnsData: Data("[]".utf8))
        session.canonicalVersion = 1
        session.canonicalLeafID = "e1"
        session.canonicalOrdinal = 1
        session.canonicalRevision = 3
        session.legacyTurnsData = Data("[]".utf8)
        context.insert(session)
        let entry = KurnSchemaV7.HarnessSessionEntry(
            session: session, entryID: "e1", parentEntryID: nil, ordinal: 1,
            kindRaw: "agent.message.v1", createdAtUTC: "2026-11-15T00:00:00Z", payloadData: Data("{}".utf8)
        )
        let revision = KurnSchemaV7.HarnessArtifactRevision(
            session: session, artifactID: UUID(), version: 1, payloadData: Data("{}".utf8)
        )
        let record = KurnSchemaV7.HarnessSessionRecord(
            session: session, recordID: "r1", kindRaw: "draft", payloadData: Data("{}".utf8)
        )
        context.insert(entry)
        context.insert(revision)
        context.insert(record)
        entry.session = session
        revision.session = session
        record.session = session
        return session
    }

    private func seedMeeting(_ context: ModelContext) -> KurnSchemaV7.Meeting {
        let created = Date(timeIntervalSince1970: 1_760_000_000)
        let folder = KurnSchemaV7.Folder(name: "Clients", iconName: "folder.fill", colorHex: "#5E5CE6", createdAt: created)
        let tag = KurnSchemaV7.Tag(name: "Q3", colorHex: "#FF9500", createdAt: created)
        let meeting = KurnSchemaV7.Meeting(
            title: "Before page rows", createdAt: created, notes: "Written at 1.6.0.",
            languageRaw: MeetingLanguage.english.rawValue, isFavorite: true, archivedAt: nil, folder: folder
        )
        meeting.tags = [tag]
        context.insert(folder)
        context.insert(tag)
        context.insert(meeting)

        let recording = KurnSchemaV7.Recording(
            meeting: meeting, fileName: "v7.m4a", duration: 90, recordedAt: created,
            transcriptionStatusRaw: TranscriptionStatus.done.rawValue,
            transcriptionModeRaw: TranscriptionMode.onDevice.rawValue,
            captureStateRaw: RecordingCaptureState.ready.rawValue, captureRecoveryReasonRaw: nil,
            fileSize: 1_000, highlightsData: JSONStorage.encode([Highlight(timestamp: 4)])
        )
        context.insert(recording)
        let segments = [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 4, text: "Hello all.")]
        context.insert(KurnSchemaV7.Transcript(
            recording: recording, segmentsData: JSONStorage.encodeAuthoritative(segments) ?? Data(),
            language: "en", pipelineReportData: nil, createdAt: created
        ))
        context.insert(KurnSchemaV7.MeetingPhoto(
            recording: recording, fileName: "v7.jpg", capturedAt: 2, createdAt: created,
            recognizedText: "Roadmap", photoDescription: nil, descriptionProviderID: nil
        ))
        context.insert(KurnSchemaV7.Speaker(meeting: meeting, label: "Speaker 1", name: "Ana", color: "#34C759"))
        context.insert(KurnSchemaV7.Summary(
            meeting: meeting,
            sectionsData: JSONStorage.encodeAuthoritative([SummarySection(title: "Overview", body: "Hi")]) ?? Data(),
            templateName: "General", providerRaw: AIProvider.openAI.rawValue, modelRaw: "gpt-5.4",
            createdAt: created, updatedAt: created
        ))
        context.insert(KurnSchemaV7.SmartFolder(
            name: "Favorites", iconName: "star", colorHex: "#FFCC00",
            predicateData: JSONStorage.encode(MeetingFilter()), createdAt: created
        ))
        context.insert(KurnSchemaV7.SemanticChunk(
            meeting: meeting, recordingID: recording.id, text: "Hello all.", startTime: 0, endTime: 4,
            speakerLabel: "Speaker 1", vectorData: VectorData.encode([0.5, 0.5]), dimension: 2,
            modelIdentifier: "embedder-v1", createdAt: created
        ))
        context.insert(KurnSchemaV7.WikiArticle(
            meeting: meeting, bodyMarkdown: "# Notes", meetingTitleSnapshot: meeting.title, meetingDate: created,
            sourceContentHash: "v7-hash", generatorModelIdentifier: "openAI:gpt-5.4:wiki-v1",
            createdAt: created, updatedAt: created
        ))
        context.insert(KurnSchemaV7.MeetingAttachment(meeting: meeting, fileName: "v6.pdf", displayName: "Agenda", extractedText: "Budget"))
        context.insert(KurnSchemaV7.GeneratedDocument(
            title: "Independent", bodyMarkdown: "# Saved", userPrompt: "Prompt",
            sourceKindRaw: DocumentSourceKind.transcripts.rawValue, sourceNamesData: JSONStorage.encode(["Source"]),
            sourceMeetingIDsData: JSONStorage.encode([UUID]()), generatorModelIdentifier: "old-model"
        ))
        return meeting
    }
}
