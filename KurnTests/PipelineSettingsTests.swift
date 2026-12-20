//
//  PipelineSettingsTests.swift
//  KurnTests
//
//  The pipeline preferences split out of `AppSettings` keep their keys and
//  their legacy migration: a value written through one instance is what the
//  next one reads, and a pre-engine install still gets its engine derived.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct PipelineSettingsTests {
    private func isolatedDefaults() throws -> UserDefaults {
        let name = "PipelineSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func choicesPersistUnderTheExistingKeys() throws {
        let defaults = try isolatedDefaults()
        let first = PipelineSettings(defaults: defaults, legacyMode: .onDevice, legacyLanguage: .autoDetect)
        first.vadEngine = .fluidAudio
        first.whisperCppModelsConsented = true
        first.allowsExpensiveNetworkTransfers = true
        #expect(defaults.string(forKey: AppSettings.Keys.vadEngine) == VADEngine.fluidAudio.rawValue)

        let second = PipelineSettings(defaults: defaults, legacyMode: .onDevice, legacyLanguage: .autoDetect)
        #expect(second.vadEngine == .fluidAudio)
        #expect(second.whisperCppModelsConsented)
        #expect(second.largeTransferPolicy.allowsExpensiveAccess)
    }

    @Test func aPreEngineInstallDerivesItsEngineFromTheLegacyMode() throws {
        let defaults = try isolatedDefaults()
        let cloud = PipelineSettings(defaults: defaults, legacyMode: .whisperAPI, legacyLanguage: .autoDetect)
        #expect(cloud.transcriptionEngine == .whisperAPI)

        defaults.set(true, forKey: AppSettings.Keys.fluidAudioBatchASRModelsConsented)
        let multilingual = PipelineSettings(defaults: defaults, legacyMode: .onDevice, legacyLanguage: .autoDetect)
        #expect(multilingual.transcriptionEngine == .fluidAudioParakeet)
        #expect(multilingual.usesFluidAudioModel)
    }

    @Test func appSettingsOwnsOneInstanceOverItsDefaults() throws {
        let defaults = try isolatedDefaults()
        let settings = AppSettings(cloudStore: InMemoryCloudKeyValueStore(), defaults: defaults)
        settings.pipeline.diarizationEngine = .heuristic
        #expect(settings.pipelineConfiguration.diarization == .heuristic)
        #expect(defaults.string(forKey: AppSettings.Keys.diarizationEngine) == DiarizationEngine.heuristic.rawValue)
    }
}

@MainActor
struct CaptureAndDiagnosticsSettingsTests {
    private func isolatedDefaults() throws -> UserDefaults {
        let name = "CaptureAndDiagnosticsSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func captureChoicesPersistAndDefaultToTheirPrivateOptions() throws {
        let defaults = try isolatedDefaults()
        let first = CaptureSettings(defaults: defaults)
        #expect(first.hideLiveActivityMeetingTitle)
        #expect(first.audioQuality == .standard)
        first.liveTranscriptionEnabled = true
        first.hideLiveActivityMeetingTitle = false

        let second = CaptureSettings(defaults: defaults)
        #expect(second.liveTranscriptionEnabled)
        #expect(!second.hideLiveActivityMeetingTitle)
    }

    @Test func diagnosticsConsentPersistsUnderTheSubscribersKey() throws {
        let defaults = try isolatedDefaults()
        let originalLevel = AppLog.minimumLevel
        defer { AppLog.minimumLevel = originalLevel }
        let diagnostics = DiagnosticsSettings(defaults: defaults)
        diagnostics.diagnosticReportsConsented = true
        diagnostics.logLevel = .error
        #expect(defaults.bool(forKey: DiagnosticPayloadIntake.consentKey))
        #expect(AppLog.minimumLevel == .error)
        #expect(DiagnosticsSettings(defaults: defaults).logLevel == .error)
    }
}
