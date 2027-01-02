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
#if canImport(FluidAudio)
import FluidAudio
#endif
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

    /// FluidAudio fetches nothing into a folder that has its index, so an incomplete model has to lose it.
    @Test func onlyAnIncompleteModelLosesItsIndex() throws {
        let complete = try write(["A.mlmodelc/model.mil": "abc", "A.mlmodelc/weights/weight.bin": "", "vocab.json": "abc"])
        try model.removeIndexIfIncomplete("vocab.json", in: complete)
        #expect(FileManager.default.fileExists(atPath: complete.appendingPathComponent("vocab.json").path))
        let partial = try write(["A.mlmodelc/model.mil": "abc", "vocab.json": "abc"])
        try model.removeIndexIfIncomplete("vocab.json", in: partial)
        #expect(!FileManager.default.fileExists(atPath: partial.appendingPathComponent("vocab.json").path))
        #expect(FileManager.default.fileExists(atPath: partial.appendingPathComponent("A.mlmodelc/model.mil").path))
    }

    /// Bundles can sit in a folder of the repository; only the one with the wrong file goes.
    @Test func aFilesComponentIsItsBundleOrItself() {
        #expect(PinnedModel.component(of: "A.mlmodelc/weights/weight.bin") == "A.mlmodelc")
        #expect(PinnedModel.component(of: "coreml/B.mlmodelc/model.mil") == "coreml/B.mlmodelc")
        #expect(PinnedModel.component(of: "assets/vocab.json") == "assets/vocab.json")
        #expect(PinnedModel.component(of: "vocab.json") == "vocab.json")
    }

    @Test func aFailedDownloadIsReportedAsItself() async throws {
        let directory = try write([:])
        let calls = Calls()
        await #expect(throws: URLError.self) {
            try await model.install(in: directory, download: { throw URLError(.timedOut) }, load: { calls.loaded = true })
        }
        #expect(!calls.loaded)
    }

    @Test(arguments: [
        PinnedModel.pyannote, .parakeetV3, .bark3, .bark3Clean, .phonon2, .transcribeLite, .unifiedBatch, .unifiedStreaming,
        .nemotron3, .liveEnglish, .liveMultilingual, .silero
    ])
    func theCatalogPinsACommitAndRealDigests(model: PinnedModel) {
        let hex = Set("0123456789abcdef")
        #expect(model.revision.count == 40 && model.revision.allSatisfy(hex.contains))
        #expect(!model.files.isEmpty)
        for digest in model.files.values {
            #expect(digest.count == 64 && digest.allSatisfy(hex.contains))
        }
    }

    #if canImport(FluidAudio)
    /// A model downloaded beside the folder the app reads would be refused every time.
    @Test(arguments: [
        (Repo.diarizer, FluidAudioDiarizationModelRuntime.pyannoteDirectory),
        (.parakeetV3, FluidAudioASRModelRuntime.installation(for: .parakeetV3).directory),
        (.bark3, FluidAudioASRModelRuntime.installation(for: .bark3).directory),
        (.bark3Clean, FluidAudioASRModelRuntime.installation(for: .bark3Clean).directory),
        (.phonon2, FluidAudioASRModelRuntime.installation(for: .phonon2).directory),
        (.nemotron35TranscribeLite, FluidAudioASRModelRuntime.transcribeLiteDirectory),
        (.nemotronUnified, FluidAudioASRModelRuntime.unifiedDirectory),
        (.nemotron3Diarization, FluidAudioDiarizationModelRuntime.nemotronDirectory),
        (.parakeetEou160, FluidAudioAutomaticStreamingRuntime.englishDirectory),
        (.vad, FluidAudioVAD.modelDirectory)
    ])
    func theLibraryDownloadsIntoTheFolderTheAppReads(repo: Repo, directory: URL) {
        let target = PinnedModel.downloadRoot(of: directory, folderName: repo.folderName)
            .appendingPathComponent(repo.folderName)
        #expect(target.standardizedFileURL.path == directory.standardizedFileURL.path)
    }

    /// A FluidAudio update that asks for another revision or other files needs
    /// `Tools/pin_fluidaudio_models.py` run again; otherwise every download
    /// would be refused.
    @Test func theCatalogCoversWhatTheRuntimeLoads() {
        let diarizer = FluidAudioDiarizationModelRuntime.pyannoteCacheManifest
        #expect(PinnedModel.pyannote.revision == diarizer.expectedRevision)
        func files(_ model: FluidAudioASRModel) -> [String] { FluidAudioASRModelRuntime.installation(for: model).files }
        let pinnedFiles: [(PinnedModel, [String])] = [
            (.pyannote, diarizer.compiledModels + [diarizer.parametersFile]),
            (.parakeetV3, files(.parakeetV3)), (.bark3, files(.bark3)), (.bark3Clean, files(.bark3Clean)),
            (.phonon2, files(.phonon2)), (.transcribeLite, files(.nemotronTranscribeLite)),
            (.unifiedBatch, files(.nemotronUnified)),
            (.unifiedStreaming, FluidAudioASRModelRuntime.unifiedStreamingFiles),
            (.nemotron3, [FluidAudioDiarizationModelRuntime.nemotronBundle, ModelNames.Nemotron3.silenceEmbeddingFile]),
            (.liveEnglish, FluidAudioAutomaticStreamingRuntime.englishFiles),
            (.liveMultilingual, FluidAudioAutomaticStreamingRuntime.multilingualBaseFiles + [
                ModelNames.NemotronMultilingualStreaming.preprocessorFile,
                ModelNames.NemotronMultilingualStreaming.encoderV2File,
                ModelNames.NemotronMultilingualStreaming.decoderFile,
                ModelNames.NemotronMultilingualStreaming.jointFile, "decoder_joint.mlmodelc"
            ]),
            (.silero, Array(ModelNames.VAD.requiredModels))
        ]
        for (pinned, names) in pinnedFiles {
            let covered = Set(pinned.files.keys.map(PinnedModel.component))
            #expect(covered == Set(names))
        }
    }
    #endif
}
