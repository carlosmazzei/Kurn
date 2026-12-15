import Foundation
import KurnCore
import KurnKnowledge

extension KnowledgeCompilationCoordinator {
    /// G2: the entities other allowed meetings already compiled that this recording mentions, read under the same
    /// host authorization as the extraction (so a cloud provider only with its automatic grant) and each source
    /// meeting's own context policy. Best effort: a failed read offers nothing and the extraction runs as before.
    func knownEntities(for source: KnowledgeStoreSnapshot.RecordingSource, snapshot: KnowledgeStoreSnapshot,
                       store: KnowledgeStore, handle: KnowledgeJobHandle) async -> KnowledgeKnownEntityRead {
        let controls = settings.knowledgeControls
        let provider = handle.work.provider, model = handle.work.model
        let limit = provider.kind == .appleOnDevice ? KnowledgeKnownEntities.maximumOnDeviceEntities : KnowledgeKnownEntities.maximumEntities
        do {
            let read = try await store.knownEntities(for: snapshot.meetingID, scope: snapshot.scope, provider: provider,
                texts: source.segments.map(\.text), limit: limit, allows: { controls?.allows($0) == true },
                authorization: { [weak self] in await self?.knownAuthorization(provider: provider, model: model) ?? .denied })
            AppLog.knowledge.atInfo.info("knowledge extraction known entities offered=\(read.entities.count, privacy: .public) meetings=\(read.meetingIDs.count, privacy: .public)")
            return read
        } catch {
            AppLog.knowledge.atNotice.notice("knowledge extraction known entities unavailable code=\(error.publicLogCode, privacy: .public) next=extracting_without_them")
            return .empty
        }
    }

    private func knownAuthorization(provider: AIProvider, model: String) -> KnowledgeExtractionAuthorization {
        (try? hostAuthorization(provider: provider, model: model)) ?? .denied
    }
}
