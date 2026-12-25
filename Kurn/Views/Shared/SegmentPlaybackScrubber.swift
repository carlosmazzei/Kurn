import SwiftUI

/// The player card content: elapsed/remaining times, the scrub slider, and one
/// transport row (speed, ±15 s, play/pause, enhanced voice). Used by the Audio
/// tab and by a Knowledge citation; the voice chip and the close button show
/// only when their action is given. Playback logic stays with the owner — this
/// only renders it.
struct SegmentPlaybackScrubber: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let isPlaying: Bool
    let playbackRate: Float
    var isEnhanced: Bool = false
    var enhancementProgress: Double?
    /// A first Play is still loading the file.
    var isLoading: Bool = false
    var positionIdentifier = "detail.player.position"
    var playIdentifier = "detail.player.play"
    let onSeek: (TimeInterval) -> Void
    let onSkip: (TimeInterval) -> Void
    let onTogglePlay: () -> Void
    let onCycleRate: () -> Void
    var onToggleEnhancement: (() -> Void)?
    /// Closes the player: the owner stops playback and drops the card.
    var onClose: (() -> Void)?

    private var layout: PlaybackScrubberLayout {
        PlaybackScrubberLayout(currentTime: currentTime, duration: duration)
    }

    private var playableDuration: TimeInterval { layout.playableDuration }
    private var sliderUpperBound: TimeInterval { layout.sliderUpperBound }
    private var boundedCurrentTime: TimeInterval { layout.boundedCurrentTime }
    private var remainingTime: TimeInterval { max(0, playableDuration - boundedCurrentTime) }
    private var isEnhancing: Bool { enhancementProgress != nil }

    /// "1×", "1.5×", "0.5×" — `%g` drops trailing zeros and the decimal point.
    private var rateLabel: String { PlaybackScrubberLayout.rateLabel(playbackRate) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(boundedCurrentTime.clockDisplay)
                Spacer(minLength: 8)
                Text("-\(remainingTime.clockDisplay)")
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(Theme.title3)
                            .foregroundStyle(Theme.textTertiary)
                            .frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("detail.close_player", comment: "Close player"))
                    .accessibilityIdentifier("detail.player.close")
                }
            }
            .font(Theme.footnote)
            .monospacedDigit()
            .foregroundStyle(Theme.textSecondary)

            Slider(
                value: Binding(
                    get: { boundedCurrentTime },
                    set: { onSeek($0) }
                ),
                in: 0...sliderUpperBound
            )
            .tint(Theme.ink)
            .frame(minHeight: Theme.Metrics.touchTarget)
            .disabled(playableDuration <= 0)
            // VoiceOver's Adjustable rotor acts on the slider itself, so it
            // needs its own label/value — the container's `.contain` grouping
            // below keeps this reachable but doesn't supply them on its own.
            .accessibilityLabel(NSLocalizedString("detail.playback_position", comment: "Playback position"))
            .accessibilityValue("\(boundedCurrentTime.clockDisplay) / \(playableDuration.clockDisplay)")
            .accessibilityIdentifier(positionIdentifier)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    rateChip
                    skipButton(interval: -AudioPlayerService.skipInterval,
                               icon: "gobackward.15",
                               label: NSLocalizedString("detail.skip_backward", comment: "Skip back 15 seconds"))
                    togglePlayButton
                    skipButton(interval: AudioPlayerService.skipInterval,
                               icon: "goforward.15",
                               label: NSLocalizedString("detail.skip_forward", comment: "Skip forward 15 seconds"))
                    if onToggleEnhancement != nil { voiceChip }
                }
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        skipButton(interval: -AudioPlayerService.skipInterval,
                                   icon: "gobackward.15",
                                   label: NSLocalizedString("detail.skip_backward", comment: "Skip back 15 seconds"))
                        togglePlayButton
                        skipButton(interval: AudioPlayerService.skipInterval,
                                   icon: "goforward.15",
                                   label: NSLocalizedString("detail.skip_forward", comment: "Skip forward 15 seconds"))
                    }
                    HStack(spacing: 12) {
                        rateChip
                        if onToggleEnhancement != nil { voiceChip }
                    }
                }
            }
            .frame(maxWidth: .infinity)

            if let enhancementProgress {
                EnhancementProgressView(progress: enhancementProgress)
            }
        }
        // `.contain` rather than `.combine`: combining flattens the children into
        // one element, which makes the speed and enhancement buttons unreachable
        // to VoiceOver. The slider carries the position label and value.
        .accessibilityElement(children: .contain)
    }

    private var rateChip: some View {
        Button(action: onCycleRate) {
            Text(rateLabel)
                .font(Theme.footnoteEmphasized)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(Theme.ink)
                .kurnChip(.compact, isInteractive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NSLocalizedString("detail.playback_speed", comment: "Playback speed"))
        .accessibilityValue(rateLabel)
    }

    private func skipButton(interval: TimeInterval, icon: String, label: String) -> some View {
        Button { onSkip(interval) } label: {
            Image(systemName: icon)
                .accessibilityHidden(true)
                .font(Theme.bodyEmphasized)
                .foregroundStyle(Theme.ink)
                .frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(playableDuration <= 0)
        .accessibilityLabel(label)
    }

    private var togglePlayButton: some View {
        Button(action: onTogglePlay) {
            Group {
                if isLoading {
                    ProgressView().controlSize(.small).tint(Theme.onInk)
                } else {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(Theme.title3)
                        .foregroundStyle(Theme.onInk)
                }
            }
            .kurnRoundControl(diameter: 46, fill: Theme.ink)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying
            ? NSLocalizedString("detail.pause_recording", comment: "Pause recording")
            : NSLocalizedString("detail.play_recording", comment: "Play recording"))
        .accessibilityIdentifier(playIdentifier)
        .disabled(isLoading)
    }

    /// The "Voice" chip: enhanced audio when a rendered copy exists, ink-filled
    /// while it is on.
    private var voiceChip: some View {
        Button { onToggleEnhancement?() } label: {
            HStack(spacing: 5) {
                if isEnhancing {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.mini)
                } else {
                    Image(systemName: "person.wave.2")
                        .font(Theme.captionEmphasized)
                        .accessibilityHidden(true)
                }
                Text(NSLocalizedString("detail.voice", comment: "Voice"))
                    .font(Theme.footnoteEmphasized)
            }
            .foregroundStyle(isEnhanced ? Theme.onInk : Theme.ink)
            .kurnChip(.compact, fill: isEnhanced ? Theme.ink : Theme.fill, isInteractive: true)
        }
        .buttonStyle(.plain)
        .disabled(isEnhancing)
        .accessibilityIdentifier("detail.player.voice")
        .accessibilityLabel(NSLocalizedString("detail.playback_enhancement", comment: "Enhanced audio"))
        .accessibilityInputLabels([
            NSLocalizedString("detail.voice", comment: "Voice"),
            NSLocalizedString("detail.playback_enhancement", comment: "Enhanced audio")
        ])
        .accessibilityValue(
            isEnhancing
                ? NSLocalizedString("detail.enhancing_audio", comment: "Enhancing audio")
                : (isEnhanced
                    ? NSLocalizedString("common.on", comment: "On")
                    : NSLocalizedString("common.off", comment: "Off"))
        )
    }
}
