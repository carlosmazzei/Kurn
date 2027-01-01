//
//  MeetingDetailPhotos.swift
//  Kurn
//
//  The Recordings tab's photo strip. Isolated here (like
//  `MeetingDetailActions.swift`/`MeetingDetailToolbar.swift`) so the main
//  view file stays under SwiftLint's file-length limit.
//
//  Shown independently of `TranscriptView`'s inline photo markers, which
//  need transcript segments to anchor to and so stay empty until
//  transcription finishes — a photo taken during a recording that hasn't
//  been transcribed yet (the common case right after stopping) would
//  otherwise be invisible anywhere in the UI.
//

import SwiftUI

extension MeetingDetailView {
    @ViewBuilder
    var photosSection: some View {
        let timeline = self.timeline
        let photos = timeline.photos
        if !photos.isEmpty {
            Text(NSLocalizedString("detail.photos", comment: "Photos")).cardSectionHeader(topPadding: Theme.Spacing.l)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Theme.Spacing.l) {
                    ForEach(photos) { photo in
                        Button {
                            presentedSheet = .photo(photo)
                        } label: {
                            VStack(spacing: Theme.Spacing.xs) {
                                PhotoThumbnail(photo: photo, size: 84)
                                Text(timeline.meetingTime(of: photo).clockDisplay)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .monospacedDigit()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, Theme.Spacing.xs)
            }
            .clearListRow()
        }
    }

    /// A photo reference in the summary, by its time in the meeting (`SummarySection.photoTimestamps`).
    func showPhoto(atMeetingRelativeTime time: TimeInterval) {
        if let photo = timeline.photo(nearest: time) { presentedSheet = .photo(photo) }
    }
}
