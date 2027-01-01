import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

/// What the meetings list shows before a search, what it calls that place, and the titles over its days.
@MainActor
struct MeetingsListScopeTests {
    private let container = TestModelContainer.make()
    private var context: ModelContext { container.mainContext }

    private func meeting(_ title: String, favorite: Bool = false, archived: Bool = false, folder: Folder? = nil) -> Meeting {
        let meeting = Meeting(title: title, isFavorite: favorite, archivedAt: archived ? Date() : nil, folder: folder)
        context.insert(meeting)
        return meeting
    }

    private func scope(
        _ selection: LibrarySelection, quickFilter: MeetingQuickFilter = .all, filter: MeetingFilter = MeetingFilter(),
        folders: [Folder] = [], smartFolders: [SmartFolder] = []
    ) -> MeetingsListScope {
        MeetingsListScope(
            selection: selection, quickFilter: quickFilter, filter: filter, folders: folders, smartFolders: smartFolders
        )
    }

    @Test func aBucketKeepsItsMeetingsAndItsName() {
        let library = [meeting("Kept"), meeting("Old", archived: true)]
        let all = scope(.allMeetings)
        #expect(all.meetings(in: library).map(\.title) == ["Kept"])
        #expect(all.title == MeetingsLibraryBucket.all.displayName)
        #expect(all.systemImage == MeetingsLibraryBucket.all.systemImage)
        #expect(scope(.bucket(.archive)).meetings(in: library).map(\.title) == ["Old"])
    }

    @Test func aFolderShowsItsOwnNameUntilItIsDeleted() throws {
        let work = Folder(name: "Work", iconName: "briefcase")
        context.insert(work)
        let library = [meeting("Inside", folder: work), meeting("Outside")]
        try context.save()

        let open = scope(.folder(work.persistentModelID), folders: [work])
        #expect(open.meetings(in: library).map(\.title) == ["Inside"])
        #expect(open.title == "Work")
        #expect(open.systemImage == "briefcase")

        let deleted = scope(.folder(work.persistentModelID))
        #expect(deleted.title == NSLocalizedString("folder.deleted", comment: ""))
        #expect(deleted.systemImage == "folder")
    }

    @Test func aSmartFolderAppliesItsRulesAndADeletedOneShowsNothing() {
        let unsummarized = SmartFolder(name: "To do", iconName: "star", filter: MeetingFilter(hasSummary: false))
        let summarized = SmartFolder(name: "Done", filter: MeetingFilter(hasSummary: true))
        context.insert(unsummarized)
        context.insert(summarized)
        let library = [meeting("Plain")]
        let folders = [unsummarized, summarized]

        let todo = scope(.smartFolder(unsummarized.id), smartFolders: folders)
        #expect(todo.meetings(in: library).count == 1)
        #expect(todo.title == "To do")
        #expect(todo.systemImage == "star")
        #expect(scope(.smartFolder(summarized.id), smartFolders: folders).meetings(in: library).isEmpty)

        let deleted = scope(.smartFolder(UUID()), smartFolders: folders)
        #expect(deleted.meetings(in: library).isEmpty)
        #expect(deleted.title == NSLocalizedString("folder.deleted", comment: ""))
        #expect(deleted.systemImage == "sparkles.square.fill.on.square")
    }

    @Test func theChipAndTheFiltersNarrowTheList() {
        let library = [meeting("Starred", favorite: true), meeting("Plain")]
        let summarized = MeetingFilter(hasSummary: true)
        #expect(scope(.allMeetings).isNarrowed == false)

        let favorites = scope(.allMeetings, quickFilter: .favorites)
        #expect(favorites.isNarrowed)
        #expect(favorites.meetings(in: library).map(\.title) == ["Starred"])

        let filtered = scope(.allMeetings, filter: summarized)
        #expect(filtered.isNarrowed)
        #expect(filtered.meetings(in: library).isEmpty)
    }

    /// The Filters sheet counts what its draft would show, not what the list shows now.
    @Test func aCandidateFilterIsCountedInPlaceOfTheActiveOne() {
        let library = [meeting("Starred", favorite: true), meeting("Plain")]
        let current = scope(.allMeetings, quickFilter: .favorites, filter: MeetingFilter(hasSummary: true))
        #expect(current.count(in: library, with: MeetingFilter()) == 1)
        #expect(current.count(in: library, with: MeetingFilter(hasSummary: true)) == 0)
    }

    @Test func recentDaysAreNamedAndOlderOnesAreDated() throws {
        let calendar = Calendar.current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12)))
        func day(_ offset: Int) throws -> MeetingDayTitle {
            MeetingDayTitle(day: try #require(calendar.date(byAdding: .day, value: offset, to: now)), now: now, calendar: calendar)
        }
        let today = try day(0)
        #expect(today.title == NSLocalizedString("meetings.day.today", comment: ""))
        #expect(today.subtitle == now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        let yesterday = try day(-1)
        #expect(yesterday.title == NSLocalizedString("meetings.day.yesterday", comment: ""))
        #expect(yesterday.subtitle != nil)
        let earlier = try day(-2)
        #expect(earlier.subtitle == nil)
        #expect(!earlier.title.contains("2026"))
        #expect(try day(-400).title.contains("2025"))
    }
}
