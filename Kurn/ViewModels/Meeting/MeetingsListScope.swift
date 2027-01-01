import Foundation
import KurnCore
import SwiftData

/// Which meetings the list shows before any text search, and how that place is named: the library selection, the quick
/// chip and the Filters sheet together.
struct MeetingsListScope {
    let selection: LibrarySelection
    let quickFilter: MeetingQuickFilter
    let filter: MeetingFilter
    private let folder: Folder?
    private let smartFolder: SmartFolder?
    /// Read once, since a smart folder decodes its rules each time they are asked for.
    private let smartFolderFilter: MeetingFilter?

    /// Looks the selection up in the folders queried now, so a rename or a deletion shows at once.
    init(
        selection: LibrarySelection, quickFilter: MeetingQuickFilter, filter: MeetingFilter,
        folders: [Folder], smartFolders: [SmartFolder]
    ) {
        self.selection = selection
        self.quickFilter = quickFilter
        self.filter = filter
        if case .folder(let id) = selection {
            folder = folders.first { $0.persistentModelID == id }
        } else {
            folder = nil
        }
        if case .smartFolder(let id) = selection {
            smartFolder = smartFolders.first { $0.id == id }
        } else {
            smartFolder = nil
        }
        smartFolderFilter = smartFolder?.filter
    }

    var title: String {
        switch selection {
        case .bucket(let bucket): bucket.displayName
        case .folder: folder?.name ?? NSLocalizedString("folder.deleted", comment: "Deleted folder fallback")
        case .smartFolder: smartFolder?.name ?? NSLocalizedString("folder.deleted", comment: "Deleted smart folder fallback")
        }
    }

    var systemImage: String {
        switch selection {
        case .bucket(let bucket): bucket.systemImage
        case .folder: folder?.iconName ?? "folder"
        case .smartFolder: smartFolder?.iconName ?? "sparkles.square.fill.on.square"
        }
    }

    /// Whether a chip or a filter narrows the list, so an empty one can say why.
    var isNarrowed: Bool { filter.isActive || quickFilter != .all }

    func meetings(in library: [Meeting]) -> [Meeting] {
        library.filter { contains($0, filter: filter) }
    }

    /// What the Filters sheet's "Show N" would show with `candidate`. The search text plays no part: the sheet does not
    /// edit it.
    func count(in library: [Meeting], with candidate: MeetingFilter) -> Int {
        library.count { contains($0, filter: candidate) }
    }

    private func contains(_ meeting: Meeting, filter: MeetingFilter) -> Bool {
        selection.contains(meeting, smartFolderFilter: smartFolderFilter)
            && quickFilter.contains(meeting)
            && filter.matches(meeting)
    }
}
