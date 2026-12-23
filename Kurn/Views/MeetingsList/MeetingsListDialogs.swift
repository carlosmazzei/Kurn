//
//  MeetingsListDialogs.swift
//  Kurn
//
//  The meetings list's delete-meeting `kurnDialog`, parameterized like
//  `recordingDeleteDialog` — `body`'s modifier chain is long enough that
//  the inline dialog block tips the type-checker over CI's slower compiler.
//  Split into its own file for the same reason `MeetingsListToolbar.swift`
//  exists (SwiftLint's file-length limit).
//

import KurnCore
import SwiftData
import SwiftUI

extension MeetingsListView {
    func focusAfterDeleting(_ ids: Set<UUID>) -> DeleteFocus {
        let orderedIDs = filtered.map(\.id)
        let start = orderedIDs.firstIndex(where: ids.contains) ?? orderedIDs.startIndex
        let next = orderedIDs[start...].first { !ids.contains($0) }
            ?? orderedIDs[..<start].last
        return next.map(DeleteFocus.meeting) ?? .listActions
    }

    func deleteMeeting(_ meeting: Meeting) {
        let id = meeting.id
        let nextFocus = focusAfterDeleting([id])
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).deleteMeeting(meeting)
            deleteFocus = nextFocus
        } catch {
            deleteFocus = .meeting(id)
            saveError = error
        }
    }
}

extension View {
    func meetingDeleteDialog(
        pending: Binding<Meeting?>,
        onConfirm: @escaping (Meeting) -> Void,
        onCancel: @escaping (Meeting) -> Void
    ) -> some View {
        kurnDialog(
            isPresented: Binding(
                get: { pending.wrappedValue != nil },
                set: { if !$0 { pending.wrappedValue = nil } }
            ),
            iconSystemName: "trash.fill",
            iconTint: Theme.destructive,
            title: String(
                format: NSLocalizedString("meetings.delete.confirm_titled", comment: "Delete confirmation"),
                pending.wrappedValue?.title ?? ""
            ),
            message: NSLocalizedString("meetings.delete.message", comment: "What a meeting delete erases"),
            primaryTitle: NSLocalizedString("meetings.delete", comment: "Delete meeting"),
            primaryRole: .destructive,
            primaryAction: {
                guard let meeting = pending.wrappedValue else { return }
                onConfirm(meeting)
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel"),
            secondaryAction: {
                if let meeting = pending.wrappedValue { onCancel(meeting) }
            }
        )
    }
}
