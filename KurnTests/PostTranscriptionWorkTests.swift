//
//  PostTranscriptionWorkTests.swift
//  KurnTests
//
//  The enrichment that follows a saved transcript (`PostTranscriptionWork`):
//  which steps run, the per-recording report they leave, its one-time
//  announcement, and cancelling a meeting's stale work. Coordinators are left
//  out (nil) and the title step is a closure, so nothing here needs a model.
//

import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

@MainActor
struct PostTranscriptionWorkTests {

    /// What the title closure saw, shared with the test across the task.
    @MainActor
    private final class TitleProbe {
        var calls = 0
        var started = false
        var released = false
    }

    private static func work(usable: Bool = true) -> PostTranscriptionWork {
        PostTranscriptionWork(semanticIndex: nil, wiki: nil, knowledge: nil, isProviderUsable: { _ in usable })
    }

    @Test func aGeneratedTitleIsReportedDoneAndLeavesNoLine() async throws {
        let context = ModelContext(TestModelContainer.make())
        let meeting = MeetingFixtures.transcribed("Planning", in: context)
        let recording = try #require(meeting.recordings.first)
        let work = Self.work()
        let probe = TitleProbe()

        let task = work.start(for: recording, settings: MeetingFixtures.isolatedSettings()) { meeting, _ in
            probe.calls += 1
            meeting.aiTitle = "Launch plan"
        }
        await task?.value

        #expect(probe.calls == 1)
        #expect(work.phase(for: recording.id) == nil)
        #expect(work.report(for: recording.id) == nil)
        #expect(work.claimAnnouncement(for: recording.id) == nil)
    }

    @Test func aMissingTitleIsAFailureAnnouncedOnceUntilSeen() async throws {
        let context = ModelContext(TestModelContainer.make())
        let meeting = MeetingFixtures.transcribed("Planning", in: context)
        let recording = try #require(meeting.recordings.first)
        let work = Self.work()

        await work.start(for: recording, settings: MeetingFixtures.isolatedSettings()) { _, _ in }?.value

        let report = try #require(work.report(for: recording.id))
        #expect(report.failures.map(\.code) == ["title_not_generated"])
        let announced = try #require(work.claimAnnouncement(for: recording.id))
        #expect(announced.operation == PostTranscriptionWork.operationName)
        #expect(work.claimAnnouncement(for: recording.id) == nil)

        work.markSeen(for: recording.id)
        #expect(work.report(for: recording.id) == nil)
    }

    @Test func nothingRunsWithoutAUsableProviderOrWithATitle() async throws {
        let context = ModelContext(TestModelContainer.make())
        let meeting = MeetingFixtures.transcribed("Planning", in: context)
        let recording = try #require(meeting.recordings.first)
        let settings = MeetingFixtures.isolatedSettings()
        let probe = TitleProbe()

        await Self.work(usable: false).start(for: recording, settings: settings) { _, _ in probe.calls += 1 }?.value
        meeting.aiTitle = "Already named"
        await Self.work().start(for: recording, settings: settings) { _, _ in probe.calls += 1 }?.value

        #expect(probe.calls == 0)
    }

    @Test func aRecordingWithoutAMeetingStartsNothing() {
        let recording = Recording(fileName: "orphan.m4a", duration: 1)
        let task = Self.work().start(for: recording, settings: MeetingFixtures.isolatedSettings()) { _, _ in }
        #expect(task == nil)
    }

    @Test func cancellingTheMeetingClearsItsRunningWork() async throws {
        let context = ModelContext(TestModelContainer.make())
        let meeting = MeetingFixtures.transcribed("Planning", in: context)
        let recording = try #require(meeting.recordings.first)
        let work = Self.work()
        let probe = TitleProbe()

        let task = work.start(for: recording, settings: MeetingFixtures.isolatedSettings()) { _, _ in
            probe.started = true
            while !probe.released { await Task.yield() }
        }
        while !probe.started { await Task.yield() }
        #expect(work.phase(for: recording.id) == .generatingTitle)
        #expect(work.report(for: recording.id)?.isRunning == true)

        work.cancel(meetingID: UUID())
        #expect(work.phase(for: recording.id) == .generatingTitle)
        work.cancel(meetingID: nil)
        work.cancel(meetingID: meeting.id)
        #expect(work.phase(for: recording.id) == nil)
        #expect(work.report(for: recording.id) == nil)

        probe.released = true
        await task?.value
        #expect(work.report(for: recording.id)?.failures.isEmpty ?? true)
    }

    @Test func theDecisionsFollowTheSettingsAndTheProvider() throws {
        let context = ModelContext(TestModelContainer.make())
        let meeting = MeetingFixtures.transcribed("Planning", in: context)
        let settings = MeetingFixtures.isolatedSettings()

        let titleWhenUsable = PostTranscriptionWork.shouldGenerateTitle(for: meeting, settings: settings, isUsable: { _ in true })
        let titleWhenUnusable = PostTranscriptionWork.shouldGenerateTitle(for: meeting, settings: settings, isUsable: { _ in false })
        let wikiWhenOff = PostTranscriptionWork.shouldGenerateWiki(settings: settings, isUsable: { _ in true })
        settings.wikiEnabled = true
        let wikiWhenOn = PostTranscriptionWork.shouldGenerateWiki(settings: settings, isUsable: { _ in true })
        let wikiWhenUnusable = PostTranscriptionWork.shouldGenerateWiki(settings: settings, isUsable: { _ in false })

        #expect(titleWhenUsable)
        #expect(!titleWhenUnusable)
        #expect(!wikiWhenOff)
        #expect(wikiWhenOn)
        #expect(!wikiWhenUnusable)
    }
}
