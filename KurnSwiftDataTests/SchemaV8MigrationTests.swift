//
//  SchemaV8MigrationTests.swift
//  KurnSwiftDataTests
//
//  V9 (1.8.0) removes the per-meeting article (`WikiArticle`) and its
//  `meetingArticle` jobs. A store written by the frozen V8 graph, holding one
//  row of every V8 entity, must open through the migration plan with every
//  article and article job gone and everything else intact.
//
//  Not on the main actor: a disk migration is slow, and holding the main
//  actor for it starves the time-bound main-actor suites running beside it.
//

import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

// Frozen schemas share entity names with the live classes, so these never run beside another container:
// see `SwiftDataConcurrencySensitiveTests`.
extension SwiftDataConcurrencySensitiveTests {
struct SchemaV8MigrationTests {
    @Test func realV8DiskUpgradeDeletesMeetingArticlesAndKeepsEverythingElse() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("KurnV9-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("v8.store")
        let entityID = UUID()
        let meetingID = try writeV8(url, entityID: entityID)

        let container = try ModelContainer(
            for: KurnModelGraph.schema, migrationPlan: KurnModelGraph.migrationPlan,
            configurations: [ModelConfiguration(schema: KurnModelGraph.schema, url: url)]
        )
        try withExtendedLifetime(container) {
            let context = ModelContext(container)
            let meeting = try #require(try context.fetch(FetchDescriptor<Meeting>()).first)
            #expect(meeting.id == meetingID && meeting.title == "Before the article was retired")
            #expect(meeting.summaries.count == 1 && meeting.recordings.count == 1 && meeting.attachments.count == 1)
            #expect(meeting.semanticChunks.count == 1 && meeting.speakers.count == 1)
            #expect(try context.fetchCount(FetchDescriptor<GeneratedDocument>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<SmartFolder>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<HarnessSessionEntry>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgePageProjection>()) == 1)
            // `seedKnowledge` writes two entities and one row of every other knowledge model.
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeEntity>()) == 2)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeAssertion>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeEvidence>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeEvent>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeRelation>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeRevision>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeReview>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeContext>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<SourceContextLink>()) == 1)
            let jobs = try context.fetch(FetchDescriptor<KnowledgeJob>())
            #expect(jobs.map(\.kindRaw) == [KnowledgeJobKind.extraction.rawValue])
            let entity = try #require(try context.fetch(FetchDescriptor<KnowledgeEntity>(predicate: #Predicate { $0.id == entityID })).first)
            #expect(entity.canonicalName == "Example Portal")
        }
    }

    @Test func onlyV9DropsTheArticleEntity() {
        #expect(KurnModelGraph.currentSchemaVersion == Schema.Version(1, 8, 0))
        let v8Names = Set(Schema(versionedSchema: KurnSchemaV8.self).entities.map(\.name))
        #expect(v8Names.contains("WikiArticle"))
        let removed = v8Names.subtracting(KurnModelGraph.schema.entities.map(\.name))
        #expect(removed == ["WikiArticle"])
    }

    // MARK: - Fixture

    private func writeV8(_ url: URL, entityID: UUID) throws -> UUID {
        let schema = Schema(versionedSchema: KurnSchemaV8.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        return try withExtendedLifetime(container) {
            let context = ModelContext(container)
            let meeting = seedMeeting(context)
            _ = seedHarness(context)
            seedKnowledge(meetingID: meeting.id, entityID: entityID, in: context)
            for state in ["pending", "succeeded"] {
                let article = KurnSchemaV8.KnowledgeJob(
                    idempotencyKey: "knowledge.article.v1:\(state)", kind: .extraction,
                    meetingID: meeting.id, pipelineVersion: "wiki-v1"
                )
                article.kindRaw = "meetingArticle"
                article.stateRaw = state
                context.insert(article)
            }
            context.insert(KurnSchemaV8.KnowledgePageProjection(
                scopeKey: "scope-a", entityID: entityID, claimDigest: "0123456789abcdef", pageData: Data("{}".utf8)
            ))
            try context.save()
            return meeting.id
        }
    }

    private func seedKnowledge(meetingID: UUID, entityID: UUID, in context: ModelContext) {
        let revisionID = UUID()
        let project = KurnSchemaV8.KnowledgeEntity(id: entityID, kind: .project, canonicalName: "Example Portal", normalizedName: "example portal")
        let team = KurnSchemaV8.KnowledgeEntity(kind: .team, canonicalName: "Platform", normalizedName: "platform")
        let occasion = KurnSchemaV8.KnowledgeContext(kind: .internalMeeting, name: "Weekly sync")
        let job = KurnSchemaV8.KnowledgeJob(
            idempotencyKey: "meeting:\(meetingID):fingerprint:extractor-v1:1.6.0",
            kind: .extraction, meetingID: meetingID, pipelineVersion: "extractor-v1"
        )
        let assertion = KurnSchemaV8.KnowledgeAssertion(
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
        context.insert(KurnSchemaV8.KnowledgeEvidence(
            assertionID: assertion.id, meetingID: meetingID, transcriptFingerprint: "fingerprint",
            segmentIDsData: JSONStorage.encode(["s1"]), quote: "Platform owns the portal.",
            quoteHash: "hash", startMs: 0, endMs: 4_000
        ))
        context.insert(KurnSchemaV8.KnowledgeEvent(
            entityID: project.id, kind: .assigned, assertionID: assertion.id,
            occurredAt: KnowledgeTemporalValue(text: "2026-11-05", precision: .day),
            sourceMeetingID: meetingID, revisionID: revisionID
        ))
        context.insert(KurnSchemaV8.KnowledgeRelation(
            subjectEntityID: team.id, predicate: .owns, objectEntityID: project.id,
            assertionID: assertion.id, revisionID: revisionID
        ))
        context.insert(KurnSchemaV8.KnowledgeRevision(id: revisionID, number: 1, jobID: job.id, policyRevisionKey: "default:1", assertionCount: 1))
        context.insert(KurnSchemaV8.KnowledgeReview(kind: .mergeCandidate, subjectIDsData: JSONStorage.encode([project.id, team.id])))
        context.insert(KurnSchemaV8.SourceContextLink(meetingID: meetingID, contextID: occasion.id))
    }

    private func seedHarness(_ context: ModelContext) -> KurnSchemaV8.ChatSession {
        let session = KurnSchemaV8.ChatSession(meeting: nil, title: "V8 chat", turnsData: Data("[]".utf8))
        session.canonicalVersion = 1
        session.canonicalLeafID = "e1"
        session.canonicalOrdinal = 1
        session.canonicalRevision = 3
        session.legacyTurnsData = Data("[]".utf8)
        context.insert(session)
        let entry = KurnSchemaV8.HarnessSessionEntry(
            session: session, entryID: "e1", parentEntryID: nil, ordinal: 1,
            kindRaw: "agent.message.v1", createdAtUTC: "2026-11-15T00:00:00Z", payloadData: Data("{}".utf8)
        )
        let revision = KurnSchemaV8.HarnessArtifactRevision(
            session: session, artifactID: UUID(), version: 1, payloadData: Data("{}".utf8)
        )
        let record = KurnSchemaV8.HarnessSessionRecord(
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

    private func seedMeeting(_ context: ModelContext) -> KurnSchemaV8.Meeting {
        let created = Date(timeIntervalSince1970: 1_760_000_000)
        let folder = KurnSchemaV8.Folder(name: "Clients", iconName: "folder.fill", colorHex: "#5E5CE6", createdAt: created)
        let tag = KurnSchemaV8.Tag(name: "Q3", colorHex: "#FF9500", createdAt: created)
        let meeting = KurnSchemaV8.Meeting(
            title: "Before the article was retired", createdAt: created, notes: "Written at 1.7.0.",
            languageRaw: MeetingLanguage.english.rawValue, isFavorite: true, archivedAt: nil, folder: folder
        )
        meeting.tags = [tag]
        context.insert(folder)
        context.insert(tag)
        context.insert(meeting)

        let recording = KurnSchemaV8.Recording(
            meeting: meeting, fileName: "v8.m4a", duration: 90, recordedAt: created,
            transcriptionStatusRaw: TranscriptionStatus.done.rawValue,
            transcriptionModeRaw: TranscriptionMode.onDevice.rawValue,
            captureStateRaw: RecordingCaptureState.ready.rawValue, captureRecoveryReasonRaw: nil,
            fileSize: 1_000, highlightsData: JSONStorage.encode([Highlight(timestamp: 4)])
        )
        context.insert(recording)
        let segments = [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 4, text: "Hello all.")]
        context.insert(KurnSchemaV8.Transcript(
            recording: recording, segmentsData: JSONStorage.encodeAuthoritative(segments) ?? Data(),
            language: "en", pipelineReportData: nil, createdAt: created
        ))
        context.insert(KurnSchemaV8.MeetingPhoto(
            recording: recording, fileName: "v8.jpg", capturedAt: 2, createdAt: created,
            recognizedText: "Roadmap", photoDescription: nil, descriptionProviderID: nil
        ))
        context.insert(KurnSchemaV8.Speaker(meeting: meeting, label: "Speaker 1", name: "Ana", color: "#34C759"))
        context.insert(KurnSchemaV8.Summary(
            meeting: meeting,
            sectionsData: JSONStorage.encodeAuthoritative([SummarySection(title: "Overview", body: "Hi")]) ?? Data(),
            templateName: "General", providerRaw: AIProvider.openAI.rawValue, modelRaw: "gpt-5.4",
            createdAt: created, updatedAt: created
        ))
        context.insert(KurnSchemaV8.SmartFolder(
            name: "Favorites", iconName: "star", colorHex: "#FFCC00",
            predicateData: JSONStorage.encode(MeetingFilter()), createdAt: created
        ))
        context.insert(KurnSchemaV8.SemanticChunk(
            meeting: meeting, recordingID: recording.id, text: "Hello all.", startTime: 0, endTime: 4,
            speakerLabel: "Speaker 1", vectorData: VectorData.encode([0.5, 0.5]), dimension: 2,
            modelIdentifier: "embedder-v1", createdAt: created
        ))
        context.insert(KurnSchemaV8.WikiArticle(
            meeting: meeting, bodyMarkdown: "# Notes", meetingTitleSnapshot: meeting.title, meetingDate: created,
            sourceContentHash: "v8-hash", generatorModelIdentifier: "openAI:gpt-5.4:wiki-v1",
            createdAt: created, updatedAt: created
        ))
        context.insert(KurnSchemaV8.MeetingAttachment(meeting: meeting, fileName: "v6.pdf", displayName: "Agenda", extractedText: "Budget"))
        context.insert(KurnSchemaV8.GeneratedDocument(
            title: "Independent", bodyMarkdown: "# Saved", userPrompt: "Prompt",
            sourceKindRaw: DocumentSourceKind.transcripts.rawValue, sourceNamesData: JSONStorage.encode(["Source"]),
            sourceMeetingIDsData: JSONStorage.encode([UUID]()), generatorModelIdentifier: "old-model"
        ))
        return meeting
    }
}
}
