//
//  RecorderView.swift
//  Kurn
//
//  Full-screen recorder: pulsing record control, live waveform meter, elapsed
//  timer, pause/resume, and stop-and-save. Recording is offline-first; the file
//  is written to Documents as it records. The session behind it is app-wide
//  (`RecordingSessionController`), so the screen can be minimized into the
//  floating mini bar and expanded again without touching the capture.
//

import Combine
import os
import SwiftData
import SwiftUI

struct RecorderView: View {
    /// The live session; this view only presents it. Capture outlives the
    /// view, so dismissing the screen minimizes the recording into the mini
    /// bar (`RecordingSessionPresenter`) rather than abandoning it.
    let session: RecordingSessionController

    var body: some View {
        Group {
            if let vm = session.viewModel {
                RecorderContent(vm: vm, session: session)
            } else {
                ProgressView()
            }
        }
        // Locked for the whole screen, not just the photo sheet: this is a
        // fixed immersive layout with no landscape variant, and rotating
        // mid-recording only invited the photo sheet's camera preview to
        // come up sideways. See `AppOrientationLock`'s header.
        .onAppear { AppOrientationLock.shared.lockToPortrait() }
        .onDisappear { AppOrientationLock.shared.unlock() }
    }
}

private struct RecorderContent: View {
    @Bindable var vm: RecorderViewModel
    let session: RecordingSessionController

    @State private var levels: [Float] = Array(repeating: 0, count: 40)
    @State private var showingPhotoCapture = false
    /// Discarding a real recording deletes its audio, so it asks first.
    @State private var confirmingDiscard = false
    @AccessibilityFocusState private var discardFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Fixed 20 Hz drive for the waveform scroll — the same cadence as the
    /// recorder's metering tick.
    private let waveformClock = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()
    /// The timer digits have no standard `TextStyle` at this size, so they scale
    /// from their own base rather than a semantic `Theme` font.
    @ScaledMetric(relativeTo: .largeTitle) private var timerFontSize: CGFloat = 64

    var body: some View {
        ZStack {
            // Immersive plain black backdrop (prototype: no glow; red is the
            // Stop control and the recording dot only).
            Theme.Stage.backdrop.ignoresSafeArea()

            if vm.permissionDenied {
                RecorderPermissionView(
                    isStarting: vm.isStarting,
                    onRetry: { session.retryMicrophonePermission() },
                    onClose: { session.discard() }
                )
            } else {
                recorderLayout
            }
        }
        .navigationTitle(NSLocalizedString("recorder.title", comment: "Record"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The prototype's recorder bar has no title: the header line and
            // the title field below already name the screen. Keep the
            // `navigationTitle` for VoiceOver/back labels, hide its glyphs.
            ToolbarItem(placement: .principal) {
                Text(NSLocalizedString("recorder.title", comment: "Record"))
                    .hidden()
                    .accessibilityHidden(true)
            }
            // Minimize sits alone in its own glass capsule, as in the
            // prototype; Discard is a separate capsule after a fixed spacer so
            // the destructive action is never a thumb's width from "minimize".
            ToolbarItem(placement: .topBarLeading) {
                // Collapses the recorder into the floating mini bar so the
                // rest of the app stays usable while capture continues.
                Button {
                    session.minimize()
                } label: {
                    Image(systemName: "chevron.down")
                        .accessibilityLabel(NSLocalizedString("recorder.minimize", comment: "Minimize the recorder"))
                }
                .disabled(!session.canMinimize)
                .accessibilityIdentifier("recorder.minimize")
            }
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) {
                // `cancel()` deletes the in-progress recording once one
                // exists, so the label and role must say so — a plain
                // "Cancel" here would misrepresent a destructive action as a
                // no-op dismiss. Discarding a real recording asks first.
                let hasRecordingInProgress = vm.state != .idle || vm.isStarting
                Button(
                    hasRecordingInProgress
                        ? NSLocalizedString("recorder.discard", comment: "Discard the in-progress recording")
                        : NSLocalizedString("common.cancel", comment: "Cancel"),
                    role: hasRecordingInProgress ? .destructive : .cancel
                ) {
                    if hasRecordingInProgress {
                        confirmingDiscard = true
                    } else {
                        session.discard()
                    }
                }
                // Prototype: the Discard label is red inside its own glass
                // capsule; the destructive role alone leaves it white here.
                .tint(hasRecordingInProgress ? Theme.destructive : Theme.ink)
                .disabled(vm.isSaving)
                .accessibilityIdentifier("recorder.discard")
                .accessibilityFocused($discardFocused)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                // Photo — a photo needs an active recording to attach its
                // timestamp to (see `AudioRecorderService.registerPhoto`).
                Button {
                    AppLog.recorderUI.atInfo.info("UI: photo tapped, state=\(String(describing: vm.state), privacy: .public)")
                    showingPhotoCapture = true
                } label: {
                    Image(systemName: "camera")
                        .accessibilityLabel(NSLocalizedString("recorder.photo", comment: "Photo"))
                }
                .disabled(vm.state != .recording || vm.isSaving)
                .accessibilityShowsLargeContentViewer {
                    Label(NSLocalizedString("recorder.photo", comment: "Photo"), systemImage: "camera")
                }

                // Highlight. Marking during a pause has no "current instant"
                // to capture (mirrors `markHighlight()`'s guard).
                Button {
                    AppLog.recorderUI.atInfo.info("UI: highlight tapped, state=\(String(describing: vm.state), privacy: .public)")
                    vm.markHighlight()
                } label: {
                    Image(systemName: "flag")
                        .accessibilityLabel(NSLocalizedString("recorder.highlight", comment: "Highlight"))
                }
                .disabled(vm.state != .recording || vm.isSaving)
                .sensoryFeedback(.success, trigger: vm.highlightCount)
                .accessibilityShowsLargeContentViewer {
                    Label(NSLocalizedString("recorder.highlight", comment: "Highlight"), systemImage: "flag")
                }
            }
        }
        // The backdrop is a fixed immersive black, so pin the whole screen —
        // including the glass navigation bar — to the dark appearance rather
        // than letting it render light chrome over black in light mode.
        .preferredColorScheme(.dark)
        // Scroll on a fixed clock rather than on level *changes*: the
        // change-driven path proved able to stall after a background/lock
        // round-trip (frozen bars) even while capture continued. A clocked
        // pull of the current level can't freeze while the view is on screen.
        .onReceive(waveformClock) { _ in
            guard vm.state == .recording else { return }
            levels.removeFirst()
            levels.append(vm.level)
        }
        .kurnDialog(
            isPresented: $confirmingDiscard,
            iconSystemName: "trash.fill",
            iconTint: Theme.destructive,
            title: String(
                format: NSLocalizedString("recorder.discard.confirm.named", comment: "Discard the recording for a named meeting?"),
                vm.titleOrProvisional
            ),
            message: NSLocalizedString("recorder.discard.confirm.message", comment: "Discard recording explanation"),
            primaryTitle: NSLocalizedString("recorder.discard", comment: "Discard the in-progress recording"),
            primaryRole: .destructive,
            primaryAction: { session.discard() },
            secondaryTitle: NSLocalizedString("recorder.discard.confirm.keep", comment: "Keep recording"),
            secondaryAction: { discardFocused = true }
        )
        .confirmationDialog(
            NSLocalizedString("recorder.choose_mic.title", comment: "Choose microphone"),
            isPresented: Binding(
                get: { !vm.micChoices.isEmpty },
                set: { isPresented in
                    if !isPresented { vm.dismissMicChoices() }
                }
            ),
            titleVisibility: .visible
        ) {
            ForEach(vm.micChoices) { option in
                Button(option.name) { vm.chooseMic(uid: option.id) }
            }
            Button(NSLocalizedString("common.cancel", comment: "Cancel"), role: .cancel) {
                vm.dismissMicChoices()
            }
        }
        .errorAlert(Binding(
            get: { vm.error },
            set: { newValue in
                if let newValue {
                    vm.error = newValue
                } else {
                    vm.dismissError()
                }
            }
        ))
        // Swiping the sheet down minimizes a running recording (the
        // presentation binding routes it to `session.setPresented`); until
        // capture is running there is nothing to minimize into.
        .interactiveDismissDisabled(!session.canMinimize)
        .fullScreenCover(isPresented: $showingPhotoCapture) {
            PhotoCaptureView { data in
                vm.capturePhoto(jpegData: data)
            }
        }
    }

    private var showsLiveText: Bool { vm.isLiveTranscriptionRequested }

    // MARK: - Layout

    /// The large text sizes do not fit one screen, so everything above the
    /// transport controls scrolls there and the controls stay in reach.
    @ViewBuilder
    private var recorderLayout: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: Theme.Spacing.l) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                        headerLine
                        titleField
                        VStack(spacing: Theme.Spacing.s) {
                            timer
                            RecorderStatusView(vm: vm)
                        }
                        .frame(maxWidth: .infinity)
                        if showsLiveText {
                            liveTranscriptArea.frame(height: 320)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                controls
            }
            .padding(.horizontal, Theme.Spacing.xxl)
            .padding(.bottom, Theme.Spacing.xxl)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                headerLine
                titleField
                    .padding(.top, Theme.Spacing.xs)
                // The timer, state line and waveform are centred as one
                // block under the left-aligned header, as in the prototype.
                VStack(spacing: 0) {
                    timer
                    RecorderStatusView(vm: vm)
                        .padding(.top, Theme.Spacing.label)
                    waveform
                        .padding(.top, showsLiveText ? Theme.Spacing.xl : 40)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, showsLiveText ? Theme.Spacing.xl : 56)
                // The text takes all the height the controls leave.
                liveTranscriptArea
                    .padding(.top, Theme.Spacing.xxl)
                Spacer(minLength: Theme.Spacing.xl)
                    .layoutPriority(-1)
                controls
            }
            .padding(.horizontal, Theme.Spacing.xxl)
            .padding(.bottom, 40)
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var timer: some View {
        let content = VStack(spacing: Theme.Spacing.xs) {
            Text(vm.elapsed.clockDisplay)
                // static-policy:allow design-font - timer sized by its own ScaledMetric
                .font(.system(size: timerFontSize, weight: .ultraLight, design: .default))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .foregroundStyle(Theme.Stage.primary)
                .contentTransition(.numericText())
            if vm.highlightCount > 0 {
                Label("\(vm.highlightCount)", systemImage: "bookmark.fill")
                    .font(Theme.footnoteEmphasized)
                    .foregroundStyle(Theme.warning)
                    .contentTransition(.numericText())
            }
        }
        // Elapsed time and highlight count used to be two separate VoiceOver
        // stops; combined into one composed phrase (e.g. "12:34, 2
        // highlights") instead of leaving them as unrelated elements.
        if vm.highlightCount > 0 {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(timerAccessibilityLabel)
        } else {
            content
        }
    }

    private var timerAccessibilityLabel: String {
        String(
            format: NSLocalizedString(
                "recorder.accessibility.timer_with_highlights",
                comment: "Elapsed time, highlight count"
            ),
            vm.elapsed.clockDisplay,
            vm.highlightCount
        )
    }

    private var titleField: some View {
        TextField(
            "",
            text: $vm.meetingTitle,
            prompt: Text(vm.provisionalTitle).foregroundStyle(Theme.Stage.tertiary)
        )
        .font(Theme.title)
        .foregroundStyle(Theme.Stage.primary)
        .tint(Theme.record)
        .accessibilityIdentifier("recorder.title")
        // Explicit, persistent label — VoiceOver stops reading the
        // placeholder as soon as the field has a value, unlike a label.
        .accessibilityLabel(NSLocalizedString(
            "recorder.title_field.accessibility_label",
            comment: "Meeting title text field (VoiceOver)"
        ))
    }

    @ViewBuilder
    private var liveTranscriptArea: some View {
        if vm.isLiveTranscriptionRequested {
            LiveTranscriptBox(
                caption: liveTranscriptCaption,
                paragraphs: vm.liveParagraphs,
                status: liveTranscriptStatus,
                isWarning: vm.isLiveTranscriptionUnavailable
            )
        }
    }

    /// Names the provider while the audio is leaving the device.
    private var liveTranscriptCaption: String {
        guard let provider = vm.liveTranscriptionProviderName else {
            return NSLocalizedString("recorder.live_caption", comment: "Live transcript caption")
        }
        return String(
            format: NSLocalizedString("recorder.live_caption_cloud", comment: "Live transcript caption while audio is sent to a provider"),
            provider
        )
    }

    /// What the box says while it has no text, or once there will be no more.
    private var liveTranscriptStatus: String? {
        if vm.isLiveTranscriptionUnavailable {
            return NSLocalizedString("recorder.live_unavailable", comment: "Live transcription unavailable")
        }
        if vm.isLiveTranscriptionLoading {
            return NSLocalizedString("recorder.live_loading", comment: "Preparing live transcription")
        }
        return vm.liveParagraphs.isEmpty ? NSLocalizedString("recorder.live_listening", comment: "Listening…") : nil
    }

    /// White level bars, 70pt tall and centred, as in the prototype; paused
    /// bars sit flat and dimmed, idle bars are a faint resting line.
    private var waveform: some View {
        let paused = vm.state == .paused
        return HStack(alignment: .center, spacing: Theme.Spacing.xs) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule()
                    .fill(Theme.Stage.primary.opacity(barOpacity))
                    .frame(width: 3, height: paused ? 6 : max(6, CGFloat(levels[i]) * 70))
            }
        }
        .frame(height: 70)
        // static-policy:allow design-motion - follows the 0.05s level sampling
        .kurnAnimation(.linear(duration: 0.06), value: levels)
        // Purely decorative: the recording state and elapsed time are already
        // announced as text above, and a live level readout at 20 Hz would be
        // noise, not signal, to VoiceOver.
        .accessibilityHidden(true)
    }

    /// Three fixed circles: pause and the mic at 64pt on dark glass, and the
    /// one red control — Stop — larger at 84pt with a thin white ring.
    private var controls: some View {
        HStack(spacing: 28) {
            controlCircle(size: 64, disabled: !vm.acceptsControls) {
                AppLog.recorderUI.atInfo.info("UI: pause/resume tapped, state=\(String(describing: vm.state), privacy: .public)")
                vm.togglePause()
            } label: {
                Image(systemName: vm.state == .paused ? "play.fill" : "pause.fill")
                    // static-policy:allow design-font - glyph in a fixed transport control
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.Stage.primary)
            }
            .accessibilityLabel(vm.state == .paused
                ? NSLocalizedString("recorder.resume", comment: "Resume")
                : NSLocalizedString("recorder.pause", comment: "Pause"))
            .accessibilityShowsLargeContentViewer {
                Label(
                    vm.state == .paused
                        ? NSLocalizedString("recorder.resume", comment: "Resume")
                        : NSLocalizedString("recorder.pause", comment: "Pause"),
                    systemImage: vm.state == .paused ? "play.fill" : "pause.fill"
                )
            }

            // Stop & save — the only red control on the screen.
            Button {
                AppLog.recorderUI.atInfo.info("UI: stop tapped, state=\(String(describing: vm.state), privacy: .public)")
                Task { await vm.finishFromScreen() }
            } label: {
                Image(systemName: "stop.fill")
                    // static-policy:allow design-font - glyph in a fixed transport control
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.Stage.primary)
                    .frame(width: 84, height: 84)
                    .background(Theme.record, in: Circle())
                    .overlay(Circle().stroke(Theme.Stage.stroke, lineWidth: 5))
            }
            .buttonStyle(.plain)
            .disabled(!vm.acceptsControls)
            .accessibilityLabel(NSLocalizedString("recorder.stop", comment: "Stop"))
            .accessibilityIdentifier("recorder.stop")
            .accessibilityShowsLargeContentViewer {
                Label(NSLocalizedString("recorder.stop", comment: "Stop"), systemImage: "stop.fill")
            }

            controlCircle(size: 64, disabled: vm.micPickerDisabled || vm.isSaving) {
                Task { await vm.presentMicChoices() }
            } label: {
                Image(systemName: "mic")
                    // static-policy:allow design-font - glyph in a fixed transport control
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.Stage.primary)
            }
            .accessibilityLabel(NSLocalizedString("recorder.choose_mic.title", comment: "Choose microphone"))
            .accessibilityHint(vm.micPickerDisabled
                ? NSLocalizedString("recorder.mic.builtin_forced_hint", comment: "Built-in mic forced in Settings")
                : "")
            .accessibilityShowsLargeContentViewer {
                Label(
                    NSLocalizedString("recorder.choose_mic.title", comment: "Choose microphone"),
                    systemImage: "mic"
                )
            }
        }
        .frame(maxWidth: .infinity)
        .opacity(vm.acceptsControls ? 1 : 0.5)
    }

    /// The 64pt glass circle shared by the pause and mic controls.
    private func controlCircle<Label: View>(
        size: CGFloat,
        disabled: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .frame(width: size, height: size)
                .background(Theme.Stage.fill, in: Circle())
                .overlay(Circle().stroke(Theme.Stage.stroke, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private var barOpacity: Double {
        switch vm.state {
        case .recording: return 0.9
        case .paused: return 0.4
        case .idle: return 0.3
        }
    }
}

private extension RecorderContent {
    /// "New meeting · <Fri, Nov 21>" — the date the capture started, kept
    /// small and secondary above the editable title.
    private var headerLine: some View {
        Text(String(
            format: NSLocalizedString("recorder.header", comment: "Recorder header with date"),
            vm.recordingStartDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        ))
        .font(Theme.footnote)
        .foregroundStyle(Theme.Stage.secondary)
    }
}
