//
//  MeetingAskSheet.swift
//  Kurn
//
//  The floating "Ask" bar shown on every meeting detail tab and the sheet it
//  opens: `MeetingChatView` in a navigation stack, shared by the per-meeting
//  scope (`meeting` non-nil) and the library-wide Ask (`meeting` nil) so both
//  read identically.
//

import SwiftData
import SwiftUI

/// Floating Ask action shared by meeting detail and Knowledge pages.
struct AskBar: View {
    var prompt = NSLocalizedString("detail.ask.placeholder", comment: "Ask about this meeting")
    var accessibilityID = "detail.ask"
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
                Text(dynamicTypeSize.isAccessibilitySize ? NSLocalizedString("chat.ask.title", comment: "Ask") : prompt)
                    .font(Theme.body)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up")
                    // static-policy:allow design-font - glyph in a fixed 38pt circle
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.onInk)
                    .frame(width: 38, height: 38)
                    .background(Theme.ink, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.leading, 16)
            .padding(.trailing, 7)
            .padding(.vertical, 7)
            .frame(minHeight: 52)
            .frame(maxWidth: .infinity)
            .background {
                // Glass lets the text underneath run through the label.
                if reduceTransparency || contrast == .increased {
                    Capsule()
                        .fill(Theme.surface)
                        .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 1))
                } else {
                    Color.clear
                        .glassEffect(in: Capsule())
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityID)
        .accessibilityLabel(prompt)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }
}

/// The Ask sheet shared by the meeting detail and the meetings list.
struct MeetingAskSheet: View {
    /// The meeting to ask about; `nil` asks across the whole library.
    let meeting: Meeting?
    var returnsToLibrary = false
    /// Per-meeting scope only: taps a cited `[m:ss]` to seek the transcript.
    var onJumpToTime: ((TimeInterval) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(subtitle)
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Theme.Spacing.screen)
                    .padding(.bottom, 6)
                MeetingChatView(meeting: meeting, onJumpToTime: onJumpToTime.map { jump in
                    { time in
                        dismiss()
                        jump(time)
                    }
                })
            }
            .navigationTitle(NSLocalizedString("chat.ask.title", comment: "Ask"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                LibraryDestinationExit(returnsToLibrary: returnsToLibrary) { dismiss() }
            }
        }
        .hostsRecordingMiniBarInSheet()
    }

    private var subtitle: String {
        if let meeting {
            let key = settings.knowledgeEnabled
                ? "chat.ask.subtitle.meeting"
                : "chat.ask.subtitle.meeting.no_wiki"
            return String(format: NSLocalizedString(key, comment: "Ask subtitle"), meeting.title)
        }
        return String(format: NSLocalizedString("chat.ask.subtitle.library", comment: "Ask subtitle"),
                      meetings.count)
    }
}
