//
//  RecordingSurfacePayloadsTests.swift
//  KurnTests
//
//  The wire contract between the recorder and its glanceable surfaces: the
//  Live Activity's content state, the Watch application context, and how a
//  Watch command is decoded and answered. ActivityKit and WCSession cannot be
//  driven from a test, so the controllers that call them only hand these
//  values over; the `KurnWatch` copy of the keys must keep matching them.
//

import Foundation
import Testing
@testable import Kurn

struct RecordingSurfacePayloadsTests {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - Live Activity

    @Test func pausingFreezesTheRunningTime() {
        let running = RecordingActivityAttributes.ContentState(
            isPaused: false, elapsed: 30, referenceDate: now, highlightCount: 1
        )
        let paused = running.togglingPause(at: now.addingTimeInterval(15))
        #expect(paused == RecordingActivityAttributes.ContentState(
            isPaused: true, elapsed: 45, referenceDate: now.addingTimeInterval(15), highlightCount: 1
        ))
    }

    @Test func resumingRestartsTheTimerFromTheFrozenTime() {
        let paused = RecordingActivityAttributes.ContentState(
            isPaused: true, elapsed: 45, referenceDate: now, highlightCount: 0
        )
        let resumed = paused.togglingPause(at: now.addingTimeInterval(600))
        #expect(resumed == RecordingActivityAttributes.ContentState(
            isPaused: false, elapsed: 45, referenceDate: now.addingTimeInterval(600), highlightCount: 0
        ))
    }

    // A reference date in the future (a clock change) must not take time away.
    @Test func pausingNeverRemovesTime() {
        let running = RecordingActivityAttributes.ContentState(
            isPaused: false, elapsed: 30, referenceDate: now, highlightCount: 0
        )
        #expect(running.togglingPause(at: now.addingTimeInterval(-10)).elapsed == 30)
    }

    @Test func onlyAnActiveRecordingReadsAsRunning() {
        let recording = RecordingSurfacePayloads.activityState(for: RecordingSurfaceState(state: .recording, elapsed: 12, highlightCount: 2), now: now)
        #expect(recording == RecordingActivityAttributes.ContentState(
            isPaused: false, elapsed: 12, referenceDate: now, highlightCount: 2
        ))
        #expect(RecordingSurfacePayloads.activityState(for: RecordingSurfaceState(state: .paused), now: now).isPaused)
        #expect(RecordingSurfacePayloads.activityState(for: RecordingSurfaceState(state: .idle), now: now).isPaused)
    }

    @Test func anInterruptionReachesTheLiveActivityUntilItIsToggled() {
        let surface = RecordingSurfaceState(state: .paused, elapsed: 5, isInterrupted: true)
        let interrupted = RecordingSurfacePayloads.activityState(for: surface, now: now)
        #expect(interrupted.isPaused)
        #expect(interrupted.isInterrupted)
        #expect(!interrupted.togglingPause(at: now).isInterrupted)
    }

    // A Live Activity started before an app update is decoded after it.
    @Test func aStateFromAnOlderBuildStillDecodes() throws {
        let older = Data(#"{"isPaused":true,"elapsed":7,"referenceDate":0,"highlightCount":1}"#.utf8)
        let state = try JSONDecoder().decode(RecordingActivityAttributes.ContentState.self, from: older)
        #expect(state.isPaused)
        #expect(state.elapsed == 7)
        #expect(state.highlightCount == 1)
        #expect(!state.isInterrupted)
        let interrupted = RecordingActivityAttributes.ContentState(
            isPaused: true, elapsed: 7, referenceDate: now, highlightCount: 1, isInterrupted: true
        )
        let copy = try JSONDecoder().decode(
            RecordingActivityAttributes.ContentState.self,
            from: JSONEncoder().encode(interrupted)
        )
        #expect(copy == interrupted)
    }

    // MARK: - Watch context

    @Test func recorderStatesMapToTheWatchVocabulary() {
        #expect(RecordingSurfacePayloads.watchState(.idle) == WatchSessionState.idle)
        #expect(RecordingSurfacePayloads.watchState(.recording) == WatchSessionState.recording)
        #expect(RecordingSurfacePayloads.watchState(.paused) == WatchSessionState.paused)
    }

    @Test func contextCarriesEveryKeyTheWatchReads() {
        let context = RecordingSurfacePayloads.watchContext(
            for: RecordingSurfaceState(state: .paused, elapsed: 42, highlightCount: 3, isInterrupted: true),
            meetingTitle: "Recording",
            now: now
        )
        #expect(context.count == 7)
        #expect(context[WatchSessionKey.isInterrupted] as? Bool == true)
        #expect(context[WatchSessionKey.state] as? String == WatchSessionState.paused)
        #expect(context[WatchSessionKey.meetingTitle] as? String == "Recording")
        #expect(context[WatchSessionKey.accumulatedElapsed] as? TimeInterval == 42)
        #expect(context[WatchSessionKey.referenceDate] as? Date == now)
        #expect(context[WatchSessionKey.isAvailable] as? Bool == true)
        #expect(context[WatchSessionKey.highlightCount] as? Int == 3)
    }

    @Test func endedContextClearsEverything() {
        let context = RecordingSurfacePayloads.endedWatchContext(now: now)
        #expect(context[WatchSessionKey.state] as? String == WatchSessionState.idle)
        #expect(context[WatchSessionKey.meetingTitle] as? String == "")
        #expect(context[WatchSessionKey.accumulatedElapsed] as? TimeInterval == 0)
        #expect(context[WatchSessionKey.referenceDate] as? Date == now)
        #expect(context[WatchSessionKey.isAvailable] as? Bool == false)
        #expect(context[WatchSessionKey.highlightCount] as? Int == 0)
    }

    // MARK: - Watch commands

    @Test func decodesEveryKnownCommandWithItsID() {
        for command in [WatchCommand.start, .pause, .resume, .stop, .highlight, .status] {
            let decoded = RecordingSurfacePayloads.decodeCommand([
                WatchSessionKey.command: command.rawValue,
                WatchSessionKey.commandID: "id-1"
            ])
            #expect(decoded == RecordingSurfacePayloads.DecodedCommand(command: command, commandID: "id-1"))
        }
    }

    @Test func missingCommandIDGetsAFreshOne() {
        let decoded = RecordingSurfacePayloads.decodeCommand(
            [WatchSessionKey.command: WatchCommand.stop.rawValue],
            freshID: { "fresh" }
        )
        #expect(decoded == RecordingSurfacePayloads.DecodedCommand(command: .stop, commandID: "fresh"))
        let defaultID = RecordingSurfacePayloads.decodeCommand([WatchSessionKey.command: "pause"])?.commandID
        #expect(defaultID.flatMap(UUID.init(uuidString:)) != nil)
    }

    @Test func unknownOrMalformedCommandsAreRejected() {
        #expect(RecordingSurfacePayloads.decodeCommand([:]) == nil)
        #expect(RecordingSurfacePayloads.decodeCommand([WatchSessionKey.command: "rewind"]) == nil)
        #expect(RecordingSurfacePayloads.decodeCommand([WatchSessionKey.command: 7]) == nil)
    }

    @Test func unknownCommandReplyIsAReceivedFailure() {
        let reply = RecordingSurfacePayloads.unknownCommandReply()
        #expect(reply[WatchSessionKey.ok] as? Bool == false)
        #expect(reply[WatchSessionKey.error] as? String == WatchSessionReplyError.unknownCommand)
        #expect(reply[WatchSessionKey.ackPhase] as? String == WatchAckPhase.received.rawValue)
    }

    @Test func handledReplyCarriesOnlySuccessAndPhase() {
        let reply = RecordingSurfacePayloads.commandReply(handled: true, phase: .finalized)
        #expect(reply.count == 2)
        #expect(reply[WatchSessionKey.ok] as? Bool == true)
        #expect(reply[WatchSessionKey.ackPhase] as? String == WatchAckPhase.finalized.rawValue)
    }

    @Test func aReplyCarriesTheStateBesideTheAnswer() {
        let reply = RecordingSurfacePayloads.reply(
            RecordingSurfacePayloads.commandReply(handled: true, phase: .stateChanged),
            carrying: RecordingSurfacePayloads.watchContext(
                for: RecordingSurfaceState(state: .paused, elapsed: 9), meetingTitle: "Recording", now: now
            )
        )
        #expect(reply[WatchSessionKey.ok] as? Bool == true)
        #expect(reply[WatchSessionKey.ackPhase] as? String == WatchAckPhase.stateChanged.rawValue)
        #expect(WatchRecordingSnapshot(reply) == WatchRecordingSnapshot(
            phase: .paused, meetingTitle: "Recording", referenceDate: now, accumulatedElapsed: 9
        ))
    }

    @Test func unhandledReplyReportsNoActiveRecording() {
        let reply = RecordingSurfacePayloads.commandReply(handled: false, phase: .received)
        #expect(reply[WatchSessionKey.ok] as? Bool == false)
        #expect(reply[WatchSessionKey.error] as? String == WatchSessionReplyError.noActiveRecording)
        #expect(reply[WatchSessionKey.ackPhase] as? String == WatchAckPhase.received.rawValue)
    }
}
