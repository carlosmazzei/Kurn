import Foundation
import KurnCore
import SwiftData

enum SourceScopeResolver {
    /// Fetches only what the scope kind reads: a meeting selection never
    /// loads the rest of the library, and tags/folders load only for their kind.
    static func resolve(_ scope: ChatSourceScope, context: ModelContext,
                        isTranscribed: (Meeting) -> Bool = { $0.hasAnyTranscript }) throws -> ResolvedDocumentSources {
        let selected = Array(scope.selectedIDs)
        let descriptor = scope.kind == .meetings
            ? FetchDescriptor<Meeting>(predicate: #Predicate { selected.contains($0.id) })
            : FetchDescriptor<Meeting>()
        return resolve(
            scope, meetings: try context.fetch(descriptor),
            tags: scope.kind == .tags ? try context.fetch(FetchDescriptor<Tag>()) : [],
            folders: scope.kind == .folders ? try context.fetch(FetchDescriptor<Folder>()) : [],
            isTranscribed: isTranscribed
        )
    }

    /// `isTranscribed` decodes a transcript, so it is asked last, only about meetings the scope selects.
    static func resolve(_ scope: ChatSourceScope, meetings: [Meeting], tags: [Tag], folders: [Folder],
                        isTranscribed: (Meeting) -> Bool = { $0.hasAnyTranscript }) -> ResolvedDocumentSources {
        switch scope.kind {
        case .library:
            let transcribed = meetings.filter(isTranscribed)
            return ResolvedDocumentSources(meetings: transcribed, sourceNames: transcribed.map(\.title))
        case .meetings:
            let selected = meetings.filter { scope.selectedIDs.contains($0.id) && isTranscribed($0) }
            return ResolvedDocumentSources(meetings: selected, sourceNames: selected.map(\.title))
        case .tags:
            return ResolvedDocumentSources(meetings: meetings.filter { meeting in
                meeting.tags.contains { scope.selectedIDs.contains($0.id) } && isTranscribed(meeting)
            }, sourceNames: tags.filter { scope.selectedIDs.contains($0.id) }.map(\.name))
        case .folders:
            let included = DocumentSourceResolver.descendantIDs(startingWith: scope.selectedIDs, in: folders)
            return ResolvedDocumentSources(meetings: meetings.filter { meeting in
                (meeting.folder.map { included.contains($0.id) } ?? false) && isTranscribed(meeting)
            }, sourceNames: folders.filter { scope.selectedIDs.contains($0.id) }.map(\.name))
        }
    }
}
