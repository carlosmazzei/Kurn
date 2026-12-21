//
//  MeetingChatView.swift
//  Kurn
//
//  "Chat with your meetings": an agent that answers from the selected sources with
//  tools. Used two ways — as a tab inside a single meeting (`meeting` non-nil), and
//  as a library-wide "Ask" sheet from the meetings list (`meeting` nil). This view
//  resolves the retained conversation; `MeetingChatConversationView` renders it.
//

import KurnCore
import SwiftUI

struct MeetingChatView: View {
    /// The meeting to chat about, or `nil` to ask across the whole library.
    let meeting: Meeting?
    /// Invoked when the user taps a cited `[m:ss]` in an answer; the host seeks that absolute
    /// meeting time. Per-meeting scope only.
    var onJumpToTime: ((TimeInterval) -> Void)?
    /// A conversation the caller owns (Ask from a Knowledge entity, K5.3), so the library Ask keeps its
    /// scope; `initialScope`/`initialDraft` are applied to it once.
    var conversation: MeetingChatViewModel?
    var initialScope: ChatSourceScope?
    var initialDraft: String?

    /// The app-wide owner of conversations (NH05): a run outlives this view. Optional only so a
    /// view built outside the app environment still works, with a conversation of its own.
    @Environment(ChatConversationHost.self) private var conversations: ChatConversationHost?
    @State private var detached = MeetingChatViewModel()

    var body: some View {
        MeetingChatConversationView(meeting: meeting, onJumpToTime: onJumpToTime,
                                    vm: conversation ?? conversations?.conversation(for: meeting?.id) ?? detached,
                                    initialScope: initialScope, initialDraft: initialDraft)
    }
}
