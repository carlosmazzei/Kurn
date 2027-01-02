//
//  GlossaryShortcutTests.swift
//  KurnTests
//
//  Correcting a meeting that is already transcribed with one glossary entry.
//

import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

@MainActor
struct GlossaryShortcutTests {
    private struct FixedEmbedder: TextEmbedding {
        let modelIdentifier = "stub-v1"
        func embed(_ texts: [String]) async throws -> [[Float]] { texts.map { _ in [1, 0, 0] } }
    }

    private let term = GlossaryTerm(term: "Kurn", variants: ["Curn"])

    private func texts(_ meeting: Meeting) -> [String] {
        meeting.recordings.flatMap { $0.transcript?.segments ?? [] }.map(\.text)
    }

    @Test func onlyTheMisheardWordChangesAndItIsSaved() throws {
        let container = TestModelContainer.make()
        let context = ModelContext(container)
        let meeting = MeetingFixtures.transcribed("Planning", lines: ["open curn now", "the currency"], in: context)
        let before = try #require(meeting.recordings.first?.transcript?.segments)

        #expect(try MeetingLibrary(context: context).applyGlossary(term, to: meeting.recordings.compactMap(\.transcript)) == 1)

        #expect(texts(meeting) == ["open Kurn now", "the currency"])
        #expect(meeting.recordings.first?.transcript?.segments.map(\.id) == before.map(\.id))
        let stored = try ModelContext(container).fetch(FetchDescriptor<Transcript>())
        #expect(stored.first?.segments.first?.text == "open Kurn now")
    }

    @Test func aFailedSavePutsTheTranscriptBack() {
        let context = ModelContext(TestModelContainer.make())
        let meeting = MeetingFixtures.transcribed("Planning", lines: ["open curn now"], in: context)
        let library = MeetingLibrary(context: context, persist: { _ in .persistenceFailed("disk full") })

        #expect(throws: AppError.self) { try library.applyGlossary(term, to: meeting.recordings.compactMap(\.transcript)) }
        #expect(texts(meeting) == ["open curn now"])
    }

    @Test func nothingIsSavedWhenNoLineHoldsTheForm() throws {
        let context = ModelContext(TestModelContainer.make())
        let meeting = MeetingFixtures.transcribed("Planning", in: context)
        var saves = 0
        let library = MeetingLibrary(context: context, persist: { _ in saves += 1; return nil })

        #expect(try library.applyGlossary(term, to: meeting.recordings.compactMap(\.transcript)) == 0)
        #expect(saves == 0)
    }

    @Test func theSearchPassagesFollowTheCorrection() async throws {
        let context = ModelContext(TestModelContainer.make())
        let settings = MeetingFixtures.isolatedSettings()
        settings.semanticSearchEnabled = true
        let index = SemanticIndexCoordinator(
            modelContext: context, appSettings: settings, indexService: SemanticIndexService(embedder: FixedEmbedder())
        )
        let coordinator = TranscriptionCoordinator(
            modelContext: context, appSettings: settings, semanticIndexCoordinator: index
        )
        let meeting = MeetingFixtures.transcribed("Planning", lines: ["open curn now"], in: context)

        try await coordinator.applyGlossary(term, to: meeting)?.value
        #expect(meeting.semanticChunks.first?.text.contains("Kurn") == true)

        settings.semanticSearchEnabled = false
        let second = MeetingFixtures.transcribed("Review", lines: ["open curn now"], in: context)
        #expect(try coordinator.applyGlossary(term, to: second) == nil)
        #expect(texts(second) == ["open Kurn now"])
    }

    @Test func aTranscriptBeingCorrectedIsLeftToThatRun() throws {
        let context = ModelContext(TestModelContainer.make())
        let coordinator = TranscriptionCoordinator(modelContext: context)
        let meeting = MeetingFixtures.transcribed("Planning", lines: ["open curn now"], in: context)
        let recording = try #require(meeting.recordings.first)

        coordinator.correctionRetryIDs.insert(recording.id)
        try coordinator.applyGlossary(term, to: meeting)
        #expect(texts(meeting) == ["open curn now"])
    }
}
