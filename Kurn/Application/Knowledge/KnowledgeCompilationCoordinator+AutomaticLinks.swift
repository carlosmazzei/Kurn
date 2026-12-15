import Foundation
import KurnCore
import KurnKnowledge

extension KnowledgeCompilationCoordinator {
    /// K7.6: after M's commit, link the entities it introduced to exactly-one
    /// same-named existing entity — only while the person turned the setting
    /// on (default off, held for the identity holdout gate). People are never
    /// linked. Runs on the same authorized scope and snapshot machinery the
    /// review inbox uses; each link is its own audited, undoable operation.
    /// Best effort: a failed link logs and skips; it never fails the compile.
    func applyAutomaticExactLinks(meetingID: UUID, scope: String) async {
        guard settings.knowledgeAutomaticExactLinks, settings.knowledgeEnabled else { return }
        let store = await jobQueue.writer()
        let controls = settings.knowledgeControls
        let read: KnowledgeAutomaticLinkRead
        do {
            guard let result = try await store.automaticLinkingRead(meetingID: meetingID, scope: scope,
                allows: { id in controls?.allows(id) == true },
                authorization: { [weak self] ids in await self?.linkingAuthorization(meetingIDs: ids) ?? .denied }) else { return }
            read = result
        } catch {
            AppLog.knowledge.atNotice.notice("knowledge automatic links unreadable meeting=\(meetingID, privacy: .private) code=\(error.publicLogCode, privacy: .public)")
            return
        }
        guard !read.links.isEmpty else { return }
        var applied = 0
        for link in read.links {
            do {
                try Task.checkCancellation()
                // Each merge bumps the canonical revision, so every link is
                // applied against a freshly read mutation snapshot.
                let snapshot = try await store.entityMutationSnapshot(meetingIDs: read.meetingIDs, scope: scope,
                    authorization: { [weak self] in await self?.linkingAuthorization(meetingIDs: read.meetingIDs) ?? .denied })
                _ = try await store.mergeEntities(
                    KnowledgeEntityMergeRequest(operationID: UUID(), sourceID: link.sourceID, targetID: link.targetID,
                                                snapshot: snapshot, origin: link.rule.origin),
                    authorization: { [weak self] in await self?.linkingAuthorization(meetingIDs: read.meetingIDs) ?? .denied })
                applied += 1
            } catch is CancellationError {
                return
            } catch {
                // Expected staleness/scope refusals and merge diagnostics are
                // already reliability events; the skip is deliberate.
                AppLog.knowledge.atNotice.notice("knowledge automatic link skipped meeting=\(meetingID, privacy: .private) code=\(error.publicLogCode, privacy: .public)")
            }
        }
        if applied > 0 {
            AppLog.knowledge.atInfo.info("knowledge automatic links applied meeting=\(meetingID, privacy: .private) count=\(applied, privacy: .public)")
        }
    }

    /// The same authorization the review merge applies: the browser read's
    /// source authorization narrowed to the controls-allowed meetings.
    private func linkingAuthorization(meetingIDs: Set<UUID>) -> KnowledgeEntityResolutionAuthorization {
        let source = browserReadAuthorization(meetingIDs: meetingIDs)
        return KnowledgeEntityResolutionAuthorization(extraction: source.extraction, meetingIDs: source.meetingIDs)
    }
}

extension KnowledgeAutomaticLinking.Rule {
    /// The audit origin recording which rule proposed the link.
    var origin: KnowledgeEntityMergeOrigin {
        switch self {
        case .exactName: return .automaticExactName
        case .exactAlias: return .automaticExactAlias
        }
    }
}

extension KnowledgeEntityResolutionAuthorization {
    static let denied = KnowledgeEntityResolutionAuthorization(
        extraction: KnowledgeExtractionAuthorization(featureEnabled: false, policies: [], sourceClassifications: []),
        meetingIDs: [])
}
