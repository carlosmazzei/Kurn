//
//  PinnedModelTests.swift
//  KurnTests
//
//  A downloaded model is opened only when every file is the pinned one, and a
//  wrong file takes its whole model with it. Nothing here uses the network.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

struct PinnedModelTests {
    /// SHA-256 of "abc" and of the empty input, from FIPS 180-2.
    private static let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    private static let empty = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

    private let model = PinnedModel(
        repository: "example/model",
        revision: "main",
        files: ["A.mlmodelc/model.mil": abc, "A.mlmodelc/weights/weight.bin": empty, "vocab.json": abc]
    )

    private final class Calls: @unchecked Sendable {
        var loaded = false
    }

    private func write(_ contents: [String: String]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pinned-\(UUID().uuidString)", isDirectory: true)
        for (path, text) in contents {
            let url = directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        return directory
    }

    @Test func aModelWhoseFilesAllMatchIsLoaded() async throws {
        let directory = try write(["A.mlmodelc/model.mil": "abc", "A.mlmodelc/weights/weight.bin": "", "vocab.json": "abc"])
        let calls = Calls()
        try await model.install(in: directory, download: {}, load: { calls.loaded = true })
        #expect(calls.loaded)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("vocab.json").path))
    }

    @Test func aChangedFileRemovesItsModelAndNothingIsLoaded() async throws {
        let directory = try write(["A.mlmodelc/model.mil": "abd", "A.mlmodelc/weights/weight.bin": "", "vocab.json": "abc"])
        let calls = Calls()
        await #expect(throws: AppError.self) {
            try await model.install(in: directory, download: {}, load: { calls.loaded = true })
        }
        #expect(!calls.loaded)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("A.mlmodelc").path))
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("vocab.json").path))
    }

    @Test func aMissingFileCounts() throws {
        let directory = try write(["A.mlmodelc/model.mil": "abc", "vocab.json": "abc"])
        #expect(try model.mismatches(in: directory) == ["A.mlmodelc/weights/weight.bin"])
    }

    @Test func aFailedDownloadIsReportedAsItself() async throws {
        let directory = try write([:])
        let calls = Calls()
        await #expect(throws: URLError.self) {
            try await model.install(in: directory, download: { throw URLError(.timedOut) }, load: { calls.loaded = true })
        }
        #expect(!calls.loaded)
    }

    @Test(arguments: [PinnedModel.pyannote, .parakeetV3])
    func theCatalogPinsACommitAndRealDigests(model: PinnedModel) {
        let hex = Set("0123456789abcdef")
        #expect(model.revision.count == 40 && model.revision.allSatisfy(hex.contains))
        #expect(!model.files.isEmpty)
        for digest in model.files.values {
            #expect(digest.count == 64 && digest.allSatisfy(hex.contains))
        }
    }

    #if canImport(FluidAudio)
    /// A FluidAudio update that asks for another revision or other files needs
    /// `Tools/pin_fluidaudio_models.py` run again; otherwise every download
    /// would be refused.
    @Test func theCatalogCoversWhatTheRuntimeLoads() {
        let diarizer = FluidAudioDiarizationModelRuntime.pyannoteCacheManifest
        #expect(PinnedModel.pyannote.revision == diarizer.expectedRevision)
        let parakeet = FluidAudioASRModelRuntime.installation(for: .parakeetV3)
        for (pinned, names) in [
            (PinnedModel.pyannote, diarizer.compiledModels + [diarizer.parametersFile]),
            (PinnedModel.parakeetV3, parakeet.files)
        ] {
            let covered = Set(pinned.files.keys.compactMap { $0.split(separator: "/").first.map(String.init) })
            #expect(covered == Set(names))
        }
    }
    #endif
}
