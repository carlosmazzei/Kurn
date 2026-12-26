//
//  ViewModelExtractionTests.swift
//  KurnTests
//
//  The pieces split out of `RecorderViewModel` and `MeetingChatViewModel` to keep them
//  under SwiftLint's file length: the recorder's title rules (`RecordingTitle`), a
//  finalized capture taken into its `Recording`, a chat turn taking over a dropped reply
//  or a live trace, and listing saved conversations (`ChatConversationLibrary`).
//

import AgentHarness
import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

@MainActor
struct ViewModelExtractionTests {

    // MARK: - RecordingTitle

    @Test func aGeneratedTitleReadsEmptyAndShowsTheProvisionalOne() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let meeting = Meeting(title: Meeting.generatedTitle(for: start), createdAt: start)
        let provisional = RecordingTitle.provisional(startedAt: start)

        #expect(RecordingTitle.editable(of: meeting).isEmpty)
        #expect(RecordingTitle.shown(for: meeting) == provisional)
        #expect(provisional.contains(start.formatted(date: .omitted, time: .shortened)))
    }

    @Test func aTypedTitleIsShownAndABlankOneRestoresThePlaceholder() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let meeting = Meeting(title: Meeting.generatedTitle(for: start), createdAt: start)

        RecordingTitle.setEditable("Budget review", on: meeting)
        #expect(meeting.title == "Budget review")
        #expect(RecordingTitle.editable(of: meeting) == "Budget review")
        #expect(RecordingTitle.shown(for: meeting) == "Budget review")

        RecordingTitle.setEditable("   ", on: meeting)
        #expect(meeting.title == Meeting.generatedTitle(for: start))
        #expect(meeting.isDefaultTitle)
    }

    // MARK: - Recording.applyFinalized

    @Test func aFinalizedCaptureIsReadyWithItsMeasurementsAndPhotos() throws {
        let context = ModelContext(TestModelContainer.make())
        let recording = Recording(fileName: "\(UUID().uuidString).m4a", duration: 0)
        context.insert(recording)
        let photo = CapturedPhotoRecord(id: UUID(), fileName: "\(UUID().uuidString).jpg", capturedAt: 4,
                                        createdAt: Date())
        let result = AudioRecordingResult(fileName: recording.fileName, duration: 12,
                                          highlights: [Highlight(timestamp: 3)], photos: [photo], captureFailure: nil)

        recording.applyFinalized(FinalizedRecordingFile(duration: 12.5, fileSize: 2_048), result: result,
                                 recoveryReason: nil, in: context)

        #expect(recording.duration == 12.5)
        #expect(recording.fileSize == 2_048)
        #expect(recording.highlights.map(\.timestamp) == [3])
        #expect(recording.captureState == .ready)
        #expect(recording.captureRecoveryReason == nil)
        let photos = try context.fetch(FetchDescriptor<MeetingPhoto>())
        #expect(photos.map(\.id) == [photo.id])
        #expect(photos.first?.recording?.id == recording.id)
    }

    @Test func aFinalizedCaptureWithAReasonNeedsRecoveryAndKeepsItsHighlights() {
        let context = ModelContext(TestModelContainer.make())
        let recording = Recording(fileName: "\(UUID().uuidString).m4a", duration: 0)
        recording.highlights = [Highlight(timestamp: 1)]
        context.insert(recording)

        recording.applyFinalized(FinalizedRecordingFile(duration: 3, fileSize: 10), result: nil,
                                 recoveryReason: .interruptedBeforeStart, in: context)

        #expect(recording.captureState == .recoveryNeeded)
        #expect(recording.captureRecoveryReason == .interruptedBeforeStart)
        #expect(recording.highlights.map(\.timestamp) == [1])
    }

    // MARK: - Chat turns

    @Test func aQuestionAbsorbsTheTraceOfAReplyThatWasDropped() {
        var question = MeetingChatViewModel.Turn(role: .user, text: "What changed?")
        let reply = MeetingChatViewModel.Turn(role: .assistant, text: "partial",
                                              usage: TokenUsage(promptTokens: 10, completionTokens: 2),
                                              costUSD: 0.01, steps: [AgentRunStep(kind: .turn, status: .finished)])

        question.absorb(reply: reply)

        #expect(question.text == "What changed?")
        #expect(question.steps == reply.steps)
        #expect(question.usage?.promptTokens == 10)
        #expect(question.costUSD == 0.01)
    }

    @Test func aLiveReplyShowsItsTraceAndHasNoUsageBeforeAnyIsReported() {
        var reply = MeetingChatViewModel.Turn(role: .assistant, text: "")
        var trace = AgentRunTrace()
        trace.apply(.turnStarted(index: 0))

        reply.show(trace, provider: .openAI, model: "unpriced-model")
        #expect(reply.steps.count == 1)
        #expect(reply.usage == nil)
        #expect(reply.costUSD == nil)

        trace.apply(.usage(AgentUsage(inputTokens: 120, outputTokens: 30)))
        reply.show(trace, provider: .openAI, model: "unpriced-model")
        #expect(reply.usage?.promptTokens == 120)
        #expect(reply.usage?.completionTokens == 30)
    }

    // MARK: - ChatConversationLibrary

    @Test func savedConversationsAreListedPerScopeNewestFirst() throws {
        let context = ModelContext(TestModelContainer.make())
        let meeting = Meeting(title: "Planning")
        context.insert(meeting)
        let older = ChatSession(meeting: meeting, title: "Older")
        older.updatedAt = Date(timeIntervalSince1970: 100)
        let newer = ChatSession(meeting: meeting, title: "Newer")
        newer.updatedAt = Date(timeIntervalSince1970: 200)
        let library = ChatSession(meeting: nil, title: "Library")
        for session in [older, newer, library] { context.insert(session) }
        try context.save()

        let forMeeting = ChatConversationLibrary.sessions(in: context, meetingID: meeting.id).map(\.title)
        let forLibrary = ChatConversationLibrary.sessions(in: context, meetingID: nil).map(\.title)
        #expect(forMeeting == ["Newer", "Older"])
        #expect(forLibrary == ["Library"])
    }

    @Test func aNewConversationIsInsertedUnderItsIDAndTitledFromItsQuestion() throws {
        let context = ModelContext(TestModelContainer.make())
        let id = UUID()

        let session = ChatConversationLibrary.newSession(id: id, meeting: nil,
                                                         firstQuestion: "What did we decide?", in: context)
        try context.save()

        #expect(session.id == id)
        #expect(session.title == ChatSession.title(from: "What did we decide?"))
        let stored = try context.fetch(FetchDescriptor<ChatSession>())
        #expect(stored.map(\.id) == [id])
    }
}
