import KurnCore
import SwiftUI

/// The sheets a person opens from the meetings list: one at a time, so one value instead of a flag each.
enum MeetingsListSheet: Identifiable {
    case settings
    case knowledge
    case ask
    case documents
    /// The folders and smart folders, where there is no sidebar column.
    case library
    case filters
    case rename(Meeting)
    case move(Meeting)
    case tag(Meeting)
    case exportSelection
    case moveSelection
    case tagSelection

    var id: String {
        switch self {
        case .settings: "settings"
        case .knowledge: "knowledge"
        case .ask: "ask"
        case .documents: "documents"
        case .library: "library"
        case .filters: "filters"
        case .rename(let meeting): "rename.\(meeting.id)"
        case .move(let meeting): "move.\(meeting.id)"
        case .tag(let meeting): "tag.\(meeting.id)"
        case .exportSelection: "exportSelection"
        case .moveSelection: "moveSelection"
        case .tagSelection: "tagSelection"
        }
    }
}

extension MeetingsListView {
    @ViewBuilder
    func sheetContent(_ sheet: MeetingsListSheet) -> some View {
        switch sheet {
        case .settings:
            NavigationStack { SettingsView() }
        case .knowledge:
            KnowledgeLibraryDestination(meetingIDs: $knowledgeSourceIDs)
                .hostsRecordingMiniBarInSheet()
        case .ask:
            MeetingAskSheet(meeting: nil)
        case .documents:
            NavigationStack { DocumentsListView() }
                .hostsRecordingMiniBarInSheet()
        case .library:
            FolderSidebarView(selection: $selection, filter: $filter)
                .kurnHalfSheet()
        case .filters:
            FilterBarView(filter: $filter, matchCount: { scope.count(in: meetings, with: $0) }, onSmartFolderSaved: { name in
                savedSmartFolderName = name
                AccessibilityNotification.Announcement(smartFolderSavedText(name)).post()
            })
        case .rename(let meeting):
            NavigationStack { MeetingFormView(meeting: meeting) }
        case .move(let meeting):
            FolderPickerView(meeting: meeting)
        case .tag(let meeting):
            TagPickerView(meeting: meeting)
        case .exportSelection:
            MeetingBulkExportView(meetings: selectedMeetings)
        case .moveSelection:
            FolderPickerView(meetings: selectedMeetings) { listSelection.end() }
        case .tagSelection:
            TagPickerView(meetings: selectedMeetings) { listSelection.end() }
        }
    }
}
