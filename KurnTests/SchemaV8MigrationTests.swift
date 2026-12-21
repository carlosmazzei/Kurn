//
//  SchemaV8MigrationTests.swift
//  KurnTests
//
//  V9 (1.8.0) removes the per-meeting article (`WikiArticle`) and its
//  `meetingArticle` jobs. A store written by the frozen V8 graph must open
//  through the migration plan with every article and article job gone, and
//  with its meetings, summaries and canonical knowledge jobs intact.
//

import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

@MainActor
struct SchemaV8MigrationTests {
    @Test func realV8DiskUpgradeDeletesMeetingArticlesAndKeepsEverythingElse() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("KurnV9-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("v8.store")
        let meetingID = try writeV8(url)

        let container = try ModelContainer(
            for: KurnModelGraph.schema, migrationPlan: KurnModelGraph.migrationPlan,
            configurations: [ModelConfiguration(schema: KurnModelGraph.schema, url: url)]
        )
        try withExtendedLifetime(container) {
            let context = container.mainContext
            let meeting = try #require(try context.fetch(FetchDescriptor<Meeting>()).first)
            #expect(meeting.id == meetingID && meeting.title == "Before the article was retired")
            #expect(meeting.summaries.count == 1)
            let jobs = try context.fetch(FetchDescriptor<KnowledgeJob>())
            #expect(jobs.map(\.kindRaw) == [KnowledgeJobKind.extraction.rawValue])
            #expect(KurnModelGraph.schema.entities.contains { $0.name == "WikiArticle" } == false)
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

    private func writeV8(_ url: URL) throws -> UUID {
        let schema = Schema(versionedSchema: KurnSchemaV8.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        return try withExtendedLifetime(container) {
            let context = container.mainContext
            let created = Date(timeIntervalSince1970: 1_770_000_000)
            let meeting = KurnSchemaV8.Meeting(
                title: "Before the article was retired", createdAt: created, notes: "",
                languageRaw: MeetingLanguage.english.rawValue, isFavorite: false, archivedAt: nil, folder: nil
            )
            context.insert(meeting)
            let sections = [SummarySection(title: "Overview", body: "Kept.", items: [])]
            context.insert(KurnSchemaV8.Summary(
                meeting: meeting, sectionsData: JSONStorage.encodeAuthoritative(sections) ?? Data(),
                templateName: "General", providerRaw: AIProvider.openAI.rawValue, modelRaw: "model", createdAt: created
            ))
            context.insert(KurnSchemaV8.WikiArticle(
                meeting: meeting, bodyMarkdown: "# Notes", meetingTitleSnapshot: meeting.title,
                meetingDate: created, sourceContentHash: "hash", generatorModelIdentifier: "openAI:model:wiki-v1"
            ))
            for state in ["pending", "succeeded"] {
                let article = KurnSchemaV8.KnowledgeJob(
                    idempotencyKey: "knowledge.article.v1:\(state)", kind: .extraction,
                    meetingID: meeting.id, pipelineVersion: "wiki-v1"
                )
                article.kindRaw = "meetingArticle"
                article.stateRaw = state
                context.insert(article)
            }
            context.insert(KurnSchemaV8.KnowledgeJob(
                idempotencyKey: "meeting:\(meeting.id):fingerprint:extractor-v2", kind: .extraction,
                meetingID: meeting.id, pipelineVersion: "extractor-v2"
            ))
            try context.save()
            return meeting.id
        }
    }
}
