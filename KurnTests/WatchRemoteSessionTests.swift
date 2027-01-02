//
//  WatchRemoteSessionTests.swift
//  KurnTests
//
//  What the Watch shows after each answer, or the lack of one. `KurnWatch`
//  compiles the same file, and its WCSession calls cannot run in a test.
//

import Foundation
import Testing
@testable import Kurn

struct WatchRemoteSessionTests {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func snapshot(_ phase: WatchRecordingSnapshot.Phase) -> WatchRecordingSnapshot {
        WatchRecordingSnapshot(phase: phase, meetingTitle: "Recording", referenceDate: now, accumulatedElapsed: 30)
    }

    private func live(_ phase: WatchRecordingSnapshot.Phase = .recording) -> WatchRemoteSession {
        var session = WatchRemoteSession()
        session.receive(snapshot(phase))
        return session
    }

    private func begin(_ command: WatchCommand, on session: inout WatchRemoteSession, expecting accepted: Bool = true) {
        // Outside `#expect`, whose expansion cannot call a mutating method.
        let began = session.begin(command)
        #expect(began == accepted)
    }

    private func send(_ command: WatchCommand, to session: inout WatchRemoteSession, outcome: WatchCommandOutcome) {
        begin(command, on: &session)
        session.finish(command, outcome: outcome, sentAt: session.revision)
    }

    // MARK: - Reading the phone's state

    @Test func readsEveryPhase() {
        func phase(_ state: String, interrupted: Bool? = nil) -> WatchRecordingSnapshot.Phase? {
            var values: [String: Any] = [WatchSessionKey.state: state]
            values[WatchSessionKey.isInterrupted] = interrupted
            return WatchRecordingSnapshot(values)?.phase
        }
        #expect(phase(WatchSessionState.recording) == .recording)
        #expect(phase(WatchSessionState.paused) == .paused)
        #expect(phase(WatchSessionState.paused, interrupted: false) == .paused)
        #expect(phase(WatchSessionState.paused, interrupted: true) == .interrupted)
        #expect(phase(WatchSessionState.idle) == .idle)
        #expect(WatchRecordingSnapshot([:]) == nil)
        #expect(snapshot(.recording).timerOrigin == now.addingTimeInterval(-30))
    }

    @Test func readsAnOutcomeFromAReply() {
        let accepted = WatchCommandOutcome(reply: [WatchSessionKey.ok: true, WatchSessionKey.ackPhase: "finalized"])
        #expect(accepted == .accepted(phase: .finalized, snapshot: nil))
        let refused = WatchCommandOutcome(reply: [WatchSessionKey.ok: false, WatchSessionKey.error: "not_applied"])
        #expect(refused == .refused(error: WatchSessionReplyError.notApplied, snapshot: nil))
        #expect(WatchCommandOutcome(reply: [:]) == .refused(error: nil, snapshot: nil))
        #expect(WatchCommandOutcome.unreachable.snapshot == nil)
    }

    // MARK: - Commands

    @Test func aSecondTapWaitsForTheFirstAnswer() {
        var session = live()
        begin(.pause, on: &session)
        #expect(!session.acceptsCommands)
        begin(.stop, on: &session, expecting: false)
        #expect(session.pending == .pause)
        // Nothing is shown as done before the phone says so.
        #expect(session.snapshot.phase == .recording)
    }

    @Test func theAnswerConfirmsTheNewState() {
        var session = live()
        send(.pause, to: &session, outcome: .accepted(phase: .stateChanged, snapshot: snapshot(.paused)))
        #expect(session.snapshot.phase == .paused)
        #expect(session.acceptsCommands)
        #expect(session.notice == nil)
    }

    @Test func aStateThatArrivedMeanwhileWinsOverTheAnswer() {
        var session = live()
        begin(.pause, on: &session)
        let sentAt = session.revision
        session.receive(snapshot(.interrupted))
        session.finish(.pause, outcome: .accepted(phase: .stateChanged, snapshot: snapshot(.paused)), sentAt: sentAt)
        #expect(session.snapshot.phase == .interrupted)
    }

    @Test func noAnswerPutsTheStateInDoubt() {
        var session = live()
        send(.stop, to: &session, outcome: .unreachable)
        #expect(session.isOutOfDate)
        #expect(session.notice == .unreachable)
        #expect(session.snapshot.phase == .recording)

        session.receive(snapshot(.recording))
        #expect(!session.isOutOfDate)
        #expect(session.notice == nil)
    }

    @Test func aLostAnswerIsNoDoubtWhenTheStateArrived() {
        var session = live()
        begin(.pause, on: &session)
        let sentAt = session.revision
        session.receive(snapshot(.paused))
        session.finish(.pause, outcome: .unreachable, sentAt: sentAt)
        #expect(!session.isOutOfDate)
        #expect(session.notice == nil)
    }

    @Test func aRefusalIsNotALostConnection() {
        var session = live(.interrupted)
        send(.resume, to: &session, outcome: .refused(error: WatchSessionReplyError.notApplied, snapshot: snapshot(.interrupted)))
        #expect(session.notice == .refused)
        #expect(!session.isOutOfDate)
        #expect(session.snapshot.phase == .interrupted)
    }

    @Test func stoppingSaysWhatHappenedToTheFile() {
        for (phase, notice) in [(WatchAckPhase.finalized, WatchRemoteSession.Notice.saved), (.stateChanged, .needsPhone)] {
            var session = live()
            send(.stop, to: &session, outcome: .accepted(phase: phase, snapshot: .idle))
            #expect(session.snapshot.phase == .idle)
            #expect(session.notice == notice)
            // The context that follows repeats the state and keeps the notice.
            session.receive(.idle)
            #expect(session.notice == notice)
        }
    }

    @Test func aCommandForARecordingThatEndedSaysSo() {
        var session = live()
        let outcome = WatchCommandOutcome.refused(error: WatchSessionReplyError.noActiveRecording, snapshot: .idle)
        send(.pause, to: &session, outcome: outcome)
        #expect(session.notice == .alreadyEnded)
        #expect(session.snapshot.phase == .idle)
        send(.start, to: &session, outcome: outcome)
        #expect(session.notice == .refused)
    }

    // MARK: - Starting

    @Test func startingWaitsForTheFirstState() {
        var session = WatchRemoteSession()
        send(.start, to: &session, outcome: .accepted(phase: .stateChanged, snapshot: .idle))
        #expect(session.notice == .starting)
        #expect(!session.acceptsCommands)

        var stuck = session
        session.receive(snapshot(.recording))
        #expect(session.notice == nil)
        #expect(session.acceptsCommands)
        session.startDidNotBegin()
        #expect(session.notice == nil)

        stuck.startDidNotBegin()
        #expect(stuck.notice == .startQueued)
        #expect(stuck.acceptsCommands)
    }

    @Test func theRequestToOpenThePhoneDoesNotOutliveTheRecording() {
        var session = WatchRemoteSession()
        send(.start, to: &session, outcome: .accepted(phase: .queued, snapshot: .idle))
        #expect(session.notice == .startQueued)
        session.receive(snapshot(.recording))
        session.receive(.idle)
        #expect(session.notice == nil)
    }

    @Test func startingWhileRecordingJustShowsIt() {
        var session = WatchRemoteSession()
        let busy = WatchCommandOutcome.refused(error: WatchSessionReplyError.recordingAlreadyActive, snapshot: snapshot(.recording))
        send(.start, to: &session, outcome: busy)
        #expect(session.notice == nil)
        #expect(session.snapshot.phase == .recording)

        var raced = WatchRemoteSession()
        send(.start, to: &raced, outcome: .accepted(phase: .stateChanged, snapshot: snapshot(.recording)))
        #expect(raced.notice == nil)
    }

    // MARK: - Checks while on screen

    @Test func aFailedCheckPutsTheStateInDoubtAndAnAnsweredOneRestoresIt() {
        var session = live()
        session.finishCheck(.unreachable, sentAt: session.revision)
        #expect(session.isOutOfDate)
        #expect(session.notice == nil)
        // A phone build that does not know the query still proves it is there.
        session.finishCheck(.refused(error: WatchSessionReplyError.unknownCommand, snapshot: nil), sentAt: session.revision)
        #expect(!session.isOutOfDate)
        #expect(session.notice == nil)
    }

    /// The app was ended on the phone: the check is what ends the recording here.
    @Test func aCheckFindsARecordingThatIsGone() {
        var session = live()
        session.finishCheck(.accepted(phase: .received, snapshot: .idle), sentAt: session.revision)
        #expect(session.snapshot.phase == .idle)
    }

    @Test func aCheckThatCrossedACommandIsIgnored() {
        var session = live()
        let sentAt = session.revision
        begin(.pause, on: &session)
        session.finishCheck(.accepted(phase: .received, snapshot: snapshot(.recording)), sentAt: sentAt)
        #expect(session.revision == sentAt)
        session.finish(.pause, outcome: .accepted(phase: .stateChanged, snapshot: snapshot(.paused)), sentAt: sentAt)
        #expect(session.snapshot.phase == .paused)
    }

    @Test func anIdleRemoteIsNeverOutOfDate() {
        var session = WatchRemoteSession()
        session.finishCheck(.unreachable, sentAt: session.revision)
        #expect(!session.isOutOfDate)
    }
}
