//
//  CrossMeetingSpeakerMatchView.swift
//  Kurn
//
//  Sheet offering a voiceprint match found in a different meeting, for a
//  speaker just created in this one. Confirming copies the name; dismissing
//  leaves the new row exactly as it was — unnamed, still renameable by hand.
//  Never applies the match itself; see `TranscriptionCoordinator.applyCrossMeetingMatch`.
//

import SwiftUI

struct CrossMeetingSpeakerMatchView: View {
    @Environment(\.dismiss) private var dismiss

    let match: TranscriptionCoordinator.CrossMeetingSpeakerMatch
    let onConfirm: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Spacing.xl) {
                SpeakerAvatar(name: match.matchedSpeaker.name, colorHex: match.matchedSpeaker.color, isProminent: true)

                Text(
                    String(
                        format: NSLocalizedString(
                            "speaker.cross_meeting_match.message",
                            comment: "This sounds like %@ from \"%@\". Apply the name?"
                        ),
                        match.matchedSpeaker.name,
                        match.matchedMeetingTitle
                    )
                )
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.textPrimary)

                Text(NSLocalizedString("speaker.cross_meeting_match.disclaimer", comment: "Voice match disclaimer"))
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)

                Spacer()

                Button {
                    onConfirm()
                    dismiss()
                } label: {
                    Text(
                        String(
                            format: NSLocalizedString(
                                "speaker.cross_meeting_match.confirm",
                                comment: "Yes, it's %@"
                            ),
                            match.matchedSpeaker.name
                        )
                    )
                    .frame(maxWidth: .infinity)
                }
                .inkProminent()

                Button {
                    dismiss()
                } label: {
                    Text(NSLocalizedString("speaker.cross_meeting_match.dismiss", comment: "Not now"))
                        .frame(maxWidth: .infinity)
                }
                .inkSecondary()
            }
            .padding(Theme.Spacing.xxl)
            .navigationTitle(NSLocalizedString("speaker.cross_meeting_match.title", comment: "Familiar voice"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "Cancel")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
