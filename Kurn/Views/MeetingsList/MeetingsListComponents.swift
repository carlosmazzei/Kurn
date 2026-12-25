//
//  MeetingsListComponents.swift
//  Kurn
//
//  Reusable components for the meetings list so `MeetingsListView` stays focused
//  on state and navigation.
//

import KurnCore
import LocalAuthentication
import SwiftUI

struct FirstRecordingPrompt: View {
    let start: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let title = NSLocalizedString("meetings.empty.title", comment: "No meetings")
        let explanation = Text(NSLocalizedString("meetings.empty.subtitle", comment: ""))
        if dynamicTypeSize.isAccessibilitySize {
            // Keep the action above the longer explanation when it fills a screen.
            VStack(spacing: 16) {
                Text(title).font(Theme.headline).accessibilityAddTraits(.isHeader)
                recordButton
                explanation.foregroundStyle(Theme.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        } else {
            ContentUnavailableView {
                Label(title, systemImage: "waveform")
            } description: {
                explanation
            } actions: {
                recordButton
            }
        }
    }

    private var recordButton: some View {
        let title = NSLocalizedString("meetings.empty.record_first", comment: "Record your first meeting")
        return Button(action: start) {
            ViewThatFits(in: .horizontal) {
                Text(title).fixedSize()
                Text(NSLocalizedString("meetings.record", comment: "Record"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: Theme.Metrics.touchTarget)
            .padding(.horizontal, 24)
        }
        .buttonStyle(.glassProminent)
        .tint(Theme.record)
        .accessibilityLabel(title)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The lock screen, rendered by `SecurityCoverView` in the cover window that
/// sits above the whole app. Offers a retry button when the user cancels the
/// prompt or biometrics fail. Only when the device has no passcode configured
/// does a Settings button let the user turn the auth requirement off instead
/// of leaving them stranded — the cover presents that (deliberately minimal)
/// sheet itself, since nothing below the cover window is reachable. Triggering authentication is the cover's job, not this view's.
struct LockedRecordingsView: View {
    let gate: RecordingAccessGate
    @Binding var showingSettings: Bool

    /// The biometric the system prompt will lead with, read once — only a
    /// `canEvaluatePolicy` check, so choosing the glyph never triggers a
    /// prompt. Falls back to the generic open lock when there is no biometric.
    private static let unlockGlyph: String = {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            return "lock.open"
        }
        switch context.biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        default: return "lock.open"
        }
    }()

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill")
                .font(Theme.heroGlyph)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            Text(NSLocalizedString("recordings.locked_title", comment: "Recordings Locked"))
                .font(Theme.title)
                .foregroundStyle(Theme.textPrimary)
            Text(NSLocalizedString("recordings.locked_subtitle", comment: "Authenticate to view"))
                .font(Theme.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            if let message = gate.lastError?.errorDescription {
                Text(message)
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.warning)
                    .multilineTextAlignment(.center)
            }
            // The one action this screen exists for — Liquid Glass primary
            // button language (Theme.swift, "Button language"), not a
            // hand-drawn rectangle.
            Button {
                Task { await gate.authenticate() }
            } label: {
                Label(
                    NSLocalizedString("recordings.unlock_button", comment: "Unlock"),
                    systemImage: Self.unlockGlyph
                )
                .font(Theme.subheadlineEmphasized)
                .foregroundStyle(Theme.onInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .inkProminent()
            .padding(.top, 4)
            // Only when the device cannot authenticate at all; see
            // `RecordingAccessGate.offersSettingsEscapeHatch`.
            if gate.offersSettingsEscapeHatch {
                Button {
                    showingSettings = true
                } label: {
                    Text(NSLocalizedString("recordings.open_settings", comment: "Open Settings"))
                        .font(Theme.subheadlineEmphasized)
                        .foregroundStyle(Theme.link)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Where a meetings-list row sits in its day group; decides which corners round.
enum MeetingRowPosition {
    case only, first, middle, last

    init(index: Int, count: Int) {
        switch (index == 0, index == count - 1) {
        case (true, true): self = .only
        case (true, false): self = .first
        case (false, true): self = .last
        case (false, false): self = .middle
        }
    }

    var roundsTop: Bool { self == .only || self == .first }
    var roundsBottom: Bool { self == .only || self == .last }
}

/// The surface of one meetings-list row, drawn by the row itself.
///
/// An inset-grouped `List` keeps its rounded section mask fixed while a row is
/// swiped, so the text slid under a stationary left edge and the card looked
/// cut rather than moved. Each row now carries its own corners (and its own
/// hairline), so the whole card — shape included — travels with the swipe.
struct MeetingRowBackground: View {
    let position: MeetingRowPosition

    var body: some View {
        let radius = Theme.Radius.card
        UnevenRoundedRectangle(
            topLeadingRadius: position.roundsTop ? radius : 0,
            bottomLeadingRadius: position.roundsBottom ? radius : 0,
            bottomTrailingRadius: position.roundsBottom ? radius : 0,
            topTrailingRadius: position.roundsTop ? radius : 0,
            style: .continuous
        )
        .fill(Theme.surface)
        .overlay(alignment: .bottom) {
            if !position.roundsBottom {
                Rectangle()
                    .fill(Theme.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 16)
            }
        }
        // A plain `List` paints a row background across the whole cell and ignores
        // `listRowInsets`, so the card's side margin is drawn here instead.
        .padding(.horizontal, MeetingRowBackground.sideMargin)
    }

    /// The gap between the screen edge and the card.
    static let sideMargin: CGFloat = 16
}

extension View {
    /// Makes a plain-`List` row draw its own rounded surface, like the meetings
    /// list, so the whole card travels with a swipe instead of sliding under a
    /// stationary grouped-section mask. The list must use `.listStyle(.plain)`.
    func swipeableCardRow(position: MeetingRowPosition) -> some View {
        self
            .padding(.horizontal, MeetingRowBackground.sideMargin + 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(MeetingRowBackground(position: position))
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
    }
}

extension View {
    /// A section title as its own flat row above card rows (a plain `List`
    /// would pin a real `Section` header).
    func cardSectionHeader(topPadding: CGFloat = 0) -> some View {
        self
            .font(Theme.footnoteEmphasized)
            .foregroundStyle(Theme.textSecondary)
            .padding(.top, topPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 4, trailing: 20))
    }

    /// Small explanatory text under a group of card rows.
    func cardSectionFooter() -> some View {
        self
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 0, trailing: 20))
    }
}

/// One row in the meetings list: title, a metadata-or-status line, an optional
/// folder/tags line, and trailing grey indicators (favourite, transcript,
/// summary count). No card chrome — it sits in a grouped `List` row.
struct MeetingCard: View {
    let meeting: Meeting
    /// Flat (non-day-grouped) sorts prefix the metadata line with the short
    /// date, since no section header carries it.
    var showsDate = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                // The generated default title is a timestamp, not prose: it
                // stays on one line even beside the trailing indicators,
                // shrinking before it ever wraps. Typed and AI titles keep
                // two lines — their words matter. VoiceOver reads the full
                // string via the row's combined label either way.
                Text(primaryTitle)
                    .font(Theme.subheadlineEmphasized)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(meeting.isDefaultTitle ? 1 : 2)
                    .minimumScaleFactor(meeting.isDefaultTitle ? 0.85 : 1)

                // The AI title is the subtitle: it helps tell meetings apart
                // without ever replacing the title the person sees elsewhere.
                if let secondaryTitle {
                    Text(secondaryTitle)
                        .font(Theme.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }

                statusOrMetadata

                classifiers
            }
            Spacer(minLength: 12)
            indicators
        }
        .contentShape(Rectangle())
    }

    private var trimmedAITitle: String? {
        let trimmed = meeting.aiTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The meeting's own title always leads — typed or the generated default
    /// — so a card is identified the same way everywhere in the app.
    private var primaryTitle: String { meeting.title }

    /// The AI title is the subtitle whenever it exists and differs.
    private var secondaryTitle: String? {
        guard let trimmedAITitle, trimmedAITitle != meeting.title else { return nil }
        return trimmedAITitle
    }

    /// Line 2: the time/duration line, replaced by status words whenever the
    /// meeting needs attention (transcribing, queued, failed).
    @ViewBuilder
    private var statusOrMetadata: some View {
        switch meeting.aggregateStatus {
        case .inProgress:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                    .accessibilityHidden(true)
                Text(NSLocalizedString("meetings.status.transcribing", comment: "Transcribing"))
            }
            .font(Theme.footnote)
            .foregroundStyle(Theme.warning)
        case .pending:
            Text(NSLocalizedString("meetings.status.queued", comment: "Queued to resume"))
                .font(Theme.footnote)
                .foregroundStyle(Theme.warning)
        case .failed:
            Text(NSLocalizedString("meetings.status.transcription_failed", comment: "Transcription failed"))
                .font(Theme.footnote)
                .foregroundStyle(Theme.destructive)
        case .none, .done:
            Text(metadataLine)
                .font(Theme.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    /// "18:28 · 12 min" for day-grouped lists, "Nov 20 · 18:28 · 12 min" for
    /// flat sorts. The duration joins only when the meeting has audio.
    private var metadataLine: String {
        var parts: [String] = []
        if showsDate {
            parts.append(meeting.createdAt.formatted(.dateTime.month(.abbreviated).day()))
        }
        parts.append(meeting.createdAt.formatted(date: .omitted, time: .shortened))
        if meeting.totalDuration > 0 {
            parts.append(durationText)
        }
        return parts.joined(separator: " · ")
    }

    private var durationText: String {
        Duration.seconds(meeting.totalDuration)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated,
                              maximumUnitCount: 2))
    }

    /// Line 3: folder glyph + name, then up to three tag dots + names, then
    /// "+N" — only rendered when the meeting has either.
    @ViewBuilder
    private var classifiers: some View {
        let visibleTags = Array(meeting.orderedTags.prefix(3))
        let overflowCount = max(0, meeting.tags.count - visibleTags.count)
        if meeting.folder != nil || !meeting.tags.isEmpty {
            FlowLayout(horizontalSpacing: 10, verticalSpacing: 4) {
                if let folder = meeting.folder {
                    HStack(spacing: 4) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(Color(hex: folder.colorHex))
                            .accessibilityHidden(true)
                        Text(folder.name)
                            .lineLimit(1)
                    }
                }
                ForEach(visibleTags) { tag in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(hex: tag.colorHex))
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(tag.name)
                            .lineLimit(1)
                    }
                }
                if overflowCount > 0 {
                    Text("+\(overflowCount)")
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
        }
    }

    /// Trailing grey glyphs, read top-aligned against the title line.
    @ViewBuilder
    private var indicators: some View {
        HStack(spacing: 8) {
            if meeting.isFavorite {
                Image(systemName: "star.fill")
                    .accessibilityHidden(true)
            }
            if meeting.aggregateStatus == .done {
                Image(systemName: "text.alignleft")
                    .accessibilityHidden(true)
            }
            if !meeting.summaries.isEmpty {
                HStack(spacing: 2) {
                    Image(systemName: "sparkles")
                        .accessibilityHidden(true)
                    if meeting.summaries.count > 1 {
                        Text("\(meeting.summaries.count)")
                    }
                }
            }
        }
        .font(Theme.footnote)
        .foregroundStyle(Theme.indicator)
    }

    /// One spoken line combining title, status/time and the indicator words
    /// ("Favourite", "Transcribed", "N summaries") the glyphs stand for. The
    /// row Button reads it via `accessibilitySummary` — the combined-a11y
    /// element lives on the button, not on this inner stack, so the button's
    /// hit point stays tappable in every row.
    var accessibilitySummary: String {
        var parts = [primaryTitle]
        if let secondaryTitle { parts.append(secondaryTitle) }
        switch meeting.aggregateStatus {
        case .inProgress:
            parts.append(NSLocalizedString("meetings.status.transcribing", comment: "Transcribing"))
        case .pending:
            parts.append(NSLocalizedString("meetings.status.queued", comment: "Queued to resume"))
        case .failed:
            parts.append(NSLocalizedString("meetings.status.transcription_failed", comment: "Transcription failed"))
        case .none, .done:
            parts.append(metadataLine)
        }
        if meeting.isFavorite {
            parts.append(NSLocalizedString("meetings.favorite", comment: "Favorite"))
        }
        if meeting.aggregateStatus == .done {
            parts.append(NSLocalizedString("status.done", comment: "Done"))
        }
        if !meeting.summaries.isEmpty {
            let count = meeting.summaries.count
            let key = count == 1 ? "meetings.summary_count.one" : "meetings.summary_count.other"
            parts.append(String(format: NSLocalizedString(key, comment: "Summary count"), count))
        }
        return parts.joined(separator: ", ")
    }
}
