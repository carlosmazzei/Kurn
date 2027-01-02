//
//  WatchRecorderView.swift
//  KurnWatch
//
//  Single-screen remote control: starts a recording on the iPhone from the
//  idle screen, and mirrors its state with pause, resume, or stop without
//  touching the phone.
//

import SwiftUI

struct WatchRecorderView: View {
    @Environment(WatchConnectivityManager.self) private var connectivity
    @Environment(\.scenePhase) private var scenePhase

    private var session: WatchRemoteSession { connectivity.session }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.s) {
                if session.snapshot.phase == .idle {
                    idleView
                } else {
                    activeView(session.snapshot)
                }
                noticeText
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.label)
            .padding(.vertical, Theme.Spacing.s)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await connectivity.checkWhileVisible()
        }
        .onChange(of: message) { _, new in
            guard let new else { return }
            AccessibilityNotification.Announcement(new.text).post()
        }
    }

    private var idleView: some View {
        VStack(spacing: Theme.Spacing.s) {
            // The phone owns capture; this button only asks it to start —
            // a red disc inside a dark circle, like the recorder's Stop.
            Button {
                Task { await connectivity.send(.start) }
            } label: {
                ZStack {
                    Circle()
                        .fill(Theme.Stage.fill)
                        .frame(width: 84, height: 84)
                    Circle()
                        .fill(Theme.Stage.record)
                        .frame(width: 34, height: 34)
                }
                .opacity(session.acceptsCommands ? 1 : Self.disabledOpacity)
            }
            .buttonStyle(.plain)
            .disabled(!session.acceptsCommands)
            .accessibilityLabel(Text("watch.start.title"))

            if session.acceptsCommands {
                Text("watch.start.subtitle")
                    .font(Theme.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.Stage.secondary)
            } else {
                progress(NSLocalizedString("watch.pending.start", comment: "The iPhone was asked to start recording"))
            }
        }
    }

    private func activeView(_ snapshot: WatchRecordingSnapshot) -> some View {
        let isRunning = snapshot.phase == .recording
        return VStack(spacing: Theme.Spacing.s) {
            if let pending = session.pending {
                progress(Self.pendingText(pending))
            } else {
                Text("\(Text(Self.stateKey(snapshot.phase))) · \(snapshot.meetingTitle)")
                    .font(Theme.caption)
                    .foregroundStyle(snapshot.phase == .interrupted ? Theme.Stage.warning : Theme.Stage.secondary)
                    .lineLimit(1)
            }

            (isRunning ? Text(snapshot.timerOrigin, style: .timer) : Text(snapshot.accumulatedElapsed.formattedTimer))
                .font(Theme.timer)
                .foregroundStyle(session.isOutOfDate ? Theme.Stage.tertiary : Theme.Stage.primary)
                .accessibilityAddTraits(isRunning ? .updatesFrequently : [])

            if snapshot.highlightCount > 0 {
                Label("\(snapshot.highlightCount)", systemImage: "bookmark.fill")
                    .font(Theme.caption2)
                    .foregroundStyle(Theme.Stage.warning)
                    .accessibilityLabel(Self.highlightCountLabel(snapshot.highlightCount))
            }

            HStack(spacing: Theme.Spacing.s) {
                control(
                    isRunning ? "watch.pause" : "watch.resume",
                    systemImage: isRunning ? "pause.fill" : "play.fill",
                    command: isRunning ? .pause : .resume
                )
                control("watch.stop", systemImage: "stop.fill", command: .stop, role: .destructive, fill: Theme.Stage.record)
                control("watch.highlight", systemImage: "bookmark.fill", command: .highlight, isEnabled: isRunning)
            }
        }
    }

    private func control(
        _ label: LocalizedStringKey,
        systemImage: String,
        command: WatchCommand,
        role: ButtonRole? = nil,
        fill: Color = Theme.Stage.fill,
        isEnabled: Bool = true
    ) -> some View {
        let isAvailable = isEnabled && session.acceptsCommands
        return Button(role: role) {
            Task { await connectivity.send(command) }
        } label: {
            Image(systemName: systemImage)
                .watchRoundControl(fill: fill)
                .opacity(isAvailable ? 1 : Self.disabledOpacity)
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .accessibilityLabel(Text(label))
    }

    /// A command is waiting for the phone: the state on screen is the one from before it.
    private func progress(_ text: String) -> some View {
        HStack(spacing: Theme.Spacing.label) {
            ProgressView()
                .controlSize(.mini)
                .fixedSize()
            Text(text)
                .font(Theme.caption)
                .foregroundStyle(Theme.Stage.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var noticeText: some View {
        if let message {
            Text(message.text)
                .font(Theme.caption2)
                .multilineTextAlignment(.center)
                .foregroundStyle(message.isWarning ? Theme.Stage.warning : Theme.Stage.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private static let disabledOpacity = 0.35
}

// MARK: - Words

private extension WatchRecorderView {
    struct Message: Equatable {
        var text: String
        var isWarning = true
    }

    /// The one line under the controls. Losing the phone comes first, since it
    /// puts everything above it in doubt.
    var message: Message? {
        if session.isOutOfDate {
            return Message(text: NSLocalizedString("watch.out_of_date", comment: "The iPhone stopped answering while recording"))
        }
        switch session.notice {
        case .startQueued:
            return Message(text: NSLocalizedString("watch.start.queued", comment: "Recording starts when the app opens on iPhone"))
        case .saved:
            return Message(
                text: NSLocalizedString("watch.notice.saved", comment: "The iPhone saved the recording"),
                isWarning: false
            )
        case .needsPhone:
            return Message(text: NSLocalizedString("watch.notice.needs_phone", comment: "The recording ended but must be checked on iPhone"))
        case .alreadyEnded:
            return Message(text: NSLocalizedString("watch.notice.already_ended", comment: "The command found no recording"))
        case .refused:
            return Message(text: NSLocalizedString("watch.notice.refused", comment: "The iPhone answered that it could not do it"))
        case .unreachable:
            return Message(text: NSLocalizedString("watch.unreachable", comment: "The iPhone did not answer"))
        case .starting, nil:
            break
        }
        guard session.snapshot.phase == .interrupted else { return nil }
        return Message(text: NSLocalizedString("watch.interrupted.hint", comment: "Why the recording is interrupted and what to do"))
    }

    static func stateKey(_ phase: WatchRecordingSnapshot.Phase) -> LocalizedStringKey {
        switch phase {
        case .recording: "watch.state.recording"
        case .interrupted: "watch.state.interrupted"
        case .paused, .idle: "watch.state.paused"
        }
    }

    static func pendingText(_ command: WatchCommand) -> String {
        switch command {
        case .start: NSLocalizedString("watch.pending.start", comment: "The iPhone was asked to start recording")
        case .pause: NSLocalizedString("watch.pending.pause", comment: "The iPhone was asked to pause")
        case .resume: NSLocalizedString("watch.pending.resume", comment: "The iPhone was asked to resume")
        case .stop: NSLocalizedString("watch.pending.stop", comment: "The iPhone was asked to stop")
        case .highlight, .status: NSLocalizedString("watch.pending.highlight", comment: "The iPhone was asked to mark a highlight")
        }
    }

    private static func highlightCountLabel(_ count: Int) -> String {
        let format = count == 1
            ? NSLocalizedString("watch.highlights.one", comment: "One highlight")
            : NSLocalizedString("watch.highlights.other", comment: "Multiple highlights")
        return String(format: format, count)
    }
}

private extension View {
    /// The round button of the recording controls: a full target that grows a
    /// little on the larger watches.
    func watchRoundControl(fill: Color = Theme.Stage.fill) -> some View {
        foregroundStyle(Theme.Stage.primary)
            .frame(
                minWidth: Theme.Metrics.touchTarget, maxWidth: 52,
                minHeight: Theme.Metrics.touchTarget, maxHeight: 52
            )
            .aspectRatio(1, contentMode: .fit)
            .background(fill, in: Circle())
    }
}

private extension TimeInterval {
    var formattedTimer: String {
        let total = Int(self)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
