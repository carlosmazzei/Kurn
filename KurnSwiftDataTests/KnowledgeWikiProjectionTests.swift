import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests {
@MainActor
struct KnowledgeWikiProjectionTests {
    struct Fixture {
        let container: ModelContainer
        let context: ModelContext
        let meetings: [Meeting]
        let store: KnowledgeStore
        var auth: KnowledgeWikiAuthorization
        var ids: Set<UUID> { Set(meetings.map(\.id)) }
    }

    func fixture(count: Int = 1) throws -> Fixture {
        let schema = KurnModelGraph.schema
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let meetings = (0..<count).map { index in
            let meeting = Meeting(title: "Example planning \(index)")
            context.insert(meeting)
            let recording = Recording(meeting: meeting, fileName: "synthetic-\(index).m4a", duration: 2)
            context.insert(recording)
            let transcript = Transcript(recording: recording, segments: [TranscriptSegment(speakerLabel: "Speaker 1",
                startTime: 0, endTime: 2, text: "Example portal depends on Example service.")], language: "en")
            context.insert(transcript)
            recording.transcript = transcript
            return meeting
        }
        try context.save()
        return Fixture(container: container, context: context, meetings: meetings, store: KnowledgeStore(modelContainer: container),
            auth: KnowledgeWikiAuthorization(featureEnabled: true, meetingIDs: Set(meetings.map(\.id)),
                policies: [KnowledgeProcessingPolicy()], sourceClassifications: [.internal]))
    }

    func compile(_ f: Fixture, meetingID: UUID? = nil, scope: String = "workspace", version: String = "synthetic-v1",
                         withAction: Bool = false, withBlock: Bool = false) async throws {
        let auth = f.auth.extraction
        let token = try await f.store.snapshot(meetingID: meetingID ?? f.meetings[0].id, scope: scope,
            provider: .appleOnDevice, authorization: { auth })
        let source = try #require(token.recordings.first)
        let segment = try #require(source.segments.first)
        let anchor = segment.id.uuidString.lowercased()
        let evidence: [[String: Any]] = source.segments.map { ["segmentIDs": [$0.id.uuidString.lowercased()], "quote": $0.text] }
        var entities: [[String: Any]] = [["ref": "e1", "kind": "project", "name": "Example portal", "aliases": ["Portal"]],
                                         ["ref": "e2", "kind": "project", "name": "Example service", "aliases": []]]
        var assertions: [[String: Any]] = [["ref": "a1", "subject": "e1", "predicate": "dependsOn", "object": "e2",
            "modality": "reported", "polarity": "negative", "claimKind": "internalStatusReport", "authorityStatus": "attributed",
            "confidence": "medium", "attributedToSegmentID": anchor,
            "validFrom": ["text": "2026-11", "precision": "month"], "evidence": evidence]]
        if withBlock {
            assertions.append(["ref": "a4", "subject": "e1", "predicate": "blocks", "object": "e2",
                "modality": "reported", "polarity": "positive", "claimKind": "internalStatusReport", "authorityStatus": "attributed",
                "confidence": "medium", "attributedToSegmentID": anchor, "evidence": evidence])
        }
        if withAction {
            entities.append(["ref": "e3", "kind": "actionItem", "name": "Example task", "aliases": []])
            let base: [String: Any] = ["subject": "e3", "modality": "reported", "polarity": "positive",
                "claimKind": "internalStatusReport", "authorityStatus": "attributed", "confidence": "medium",
                "attributedToSegmentID": anchor, "evidence": evidence]
            assertions.append(base.merging(["ref": "a2", "predicate": "hasStatus", "value": ["type": "enum", "value": "completed"],
                "validFrom": ["text": "2026-11-05", "precision": "day"]]) { $1 })
            assertions.append(base.merging(["ref": "a3", "predicate": "dueOn",
                "value": ["type": "date", "value": "2026-11-10", "precision": "day"],
                "validFrom": ["text": "2026-11-01", "precision": "day"]]) { $1 })
        }
        let wire: [String: Any] = ["version": 1, "entities": entities, "assertions": assertions,
            "events": [], "examinedSegmentIDs": source.segments.map { $0.id.uuidString.lowercased() }]
        let document = try JSONDecoder().decode(KnowledgeExtraction.self, from: JSONSerialization.data(withJSONObject: wire))
        let result = KnowledgeExtractionService.Result(transcriptFingerprint: try #require(source.fingerprint), strategy: .fullContext,
            passes: [document], examinedSegmentIDs: [anchor], targetedPassCount: 0)
        _ = try await f.store.commit(KnowledgeCommitRequest(snapshot: token, extractorVersion: version, schemaVersion: 1, provider: .appleOnDevice,
            compilations: [try KnowledgeRecordingCompilation(recordingID: source.id, result: result)]), authorization: { auth })
    }

    func snapshot(_ f: Fixture, ids: Set<UUID>? = nil, scope: String = "workspace") async throws -> KnowledgeWikiProjectionSnapshot {
        let auth = f.auth
        return try await f.store.wikiProjectionSnapshot(meetingIDs: ids ?? f.ids, scope: scope, authorization: { auth })
    }

    private func publish(_ f: Fixture, snapshot: KnowledgeWikiProjectionSnapshot? = nil,
                         narratives: [KnowledgeWikiNarrative] = [],
                         communityNarratives: [KnowledgeCommunityNarrative.Narrative] = []) async throws -> KnowledgeWikiProjection {
        let token: KnowledgeWikiProjectionSnapshot
        if let snapshot { token = snapshot } else { token = try await self.snapshot(f) }
        let auth = f.auth
        return try await f.store.publishWikiProjection(token, narratives: narratives, communityNarratives: communityNarratives,
                                                       authorization: { auth })
    }

    private func read(_ f: Fixture, ids: Set<UUID>? = nil) async throws -> KnowledgeWikiProjection? {
        let auth = f.auth
        return try await f.store.wikiProjection(meetingIDs: ids ?? f.ids, scope: "workspace", authorization: { auth })
    }

    private func projectionJob(_ context: ModelContext) throws -> KnowledgeJob {
        let kind = KnowledgeJobKind.projection.rawValue
        return try #require(context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.kindRaw == kind })).first)
    }

    @Test func browserReadsAuthorizedMetadataAndTranscriptWithoutWritingOrAcknowledgingOutbox() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id)
        try await compile(f, meetingID: f.meetings[1].id)
        let token = try await snapshot(f)
        let fact = try #require(token.wiki.facts.first { $0.source.meetingID == f.meetings[0].id })
        let evidence = try #require(fact.source.evidence.first)
        let selection = KnowledgeEvidenceSelection(assertionID: fact.id, evidenceID: evidence.id)
        let count = try ModelContext(f.container).fetchCount(FetchDescriptor<KnowledgeJob>())
        let pending = try await f.store.pendingProjection()?.number
        let auth = f.auth
        let read = try await f.store.browserRead(meetingIDs: f.ids, selection: selection, authorization: { auth })
        #expect(read.meetingTitles == Dictionary(uniqueKeysWithValues: f.meetings.map { ($0.id, $0.title) }))
        #expect(read.selectedEvidence?.entry.fact == fact)
        #expect(read.selectedEvidence?.evidence == evidence)
        #expect(read.selectedEvidence?.fileName == f.meetings[0].recordings.first?.fileName)
        #expect(read.selectedEvidence?.segments == f.meetings[0].recordings.first?.transcript?.segments)
        #expect(try ModelContext(f.container).fetchCount(FetchDescriptor<KnowledgeJob>()) == count)
        #expect(try await f.store.pendingProjection()?.number == pending)
    }

    @Test func aQuotingReadCarriesTheTurnsEachClaimCitesTimedFromTheStartOfTheMeeting() async throws {
        let f = try fixture(count: 1)
        try await compile(f)
        let auth = f.auth
        let plain = try await f.store.browserRead(meetingIDs: f.ids, authorization: { auth })
        #expect(plain.citedTurns.isEmpty)
        let read = try await f.store.browserRead(meetingIDs: f.ids, quotingTurns: true, authorization: { auth })
        let segments = try #require(f.meetings[0].recordings.first?.transcript?.segments)
        let evidence = read.pages.flatMap { $0.sections.flatMap(\.entries) }.flatMap(\.fact.source.evidence)
        #expect(!evidence.isEmpty)
        for cited in evidence {
            let turns = try #require(read.citedTurns[cited.id])
            #expect(turns == segments.filter { cited.segmentIDs.contains($0.id.uuidString.lowercased()) } && !turns.isEmpty)
        }
    }

    @Test func anEntityBrowserReadHoldsTheSamePageAsTheFullReadAndNothingElse() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id, withAction: true, withBlock: true)
        try await compile(f, meetingID: f.meetings[1].id, withAction: true)
        let auth = f.auth
        let full = try await f.store.browserRead(meetingIDs: f.ids, authorization: { auth })
        #expect(full.pages.count >= 3)
        for page in full.pages {
            let narrow = try await f.store.browserRead(meetingIDs: f.ids, entityID: page.entity.id, authorization: { auth })
            #expect(narrow.pages == [page])
            #expect(narrow.revision == full.revision && narrow.meetingIDs == full.meetingIDs)
            #expect(narrow.meetingTitles == full.meetingTitles)
        }
        await #expect(throws: (any Error).self) {
            try await f.store.browserRead(meetingIDs: f.ids, entityID: UUID(), authorization: { auth })
        }
    }

    @Test func searchReadsEmbeddingPermissionSeparatelyAndDropsInvalidatedDocuments() async throws {
        var f = try fixture()
        f.auth.policies[0].allowedOperations.remove(.embedding)
        try await compile(f)
        let auth = f.auth
        let before = try await f.store.browserRead(meetingIDs: f.ids, authorization: { auth })
        #expect(!before.allowsEmbedding)
        #expect(!before.policyRevisionKey.isEmpty)
        let initial = try KnowledgeSearchIndex(pages: before.pages, meetingIDs: f.ids)
        #expect(try initial.search(query: "Portal").contains { $0.kind == .alias })
        let jobs = try f.context.fetchCount(FetchDescriptor<KnowledgeJob>())
        let transcript = try #require(f.meetings[0].recordings[0].transcript)
        var segments = transcript.segments
        segments[0].text = "The previously indexed source has changed."
        transcript.segments = segments
        try f.context.save()
        let after = try await f.store.browserRead(meetingIDs: f.ids, authorization: { auth })
        #expect(try KnowledgeSearchIndex(pages: after.pages, meetingIDs: f.ids).search(query: "Portal").isEmpty)
        #expect(try f.context.fetchCount(FetchDescriptor<KnowledgeJob>()) == jobs)
        var enabled = auth
        enabled.policies[0].allowedOperations.insert(.embedding)
        enabled.policies[0].revision += 1
        let changedPolicy = enabled
        let changed = try await f.store.browserRead(meetingIDs: f.ids, authorization: { changedPolicy })
        #expect(changed.allowsEmbedding)
        #expect(changed.policyRevisionKey != before.policyRevisionKey)
    }

    @Test func browserRejectsUnselectedEvidenceAndRevokedSourceSets() async throws {
        let f = try fixture(count: 2)
        try await compile(f)
        let token = try await snapshot(f)
        let fact = try #require(token.wiki.facts.first)
        let selection = KnowledgeEvidenceSelection(assertionID: fact.id, evidenceID: try #require(fact.source.evidence.first?.id))
        let auth = f.auth
        let otherID = try #require(f.meetings.first { $0.id != fact.source.meetingID }?.id)
        await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
            try await f.store.browserRead(meetingIDs: [otherID], selection: selection, authorization: { auth })
        }
        let restricted = KnowledgeSourceAuthorization(featureEnabled: true, meetingIDs: [otherID],
            policies: auth.policies, sourceClassifications: [.internal])
        await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
            try await f.store.browserRead(meetingIDs: f.ids, authorization: { restricted })
        }
        await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
            try await f.store.browserRead(meetingIDs: f.ids,
                selection: .init(assertionID: fact.id, evidenceID: UUID()), authorization: { auth })
        }
    }

    @Test func browserRefetchDropsChangedEvidenceAndDeniesNewContextPolicy() async throws {
        let f = try fixture()
        try await compile(f)
        let token = try await snapshot(f)
        let fact = try #require(token.wiki.facts.first)
        let selection = KnowledgeEvidenceSelection(assertionID: fact.id, evidenceID: try #require(fact.source.evidence.first?.id))
        let transcript = try #require(f.meetings[0].recordings.first?.transcript)
        var segments = transcript.segments
        segments[0].text = "A different synthetic passage."
        transcript.segments = segments
        try f.context.save()
        let auth = f.auth
        let read = try await f.store.browserRead(meetingIDs: f.ids, authorization: { auth })
        #expect(read.pages.isEmpty)
        await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
            try await f.store.browserRead(meetingIDs: f.ids, selection: selection, authorization: { auth })
        }
        let occasion = KnowledgeContext(kind: .unknown, name: "Example private context", policyID: UUID().uuidString)
        f.context.insert(occasion)
        f.context.insert(SourceContextLink(meetingID: f.meetings[0].id, contextID: occasion.id))
        try f.context.save()
        await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
            try await f.store.browserRead(meetingIDs: f.ids, authorization: { auth })
        }
    }

    @Test func publishesEvidenceBackedPagesAtomicallyAndReadsAfterWriterRecreation() async throws {
        let f = try fixture()
        try await compile(f)
        let projection = try await publish(f)
        #expect(projection.pages.count == 2)
        #expect(projection.snapshot.facts.count == 1)
        let fact = try #require(projection.snapshot.facts.first)
        #expect(fact.qualifiers.polarity == .negative)
        #expect(fact.source.evidence.first?.attributedSpeaker == "Speaker 1")
        #expect(projection.pages[0].markdown.contains("evidence:"))
        #expect(try await f.store.pendingProjection() == nil)
        #expect(try await publish(f) == projection)
        #expect(try ModelContext(f.container).fetchCount(FetchDescriptor<KnowledgeJob>()) == 2)
        let reopened = KnowledgeStore(modelContainer: f.container)
        let auth = f.auth
        #expect(try await reopened.wikiProjection(meetingIDs: f.ids, scope: "workspace", authorization: { auth }) == projection)
        #expect(try await f.store.queuedJobs(kinds: [KnowledgeJobKind.projection.rawValue]).isEmpty)
        #expect(try ModelContext(f.container).fetchCount(FetchDescriptor<KnowledgeAssertion>()) == 1)
    }

    @Test func communityNarrativesAreStoredOnlyWhileTheyStayCurrent() async throws {
        let f = try fixture(count: 2)
        let one: Set<UUID> = [f.meetings[0].id]
        try await compile(f, withBlock: true)
        let token = try await snapshot(f, ids: one)
        let pages = try KnowledgeWikiProjector.project(token.wiki)
        let community = try #require(try KnowledgeCommunities.detect(pages: pages).communities.first)
        let cited = try #require(community.claimIDs.first)
        let good = KnowledgeCommunityNarrative.Narrative(memberHash: community.memberHash, paragraphs: [.init(text: "A pair.", claimIDs: [cited])])
        let foreign = KnowledgeCommunityNarrative.Narrative(memberHash: "0123456789abcdef", paragraphs: [.init(text: "Gone.", claimIDs: [cited])])
        let lost = KnowledgeCommunityNarrative.Narrative(memberHash: community.memberHash, paragraphs: [.init(text: "Lost.", claimIDs: [UUID()])])

        #expect(try await publish(f, snapshot: token, communityNarratives: [foreign, lost]).communityNarratives == [])
        let published = try await publish(f, snapshot: token, communityNarratives: [foreign, good])
        #expect(published.communityNarratives == [good])
        let auth = f.auth
        #expect(await f.store.storedCommunityNarratives(meetingIDs: one, scope: "workspace", authorization: { auth }) == [good])
        #expect(try await read(f, ids: one)?.communityNarratives == [good])
        let browsed = try await f.store.browserRead(meetingIDs: one, authorization: { auth })
        #expect(browsed.communityNarratives == [good])

        // Compiling an unrelated meeting advances the global revision; the overview stays readable, since the reader
        // still checks it against the communities its own pages detect.
        try await compile(f, meetingID: f.meetings[1].id)
        #expect(try await read(f, ids: one) == nil)
        let afterOther = try await f.store.browserRead(meetingIDs: one, authorization: { auth })
        #expect(afterOther.communityNarratives == [good])

        let fresh = try await snapshot(f, ids: one)
        #expect(try await publish(f, snapshot: fresh, communityNarratives: []).communityNarratives == [])
        #expect(await f.store.storedCommunityNarratives(meetingIDs: [UUID()], scope: "workspace", authorization: { auth }).isEmpty)
    }

    @Test func invalidNarrativeCannotReplaceAValidPageOrClearPendingWork() async throws {
        let f = try fixture()
        try await compile(f)
        let token = try await snapshot(f)
        let fact = try #require(token.wiki.facts.first)
        let good = KnowledgeWikiNarrative(entityID: fact.subjectID, paragraphs: [.init(text: "Reported dependency.", assertionIDs: [fact.id])])
        let valid = try await publish(f, snapshot: token, narratives: [good])
        let oldBytes = try projectionJob(ModelContext(f.container)).checkpointData
        let invalid = KnowledgeWikiNarrative(entityID: fact.subjectID, paragraphs: [.init(text: "Invented claim.", assertionIDs: [UUID()])])
        await #expect(throws: KnowledgeWikiProjectionError.invalidNarrative) { try await publish(f, snapshot: token, narratives: [invalid]) }
        #expect(try projectionJob(ModelContext(f.container)).checkpointData == oldBytes)
        #expect(try await read(f) == valid)
        try await compile(f, version: "synthetic-v2")
        await #expect(throws: KnowledgeWikiProjectionError.invalidNarrative) { try await publish(f, narratives: [invalid]) }
        #expect(try await f.store.pendingProjection()?.number == 2)
        #expect(try await read(f) == nil)
    }

    @Test func rollbackRetainsOutboxAndPreviousProjectionOnSaveFailure() async throws {
        let f = try fixture()
        try await compile(f)
        let token = try await snapshot(f)
        let auth = f.auth
        await #expect(throws: KnowledgeWikiStoreError.invalidCanonical) {
            try await f.store.publishWikiProjection(token, authorization: { auth }, beforeSave: { throw KnowledgeWikiStoreError.invalidCanonical })
        }
        #expect(try await read(f) == nil)
        #expect(try await f.store.pendingProjection()?.number == 1)
        #expect(try ModelContext(f.container).fetchCount(FetchDescriptor<KnowledgeJob>()) == 1)
        _ = try await publish(f)
        let previous = try projectionJob(ModelContext(f.container)).checkpointData
        try await compile(f, version: "synthetic-v2")
        let next = try await snapshot(f)
        await #expect(throws: KnowledgeWikiStoreError.invalidCanonical) {
            try await f.store.publishWikiProjection(next, authorization: { auth }, beforeSave: { throw KnowledgeWikiStoreError.invalidCanonical })
        }
        #expect(try projectionJob(ModelContext(f.container)).checkpointData == previous)
        #expect(try await f.store.pendingProjection()?.number == 2)
    }

    @Test func liveACLFlagOperationAndContextPolicyAreCheckedBeforeCacheReads() async throws {
        let f = try fixture()
        try await compile(f)
        _ = try await publish(f)
        for index in 0..<4 {
            var denied = f.auth
            if index == 0 { denied.meetingIDs = [] }
            if index == 1 { denied.featureEnabled = false }
            if index == 2 { denied.policies[0].allowedOperations.remove(.pageNarrative) }
            if index == 3 { denied.policies = [] }
            let auth = denied
            await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
                try await f.store.wikiProjection(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
            }
            await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
                try await f.store.wikiProjectionSnapshot(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
            }
        }
        let occasion = KnowledgeContext(kind: .internalMeeting, name: "Synthetic restricted context", classification: .restricted,
            policyID: UUID().uuidString)
        f.context.insert(occasion)
        f.context.insert(SourceContextLink(meetingID: f.meetings[0].id, contextID: occasion.id))
        try f.context.save()
        await #expect(throws: KnowledgeWikiStoreError.scopeDenied) { try await read(f) }
    }

    @Test func changedSourcePolicyOrCanonicalRevisionRejectsStalePublication() async throws {
        var f = try fixture()
        try await compile(f)
        let token = try await snapshot(f)
        _ = try await publish(f, snapshot: token)
        f.auth.policies[0].revision += 1
        await #expect(throws: KnowledgeWikiStoreError.staleSnapshot) { try await publish(f, snapshot: token) }
        #expect(try await read(f) == nil)
        #expect(try await snapshot(f).wiki.facts.isEmpty)
        f.auth.policies[0].revision -= 1
        let transcript = try #require(f.meetings[0].recordings.first?.transcript)
        var segments = transcript.segments
        segments[0].text += " Updated."
        transcript.segments = segments
        try f.context.save()
        await #expect(throws: KnowledgeWikiStoreError.staleSnapshot) { try await publish(f, snapshot: token) }
        #expect(try await read(f) == nil)
        #expect(try await snapshot(f).wiki.facts.isEmpty)
        try await compile(f, version: "synthetic-v2")
        await #expect(throws: KnowledgeWikiStoreError.staleSnapshot) { try await publish(f, snapshot: token) }
        #expect(try await snapshot(f).wiki.facts.count == 1)
    }

    @Test func partialScopeNeverAcknowledgesAnotherSourcesRevision() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id)
        let stale = try await snapshot(f)
        try await compile(f, meetingID: f.meetings[1].id)
        await #expect(throws: KnowledgeWikiStoreError.staleSnapshot) { try await publish(f, snapshot: stale) }
        let narrow = try await snapshot(f, ids: [f.meetings[0].id])
        let result = try await publish(f, snapshot: narrow)
        #expect(result.snapshot.facts.count == 1)
        #expect(try await f.store.pendingProjection()?.number == 2)
        let pending = try ModelContext(f.container).fetch(FetchDescriptor<KnowledgeRevision>()).filter(\.projectionPending)
        #expect(pending.map(\.number) == [2])
        let full = try await publish(f)
        #expect(full.snapshot.facts.count == 2)
        #expect(try await f.store.pendingProjection() == nil)
        try await compile(f, meetingID: f.meetings[0].id, scope: "other")
        #expect(try await snapshot(f).wiki.facts.count == 2)
        _ = try await publish(f)
        #expect(try await f.store.pendingProjection()?.number == 3)
    }

    @Test func mergeAndUndoRebuildViewsAndAcknowledgeTheirAuditedRevisions() async throws {
        let f = try fixture()
        try await compile(f)
        let initial = try await publish(f)
        let fact = try #require(initial.snapshot.facts.first)
        let auth = KnowledgeEntityResolutionAuthorization(extraction: f.auth.extraction, meetingIDs: f.ids)
        let token = try await f.store.entityMutationSnapshot(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
        let operation = UUID()
        _ = try await f.store.mergeEntities(.init(operationID: operation, sourceID: fact.subjectID,
            targetID: try #require(fact.objectID), snapshot: token), authorization: { auth })
        #expect(try await read(f) == nil)
        let merged = try await publish(f)
        #expect(merged.pages.count == 1)
        #expect(merged.pages[0].entity.aliases.contains("Example portal"))
        #expect(merged.snapshot.facts.first?.id == fact.id)
        #expect(try await f.store.pendingProjection() == nil)
        let undo = try await f.store.entityMutationSnapshot(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
        _ = try await f.store.undoEntityMerge(operationID: operation, snapshot: undo, authorization: { auth })
        #expect(try await publish(f).pages.count == 2)
        #expect(try await f.store.pendingProjection() == nil)
    }

    @Test func anEntityReadHoldsOnlyItsOwnClaimsAndFollowsMerges() async throws {
        let f = try fixture()
        try await compile(f, withAction: true, withBlock: true)
        let full = try await snapshot(f)
        let relation = try #require(full.wiki.facts.first { $0.objectID != nil })
        let action = try #require(full.wiki.facts.first { $0.objectID == nil })
        let auth = f.auth
        let read = { (id: UUID) in
            try await f.store.wikiEntitySnapshot(meetingIDs: f.ids, scope: "workspace", entityID: id, authorization: { auth })
        }
        // The action item's page: its own two claims, none of the relations between the two projects.
        let actionRead = try await read(action.subjectID)
        #expect(Set(actionRead.wiki.facts.map(\.subjectID)) == [action.subjectID])
        #expect(actionRead.wiki.facts.count == full.wiki.facts.filter { $0.subjectID == action.subjectID }.count)
        // A project's page: both relations (as subject), nothing about the action item.
        let projectRead = try await read(relation.subjectID)
        #expect(projectRead.wiki.facts.allSatisfy { $0.subjectID == relation.subjectID || $0.objectID == relation.subjectID })
        #expect(projectRead.wiki.facts.count == full.wiki.facts.filter { $0.subjectID == relation.subjectID || $0.objectID == relation.subjectID }.count)
        // The object's page shows the same relations in the other direction.
        let target = try #require(relation.objectID)
        #expect(try await read(target).wiki.facts.contains { $0.id == relation.id })
        // After a merge the target's read holds the merged identity's claims too, whichever id is asked for.
        let merge = KnowledgeEntityResolutionAuthorization(extraction: f.auth.extraction, meetingIDs: f.ids)
        let token = try await f.store.entityMutationSnapshot(meetingIDs: f.ids, scope: "workspace", authorization: { merge })
        _ = try await f.store.mergeEntities(.init(operationID: UUID(), sourceID: relation.subjectID, targetID: target, snapshot: token),
                                            authorization: { merge })
        let viaTarget = try await read(target)
        let viaSource = try await read(relation.subjectID)
        #expect(Set(viaTarget.wiki.facts.map(\.id)) == Set(viaSource.wiki.facts.map(\.id)))
        #expect(viaTarget.wiki.facts.contains { $0.id == relation.id })
    }

    @Test func anEntityReadIsRefusedForUnauthorizedSourcesAndUnknownEntities() async throws {
        let f = try fixture()
        try await compile(f)
        let denied = KnowledgeWikiAuthorization(featureEnabled: false, meetingIDs: f.ids, policies: [KnowledgeProcessingPolicy()],
                                                sourceClassifications: [.internal])
        let some = try #require(try await snapshot(f).wiki.facts.first)
        await #expect(throws: (any Error).self) {
            try await f.store.wikiEntitySnapshot(meetingIDs: f.ids, scope: "workspace", entityID: some.subjectID, authorization: { denied })
        }
        let auth = f.auth
        await #expect(throws: (any Error).self) {
            try await f.store.wikiEntitySnapshot(meetingIDs: f.ids, scope: "workspace", entityID: UUID(), authorization: { auth })
        }
    }

    @Test func restrictedRedirectTargetsDoNotLeakNamesIDsOrAliases() async throws {
        let f = try fixture(count: 2)
        // A second fact over the same entities in the selected meeting reuses the cached refusal.
        try await compile(f, meetingID: f.meetings[0].id, withBlock: true)
        try await compile(f, meetingID: f.meetings[1].id)
        let all = try await snapshot(f)
        let first = try #require(all.wiki.facts.first { $0.source.meetingID == f.meetings[0].id })
        let second = try #require(all.wiki.facts.first { $0.source.meetingID == f.meetings[1].id })
        let auth = KnowledgeEntityResolutionAuthorization(extraction: f.auth.extraction, meetingIDs: f.ids)
        let token = try await f.store.entityMutationSnapshot(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
        _ = try await f.store.mergeEntities(.init(operationID: UUID(), sourceID: first.subjectID, targetID: second.subjectID,
            snapshot: token), authorization: { auth })
        let selected = try await snapshot(f, ids: [f.meetings[0].id])
        #expect(selected.wiki.entities.isEmpty)
        #expect(selected.wiki.facts.isEmpty)
        let published = try await publish(f, snapshot: selected)
        #expect(published.pages.isEmpty)
        #expect(!String(decoding: try JSONEncoder().encode(published), as: UTF8.self).contains(second.subjectID.uuidString))
        #expect(try await f.store.pendingProjection()?.number == 3)
    }

    @Test func publishedProjectionCarriesTheDatedChangesOfItsClaimsAndReadsThemBack() async throws {
        let f = try fixture()
        try await compile(f, withAction: true)
        let projection = try await publish(f)
        #expect(projection.pages.count == 3)
        let events = try #require(projection.events)
        #expect(events == KnowledgeEventDerivation.events(from: projection.pages))
        // Stated order: the due date (stated for November 1) before the completion (November 5).
        #expect(events.map(\.kind) == [.dueDateChanged, .statusChanged])
        #expect(events.map(\.detail) == ["2026-11-10", "completed"])
        #expect(Set(events.map(\.entityID)).count == 1)
        #expect(try await read(f) == projection)
        #expect(try await publish(f) == projection)
    }

    @Test func storedEventsAreOnlyACacheThatEveryReadRefreshes() async throws {
        let f = try fixture()
        try await compile(f, withAction: true)
        let projection = try await publish(f)
        // A payload whose events no longer match the derivation (an older algorithm) stays readable and republishable.
        var stale = projection
        stale.events = []
        let context = ModelContext(f.container)
        let job = try projectionJob(context)
        job.checkpointData = try KnowledgeStoreRows.authoritativeData(stale)
        try context.save()
        let reread = try await read(f)
        #expect(reread?.events == projection.events)
        #expect(try await publish(f) == projection)
    }

    @Test func eventsInAnIncompatibleShapeAreDroppedWithoutLosingThePayload() async throws {
        let f = try fixture()
        try await compile(f, withAction: true)
        let projection = try await publish(f)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(projection)) as? [String: Any])
        object["events"] = [["kind": 42]]
        let decoded = try JSONDecoder().decode(KnowledgeWikiProjection.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.events == nil)
        #expect(decoded.pages == projection.pages && decoded.snapshot == projection.snapshot)
        // Anything but the events stays strict.
        object["pages"] = "not pages"
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(KnowledgeWikiProjection.self, from: JSONSerialization.data(withJSONObject: object))
        }
    }

    @Test func aProjectionWithNoDatedClaimsCarriesAnEmptyEventList() async throws {
        let f = try fixture()
        try await compile(f)
        let projection = try await publish(f)
        #expect(projection.events == [])
        #expect(try await read(f)?.events == [])
    }

    @Test func corruptedEvidenceOrFutureProjectionCannotOverwriteValidBytes() async throws {
        for future in [false, true] {
            let f = try fixture()
            try await compile(f)
            let token = try await snapshot(f)
            _ = try await publish(f, snapshot: token)
            let context = ModelContext(f.container)
            let job = try projectionJob(context)
            let original = try #require(job.checkpointData)
            if future {
                var envelope = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
                envelope["version"] = 999
                job.checkpointData = try JSONSerialization.data(withJSONObject: envelope)
                try context.save()
                await #expect(throws: KnowledgeWikiStoreError.unsupportedProjection) { try await read(f) }
                await #expect(throws: KnowledgeWikiStoreError.unsupportedProjection) { try await publish(f, snapshot: token) }
                #expect(try projectionJob(ModelContext(f.container)).checkpointData == job.checkpointData)
            } else {
                let evidence = try #require(context.fetch(FetchDescriptor<KnowledgeEvidence>()).first)
                evidence.quote = "Invented quote."
                try context.save()
                await #expect(throws: KnowledgeWikiStoreError.invalidCanonical) { try await read(f) }
                await #expect(throws: KnowledgeWikiStoreError.invalidCanonical) { try await publish(f, snapshot: token) }
                #expect(try projectionJob(ModelContext(f.container)).checkpointData == original)
            }
        }
    }

    @Test func unavailableOrRejectedClaimsDoNotBecomePagesAndEmptyProjectionIsValid() async throws {
        let f = try fixture()
        #expect(try await read(f) == nil)
        #expect(try await publish(f).pages.isEmpty)
        try await compile(f)
        let context = ModelContext(f.container)
        let assertion = try #require(context.fetch(FetchDescriptor<KnowledgeAssertion>()).first)
        assertion.authorityStatusRaw = KnowledgeAuthorityStatus.rejected.rawValue
        try context.save()
        #expect(try await snapshot(f).wiki.facts.isEmpty)
        assertion.authorityStatusRaw = KnowledgeAuthorityStatus.attributed.rawValue
        let evidence = try #require(context.fetch(FetchDescriptor<KnowledgeEvidence>()).first)
        evidence.isAvailable = false
        try context.save()
        #expect(try await publish(f).pages.isEmpty)
    }

    @Test func attributionMayBelongToOneOfSeveralIndependentCitations() async throws {
        let f = try fixture()
        let transcript = try #require(f.meetings[0].recordings.first?.transcript)
        transcript.segments += [TranscriptSegment(speakerLabel: "Speaker 2", startTime: 2, endTime: 4,
            text: "The dependency remains uncertain.")]
        try f.context.save()
        try await compile(f)
        let projected = try await publish(f)
        let evidence = try #require(projected.snapshot.facts.first?.source.evidence)
        #expect(evidence.count == 2)
        #expect(evidence.allSatisfy { $0.attributedSpeaker == "Speaker 1" })
        #expect(projected.pages[0].markdown.contains("Claim attributed to Speaker 1"))
        #expect(projected.pages[0].markdown.contains("The dependency remains uncertain"))
        #expect(try await read(f) == projected)
    }

    @Test func oldPolicyOutboxWaitsForNewerCompilationsOfEveryCoveredSource() async throws {
        var f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id)
        try await compile(f, meetingID: f.meetings[1].id)
        let old = try await snapshot(f)
        let first = try #require(old.wiki.facts.first)
        let auth = KnowledgeEntityResolutionAuthorization(extraction: f.auth.extraction, meetingIDs: f.ids)
        let token = try await f.store.entityMutationSnapshot(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
        _ = try await f.store.mergeEntities(.init(operationID: UUID(), sourceID: first.subjectID,
            targetID: try #require(first.objectID), snapshot: token), authorization: { auth })
        f.auth.policies[0].revision += 1
        _ = try await publish(f)
        #expect(try ModelContext(f.container).fetch(FetchDescriptor<KnowledgeRevision>()).filter(\.projectionPending).count == 3)
        try await compile(f, meetingID: f.meetings[0].id, scope: "other", version: "new-policy")
        _ = try await publish(f)
        #expect(try ModelContext(f.container).fetch(FetchDescriptor<KnowledgeRevision>()).filter(\.projectionPending).count == 4)
        try await compile(f, meetingID: f.meetings[0].id, version: "new-policy")
        _ = try await publish(f)
        let pending = try ModelContext(f.container).fetch(FetchDescriptor<KnowledgeRevision>()).filter(\.projectionPending)
        #expect(pending.count == 3) // Source two, the merge, and the other scope.
        try await compile(f, meetingID: f.meetings[1].id, version: "new-policy")
        _ = try await publish(f)
        let remaining = try ModelContext(f.container).fetch(FetchDescriptor<KnowledgeRevision>()).filter(\.projectionPending)
        #expect(remaining.map(\.number) == [4]) // Unselected scope remains pending.
        #expect(try ModelContext(f.container).fetchCount(FetchDescriptor<KnowledgeRevision>()) == 6)
    }
}
}
