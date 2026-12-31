//
//  RetiredModelFilesTests.swift
//  KurnTests
//
//  An upgrade from a version with the sherpa-onnx diarizer: its files and
//  consent go, other models stay, and a stored choice of it reads as the
//  default engine.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct RetiredModelFilesTests {
    private func isolatedDefaults() throws -> UserDefaults {
        let name = "RetiredModelFilesTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func onlyTheRetiredEnginesFilesAndConsentAreRemoved() throws {
        let defaults = try isolatedDefaults()
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("retired-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: root) }
        let retired = root.appendingPathComponent("SherpaOnnx/Models/segmentation", isDirectory: true)
        let kept = root.appendingPathComponent("WhisperCpp/Models/small", isDirectory: true)
        for directory in [retired, kept] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data([1]).write(to: directory.appendingPathComponent("model.bin"))
        }
        defaults.set(true, forKey: "settings.sherpaOnnxModelsConsented")

        // Twice: the second launch finds nothing to do.
        RetiredModelFiles.remove(from: root, defaults: defaults)
        RetiredModelFiles.remove(from: root, defaults: defaults)

        #expect(!fileManager.fileExists(atPath: root.appendingPathComponent("SherpaOnnx").path))
        #expect(fileManager.fileExists(atPath: kept.appendingPathComponent("model.bin").path))
        #expect(defaults.object(forKey: "settings.sherpaOnnxModelsConsented") == nil)
    }

    @Test func aStoredChoiceOfTheRetiredEngineReadsAsTheDefault() throws {
        let defaults = try isolatedDefaults()
        defaults.set("sherpaOnnx", forKey: AppSettings.Keys.diarizationEngine)
        let settings = PipelineSettings(defaults: defaults, legacyMode: .onDevice, legacyLanguage: .autoDetect)
        #expect(settings.diarizationEngine == .fluidAudio)
    }
}
