import Foundation
import KurnCore
import SwiftData

@MainActor
enum SourceScopeResolver {
    /// Fetches only what the scope kind reads: a meeting selection never
    /// loads the rest of the library, and tags/folders load only for their kind.
    static func resolve(_ scope: ChatSourceScope, context: ModelContext) throws -> ResolvedDocumentSources {
        let selected = Array(scope.selectedIDs)
        let descriptor = scope.kind == .meetings
            ? FetchDescriptor<Meeting>(predicate: #Predicate { selected.contains($0.id) })
            : FetchDescriptor<Meeting>()
        return resolve(
            scope, meetings: try context.fetch(descriptor),
            tags: scope.kind == .tags ? try context.fetch(FetchDescriptor<Tag>()) : [],
            folders: scope.kind == .folders ? try context.fetch(FetchDescriptor<Folder>()) : []
        )
    }

    static func resolve(_ scope: ChatSourceScope, meetings: [Meeting], tags: [Tag],
                        folders: [Folder]) -> ResolvedDocumentSources {
        let transcribed = meetings.filter(\.hasAnyTranscript)
        switch scope.kind {
        case .library:
            return ResolvedDocumentSources(meetings: transcribed, sourceNames: transcribed.map(\.title))
        case .meetings:
            let selected = transcribed.filter { scope.selectedIDs.contains($0.id) }
            return ResolvedDocumentSources(meetings: selected, sourceNames: selected.map(\.title))
        case .tags:
            return ResolvedDocumentSources(meetings: transcribed.filter { meeting in
                meeting.tags.contains { scope.selectedIDs.contains($0.id) }
            }, sourceNames: tags.filter { scope.selectedIDs.contains($0.id) }.map(\.name))
        case .folders:
            let included = DocumentSourceResolver.descendantIDs(startingWith: scope.selectedIDs, in: folders)
            return ResolvedDocumentSources(meetings: transcribed.filter { meeting in
                meeting.folder.map { included.contains($0.id) } ?? false
            }, sourceNames: folders.filter { scope.selectedIDs.contains($0.id) }.map(\.name))
        }
    }
}
