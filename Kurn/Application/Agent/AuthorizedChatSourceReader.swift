import AgentHarness
import CryptoKit
import Foundation
import KurnCore
import SwiftData

/// A task sees the selected IDs, parts and exact source revision captured at acceptance.
/// Later edits cannot expand or change that context. Deleted sources fail explicitly.
@MainActor
final class AuthorizedChatSourceReader: ChatSourceReader {
    private typealias Source = ChatSourceSnapshot.Source
    private let context: ModelContext
    private let sources: [UUID: Source]
    private let retrieve: LibraryChatSourceReader.Search
    /// Hashed on first use: encoding every transcript, attachment and vector
    /// on the main actor before each question is work no run reads.
    private(set) lazy var revisions: [UUID: String] = {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return sources.compactMapValues { source in
            (try? encoder.encode(source)).map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        }
    }()
    let workload: AgentWorkload
    let artifactSources: ChatArtifactSources

    init(context: ModelContext, snapshot: ChatSourceSnapshot, search: @escaping LibraryChatSourceReader.Search) {
        self.context = context
        retrieve = search
        sources = snapshot.sources
        workload = snapshot.workload
        artifactSources = snapshot.artifactSources
    }

    /// Copies what `scope` allows without holding the main actor. Edits not saved yet are saved first, so the run
    /// reads what the person sees; what changes after that is not in the snapshot.
    static func load(context: ModelContext, scope: ChatSourceScope,
                     search: @escaping LibraryChatSourceReader.Search) async throws -> AuthorizedChatSourceReader {
        if context.hasChanges, let error = context.saveOrError() { throw error }
        let snapshot = try await ChatSourceSnapshotLoader(container: context.container).load(scope: scope)
        return AuthorizedChatSourceReader(context: context, snapshot: snapshot, search: search)
    }

    private func require(_ id: UUID) throws -> Source {
        guard let source = sources[id] else { throw ChatDocumentError("Source outside the authorization snapshot.") }
        let descriptor = FetchDescriptor<Meeting>(predicate: #Predicate { $0.id == id })
        guard try context.fetch(descriptor).first != nil else { throw ChatDocumentError("Authorized source was deleted.") }
        return source
    }

    func listSources() async throws -> [ChatSource] {
        try sources.keys.sorted { $0.uuidString < $1.uuidString }.map { try require($0).metadata }
    }

    func search(query: String, meetingIDs: Set<UUID>, limit: Int) async throws -> [ChatSourcePassage] {
        let selected = try meetingIDs.map { try require($0) }.filter { $0.parts.contains(.transcript) }
        let hits = try await retrieve(query, selected.flatMap(\.candidates), min(max(limit, 1), 100))
        // Search may suspend; deletion while ranking cannot return stale authorized content.
        for id in meetingIDs { _ = try require(id) }
        return hits.filter { meetingIDs.contains($0.meetingID) }.map {
            ChatSourcePassage(meetingID: $0.meetingID, timestamp: $0.start, speaker: $0.speakerLabel, text: $0.text)
                .attributingTurns(from: sources[$0.meetingID]?.passages ?? [])
        }
    }

    func readTranscript(meetingID: UUID, offset: Int, limit: Int) async throws -> ChatTranscriptPage {
        let source = try require(meetingID)
        let passages = source.parts.contains(.transcript) ? source.passages : []
        return ChatTranscriptPage(passages: Array(passages.dropFirst(max(0, offset)).prefix(min(max(limit, 0), 50))), total: passages.count)
    }
    func readSummary(meetingID: UUID) async throws -> String? { try require(meetingID).summary }
    func listAttachments(meetingID: UUID) async throws -> [ChatSourceAttachment] { try require(meetingID).attachments }
    func readAttachment(meetingID: UUID, attachmentID: UUID) async throws -> String? {
        let source = try require(meetingID)
        let descriptor = FetchDescriptor<Meeting>(predicate: #Predicate { $0.id == meetingID })
        guard try context.fetch(descriptor).first?.attachments.contains(where: { $0.id == attachmentID }) == true else {
            throw ChatDocumentError("Authorized attachment was deleted.")
        }
        return source.attachmentText[attachmentID.uuidString]
    }
}
