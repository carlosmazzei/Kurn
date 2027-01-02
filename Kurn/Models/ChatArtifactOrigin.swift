import Foundation
import KurnCore
import SwiftData

struct ChatArtifactOrigin: Codable, Sendable, Equatable {
    var question: String
    var modelIdentifier: String
    var sources: ChatArtifactSources? = nil

    static func recorded(artifactID: UUID, in turns: [PersistedChatTurn]) -> Self {
        var question = ""
        var result = ChatArtifactOrigin(question: "", modelIdentifier: "")
        for turn in turns {
            if turn.role == .user { question = turn.text }
            if let origin = turn.artifactOrigins?[artifactID] { result = origin }
            else if turn.artifacts?.contains(where: { $0.id == artifactID }) == true {
                result = ChatArtifactOrigin(question: question, modelIdentifier: "")
            }
        }
        return result
    }

}

struct ChatArtifactSources: Codable, Sendable, Equatable {
    var kind: DocumentSourceKind
    var meetingIDs: [UUID]
    var names: [String]
    var meetingNames: [UUID: String]? = nil

    @MainActor
    static func capture(scope: ChatSourceScope, context: ModelContext) throws -> Self {
        Self(scope: scope, resolved: try SourceScopeResolver.resolve(scope, context: context))
    }

    func retaining(_ previous: Self?) -> Self {
        guard let previous else { return self }
        let ids = previous.meetingIDs + meetingIDs.filter { !previous.meetingIDs.contains($0) }
        var titles = previous.meetingNames ?? previous.transcriptNames
        titles.merge(meetingNames ?? transcriptNames) { _, latest in latest }
        if kind != previous.kind || kind == .transcripts {
            return Self(kind: .transcripts, meetingIDs: ids, names: ids.map { titles[$0] ?? $0.uuidString }, meetingNames: titles)
        }
        return Self(kind: kind, meetingIDs: ids, names: previous.names + names.filter { !previous.names.contains($0) }, meetingNames: titles)
    }

    private var transcriptNames: [UUID: String] {
        guard kind == .transcripts else { return [:] }
        return Dictionary(zip(meetingIDs, names), uniquingKeysWith: { _, last in last })
    }
}

extension ChatArtifactSources {
    init(scope: ChatSourceScope, resolved: ResolvedDocumentSources) {
        self.init(kind: scope.kind == .tags ? .tags : scope.kind == .folders ? .folders : .transcripts,
                  meetingIDs: resolved.meetings.map(\.id), names: resolved.sourceNames,
                  meetingNames: Dictionary(uniqueKeysWithValues: resolved.meetings.map { ($0.id, $0.title) }))
    }
}
