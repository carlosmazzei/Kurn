//
//  LiveTranscriptBox.swift
//  Kurn
//
//  The live transcript in the recorder. It follows the newest words until the
//  person scrolls back, and again once they return to the end.
//

import SwiftUI

struct LiveTranscriptBox: View {
    let caption: String
    let paragraphs: [String]
    /// Said instead of the text, or under it when there will be no more.
    let status: String?
    let isWarning: Bool

    @State private var position = ScrollPosition(edge: .bottom)
    @State private var isFollowing = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(caption)
                .font(Theme.caption2Emphasized)
                .tracking(1.5)
                .foregroundStyle(Theme.Stage.tertiary)
            ScrollView {
                // Lazy: an hour of text redraws only its last paragraph.
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    ForEach(paragraphs.indices, id: \.self) { index in
                        Text(verbatim: paragraphs[index])
                            .foregroundStyle(Theme.Stage.primary)
                    }
                    if let status {
                        Text(status)
                            .foregroundStyle(isWarning ? Theme.warning : Theme.Stage.tertiary)
                    }
                }
                .font(Theme.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition($position)
            .onScrollPhaseChange { old, new, context in
                if new == .interacting {
                    isFollowing = false
                } else if new == .idle, old != .animating {
                    isFollowing = Self.isAtEnd(context.geometry)
                }
            }
            .onChange(of: paragraphs) { _, _ in
                if isFollowing { scrollToEnd() }
            }
            .overlay(alignment: .bottomTrailing) {
                if !isFollowing { latestButton }
            }
            .kurnAnimation(Theme.Motion.quick, value: isFollowing)
        }
        .padding(Theme.Spacing.row)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.Stage.fill, in: Theme.Corner.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorder.live")
    }

    private var latestButton: some View {
        Button {
            isFollowing = true
            scrollToEnd()
        } label: {
            Image(systemName: "arrow.down")
                .font(Theme.footnoteEmphasized)
                .foregroundStyle(Theme.onInk)
                .kurnRoundControl(diameter: 36, fill: Theme.ink)
                .accessibilityLabel(NSLocalizedString("recorder.live_latest", comment: "Go back to the newest live text"))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("recorder.live.latest")
    }

    private func scrollToEnd() {
        withAnimation(Theme.Motion.scroll(reduceMotion: reduceMotion)) { position.scrollTo(edge: .bottom) }
    }

    private static func isAtEnd(_ geometry: ScrollGeometry) -> Bool {
        geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 24
    }
}
