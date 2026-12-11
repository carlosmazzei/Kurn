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
            let entity = try #require(try context.fetch(FetchDescriptor<KnowledgeEntity>()).first)
            #expect(entity.id == entityID && entity.canonicalName == "Example Portal")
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
            #expect(try context.fetchCount(FetchDescriptor<KnowledgeEntity>()) == 1)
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
            context.insert(KurnSchemaV7.Meeting(
                title: "Before page rows", createdAt: Date(timeIntervalSince1970: 1_760_000_000), notes: "Written at 1.6.0.",
                languageRaw: MeetingLanguage.english.rawValue, isFavorite: false, archivedAt: nil, folder: nil
            ))
            context.insert(KurnSchemaV7.KnowledgeEntity(
                id: entityID, kind: .project, canonicalName: "Example Portal", normalizedName: "example portal"
            ))
            try context.save()
        }
    }
}
