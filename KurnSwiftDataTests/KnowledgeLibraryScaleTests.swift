import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
    /// K8.3/K8.4: what the stored-page reads cost at the library bound — 256 meetings holding 2,048 stored
    /// entity pages of 5–40 claims each. The meetings and the first entities go through the real compile and
    /// publication path; the bulk of the pages are realistic `KnowledgePageProjection` rows written directly,
    /// because compiling 256 meetings would make the test about the write path it is not measuring. Timings are
    /// printed as `[knowledge-library-scale]` lines like K6.3's `[knowledge-scale]`: no threshold is asserted,
    /// only correctness and that a bound is refused rather than truncated.
    @MainActor
    struct KnowledgeLibraryScaleTests {
        private struct Generator: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state = state &+ 0x9e37_79b9_7f4a_7c15
                var value = state
                value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
                value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
                return value ^ (value >> 31)
            }
        }

        private func milliseconds(_ body: () throws -> Void) rethrows -> Double {
            let elapsed = try ContinuousClock().measure(body)
            return Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
        }

        private func report(_ stage: String, _ ms: Double) {
            print("[knowledge-library-scale] stage=\(stage) ms=\(String(format: "%.1f", ms))")
        }

        /// 256 meetings with the fixture's synthetic transcript each; the first two are compiled for real so
        /// `get_library_entity` has claims to read, then the scope's stored pages are filled to `pages` rows:
        /// each synthetic entity relates to one shared "backbone" entity 5–40 times, which makes the backbone
        /// the library's busiest entity as well.
        /// The seeded store: its fixture, the scope key the synthetic pages were written under, and one
        /// really compiled entity for `get_library_entity` (the library token's wiki is empty by design).
        private struct Seeded {
            let fixture: KnowledgeWikiProjectionTests.Fixture
            let key: String
            let realEntity: (id: UUID, name: String)
        }

        private func library(pages target: Int = 2_048, seed: UInt64 = 7) async throws -> Seeded {
            let helpers = KnowledgeWikiProjectionTests()
            let fx = try helpers.fixture(count: KnowledgeSourceSet.libraryMaximumMeetings)
            let auth = fx.auth
            try await helpers.compile(fx, meetingID: fx.meetings[0].id, withAction: true, withBlock: true)
            try await helpers.compile(fx, meetingID: fx.meetings[1].id, withAction: true)
            let token = try await fx.store.libraryProjectionToken(meetingIDs: fx.ids, scope: "workspace",
                                                                 authorization: { auth })
            _ = try await fx.store.publishPendingWikiPages(token, authorization: { auth })
            let key = try KnowledgePageRows.scopeKey(scope: "workspace", meetingIDs: fx.ids,
                                                   policyRevisionKey: token.policyRevisionKey)
            let realRow = try #require(fx.context.fetch(FetchDescriptor<KnowledgeEntity>())
                .sorted { $0.id.uuidString < $1.id.uuidString }.first)

            var rng = Generator(state: seed)
            func nextID() -> UUID {
                let bytes = (rng.next(), rng.next())
                return withUnsafeBytes(of: bytes) { UUID(uuid: $0.load(as: uuid_t.self)) }
            }
            var stored = try fx.context.fetchCount(FetchDescriptor<KnowledgePageProjection>(
                predicate: #Predicate { $0.scopeKey == key }))
            var serial = 0
            while stored < target {
                // One backbone per batch so its page legitimately holds hundreds of claims.
                let batch = (0..<64).map { _ in
                    serial += 1
                    return KnowledgeWikiSnapshot.Entity(id: nextID(), kind: serial % 2 == 0 ? .project : .team,
                        name: "Scale entity \(serial)", aliases: ["Alias \(serial)"])
                }
                let hub = KnowledgeWikiSnapshot.Entity(id: nextID(), kind: .project, name: "Scale backbone \(serial)")
                var facts: [KnowledgeWikiSnapshot.Fact] = []
                for entity in batch {
                    let claims = 5 + Int(rng.next() % 36)
                    for claim in 0..<claims {
                        facts.append(.init(id: nextID(), subjectID: entity.id, predicate: .relatesTo, objectID: hub.id,
                            qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport,
                                              authority: .attributed, confidence: .medium, review: .machineExtracted),
                            source: .init(meetingID: fx.meetings[claim % fx.meetings.count].id,
                                          recordedAt: Date(timeIntervalSince1970: 1_790_000_000),
                                          evidence: [.init(id: nextID(), recordingID: nextID(), segmentIDs: ["s1"],
                                                           quote: "A quote \(serial).", startMs: 0, endMs: 1_000,
                                                           attributedSpeaker: "Speaker 1")])))
                    }
                }
                for page in try KnowledgeWikiProjector.project(.init(revision: 0, entities: batch + [hub], facts: facts))
                where stored < target {
                    let form = try KnowledgePageRows.storedForm(page)
                    fx.context.insert(KnowledgePageProjection(scopeKey: key, entityID: page.entity.id,
                        claimDigest: try KnowledgePageDigest.of(form.page), pageData: form.data))
                    stored += 1
                }
                try fx.context.save()
            }
            return Seeded(fixture: fx, key: key, realEntity: (realRow.id, realRow.canonicalName))
        }

        @Test func theLibraryReadsAtTheBound() async throws {
            let seeded = try await library()
            let fx = seeded.fixture
            let key = seeded.key
            let realEntity = seeded.realEntity
            let auth = fx.auth

            // Where the time goes: fetching the rows vs decoding every stored page (which `entities` does).
            let context = ModelContext(fx.container)
            var rows: [KnowledgePageProjection] = []
            report("fetch_rows", try milliseconds {
                rows = try context.fetch(FetchDescriptor<KnowledgePageProjection>(
                    predicate: #Predicate { $0.scopeKey == key }))
            })
            #expect(rows.count == 2_048)
            var decoded = 0
            report("decode_pages", milliseconds {
                decoded = rows.reduce(0) { count, row in
                    count + (JSONStorage.decodeAuthoritative(KnowledgeWikiPage.self, from: row.pageData)
                        .decodedValue == nil ? 0 : 1)
                }
            })
            #expect(decoded == 2_048)

            var first: (entities: [KnowledgePageRows.LibraryEntity], total: Int) = ([], 0)
            report("entities_first_page", try await millisecondsAsync {
                first = try await fx.store.libraryEntities(meetingIDs: fx.ids, scope: "workspace", offset: 0, limit: 50,
                                                          authorization: { auth })
            })
            #expect(first.total == 2_048 && first.entities.count == 50)
            var warm = first
            report("entities_first_page_warm", try await millisecondsAsync {
                warm = try await fx.store.libraryEntities(meetingIDs: fx.ids, scope: "workspace", offset: 0, limit: 50,
                                                         authorization: { auth })
            })
            #expect(warm == first)

            var second = first
            report("entities_second_page", try await millisecondsAsync {
                second = try await fx.store.libraryEntities(meetingIDs: fx.ids, scope: "workspace", offset: 50,
                                                          limit: 50, authorization: { auth })
            })
            #expect(second.total == 2_048 && second.entities.count == 50)
            #expect(Set(second.entities.map(\.id)).isDisjoint(with: Set(first.entities.map(\.id))))

            var query: (entities: [KnowledgePageRows.LibraryEntity], total: Int) = ([], 0)
            report("entities_two_token_query", try await millisecondsAsync {
                query = try await fx.store.libraryEntities(meetingIDs: fx.ids, scope: "workspace", offset: 0, limit: 50,
                                                          query: "scale entity", authorization: { auth })
            })
            #expect(query.total < 2_048 && !query.entities.isEmpty)
            #expect(query.entities.allSatisfy { $0.name.hasPrefix("Scale entity") })

            var status = KnowledgePageRows.Status(storedPages: 0, pendingRevisions: 0, pendingIsEverything: false)
            report("library_status", try await millisecondsAsync {
                status = try await fx.store.libraryStatus(meetingIDs: fx.ids, scope: "workspace", authorization: { auth })
            })
            #expect(status == .init(storedPages: 2_048, pendingRevisions: 0, pendingIsEverything: false))

            // The tools through the same reads Ask uses (K8.4).
            let source = Self.librarySource(store: fx.store, auth: auth)
            var busiest: AgentToolOutput!
            report("search_library_busiest", try await millisecondsAsync {
                busiest = try await Self.tool("search_library", [:], source: source, meetings: fx.ids)
            })
            #expect(!busiest.isError && busiest.content.contains("Scale backbone")
                    && busiest.content.contains("library: 256 meetings"))
            var named: AgentToolOutput!
            report("search_library_query", try await millisecondsAsync {
                named = try await Self.tool("search_library", ["query": .string("entity 42")],
                                            source: source, meetings: fx.ids)
            })
            #expect(!named.isError && named.content.contains("Scale entity 42"))
            var entity: AgentToolOutput!
            report("get_library_entity", try await millisecondsAsync {
                entity = try await Self.tool("get_library_entity", ["entityID": .string(realEntity.id.uuidString)],
                                             source: source, meetings: fx.ids)
            })
            #expect(!entity.isError && entity.content.contains(realEntity.name))

            // Past the bound the read is refused, never truncated.
            let tooMany = Set((0...KnowledgeSourceSet.libraryMaximumMeetings).map { _ in UUID() })
            await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
                try await fx.store.libraryEntities(meetingIDs: tooMany, scope: "workspace", authorization: { auth })
            }
        }

        /// The tool surface wired to the real store reads, as `KnowledgeLibraryCoordinator` wires it.
        private static func librarySource(store: KnowledgeStore,
                                          auth: KnowledgeWikiAuthorization) -> ChatKnowledgeSource {
            let library = ChatKnowledgeLibrary(
                entities: { meetings, offset, limit, query, order in
                    try await store.libraryEntities(meetingIDs: meetings, scope: "workspace", offset: offset,
                        limit: limit, query: query, order: order, authorization: { auth })
                },
                page: { meetings, id in
                    try await store.currentWikiPage(entityID: id, meetingIDs: meetings, scope: "workspace",
                                                    authorization: { auth })
                })
            return ChatKnowledgeSource(
                read: { _, _ in throw KnowledgeWikiStoreError.scopeDenied },
                authorization: { requested in
                    KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: requested,
                                                 policies: [KnowledgeProcessingPolicy()], sourceClassifications: [.internal])
                },
                remoteConsent: { _ in true }, library: library)
        }

        private static func tool(_ name: String, _ arguments: [String: JSONValue], source: ChatKnowledgeSource,
                                 meetings: Set<UUID>) async throws -> AgentToolOutput {
            let tools = ChatKnowledgeLibraryTools.make(source: source, meetings: meetings, provider: .appleOnDevice)
            return try await #require(tools.first { $0.spec.name == name }).execute(.object(arguments))
        }

        private func millisecondsAsync(_ body: () async throws -> Void) async rethrows -> Double {
            let start = ContinuousClock().now
            try await body()
            let elapsed = ContinuousClock().now - start
            return Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
        }
    }
}
