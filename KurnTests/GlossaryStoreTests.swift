//
//  GlossaryStoreTests.swift
//  KurnTests
//
//  The glossary on disk and its way into a transcription. Every test works in
//  a directory of its own.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct GlossaryStoreTests {
    private let file = GlossaryFile(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("glossary-\(UUID().uuidString)", isDirectory: true))

    @Test func termsAreSortedReplacedByIDAndSurviveARelaunch() throws {
        let store = GlossaryStore(file: file)
        #expect(store.glossary.isEmpty)
        try store.save(GlossaryTerm(term: "OKR"))
        var kurn = GlossaryTerm(term: "Kurn", variants: ["Curn"])
        try store.save(kurn)
        kurn.variants.append("Kern")
        try store.save(kurn)
        #expect(store.glossary.terms.map(\.term) == ["Kurn", "OKR"])
        #expect(GlossaryStore(file: file).glossary == store.glossary)

        try store.remove(id: kurn.id)
        #expect(GlossaryStore(file: file).glossary.terms.map(\.term) == ["OKR"])
    }

    @Test func removeAllDeletesTheFile() throws {
        let store = GlossaryStore(file: file)
        try store.save(GlossaryTerm(term: "OKR"))
        try store.removeAll()
        #expect(store.glossary.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.directory.path))
        try store.removeAll()
    }

    /// A list that could not be read is never replaced by the next save.
    @Test func anUnreadableFileIsKeptUntilItCanBeRead() throws {
        try FileManager.default.createDirectory(at: file.directory, withIntermediateDirectories: true)
        let broken = Data("not json".utf8)
        try broken.write(to: file.url)
        let store = GlossaryStore(file: file)
        #expect(store.glossary.isEmpty)
        #expect(throws: AppError.self) { try store.save(GlossaryTerm(term: "OKR")) }
        #expect(try Data(contentsOf: file.url) == broken)

        try file.save([GlossaryTerm(term: "Kurn")])
        store.loadIfNeeded()
        #expect(store.glossary.terms.map(\.term) == ["Kurn"])
    }

    @Test func aFailedSaveLeavesTheListAsItWas() throws {
        // A file where the directory should be makes every write fail.
        try Data().write(to: file.directory)
        let store = GlossaryStore(file: file)
        #expect(throws: AppError.self) { try store.save(GlossaryTerm(term: "OKR")) }
        #expect(store.glossary.isEmpty)
    }

    @Test func aPipelineConfigurationCarriesTheGlossaryOfThatMoment() throws {
        let defaults = try #require(UserDefaults(suiteName: "glossary-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults, glossary: GlossaryStore(file: file))
        let before = settings.pipelineConfiguration
        try settings.glossary.save(GlossaryTerm(term: "Kurn", variants: ["Curn"]))
        #expect(before.glossary.isEmpty)
        #expect(settings.pipelineConfiguration.glossary == settings.glossary.glossary)
    }

    /// Without the AI pass the forms are still replaced, and the stage that did
    /// not run still says so.
    @Test func replacesWithCorrectionOff() async throws {
        var config = PipelineConfiguration()
        config.glossary = TranscriptGlossary(terms: [GlossaryTerm(term: "Kurn", variants: ["Curn"])])
        let segment = TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 1, text: "open curn")
        let step = try await TranscriptionService().correctIfRequested(
            segments: [segment], language: .english, config: config, onPhase: { _ in }
        )
        #expect(step.segments.map(\.text) == ["open Kurn"])
        #expect(step.segments.map(\.id) == [segment.id])
        #expect(step.stage.outcome == .skipped)
    }

    /// The AI pass may respell a word (the fake one writes in capitals); the list has the last say.
    @Test func theGlossaryHasTheLastSayOverTheCorrection() async throws {
        var config = PipelineConfiguration()
        config.correction = .llm
        config.correctionConsented = true
        config.glossary = TranscriptGlossary(terms: [GlossaryTerm(term: "Kurn", variants: ["Curn", "KURN"])])
        let service = TranscriptionService(engines: FakeEngines(regions: []).catalog)
        let step = try await service.correctIfRequested(
            segments: [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 1, text: "open curn")],
            language: .english, config: config, onPhase: { _ in }
        )
        #expect(step.segments.map(\.text) == ["OPEN Kurn"])
        #expect(step.stage.outcome == .succeeded)
    }
}
