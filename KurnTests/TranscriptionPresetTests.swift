import Foundation
import KurnCore
import Testing
@testable import Kurn

struct TranscriptionPresetTests {
    @Test func everyPresetRoundTrips() {
        for preset in TranscriptionPreset.allCases {
            #expect(TranscriptionPreset.matching(preset.choice(for: .english), language: .english) == preset)
            #expect(TranscriptionPreset.matching(preset.choice(for: .portuguese), language: .portuguese) == preset)
        }
    }

    @Test func onDevicePicksASRModelByLanguage() {
        #expect(TranscriptionPreset.bestOnDevice.choice(for: .portuguese).asrModel == .nemotronUnified)
        #expect(TranscriptionPreset.bestOnDevice.choice(for: .english).asrModel == .parakeetV3)
    }

    @Test func customChoiceMatchesNothing() {
        var custom = TranscriptionPreset.basic.choice(for: .english)
        custom.vad = .fluidAudio
        #expect(TranscriptionPreset.matching(custom, language: .english) == nil)
    }

    @MainActor
    @Test func aDiarizerThatWasNeverAllowedReadsAsTheBasicPipelineItRuns() throws {
        let suite = "preset-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.defaultLanguage = .english
        #expect(settings.pipeline.diarizationEngine == .fluidAudio)
        #expect(TranscriptionPreset.current(settings: settings) == .basic)

        settings.pipeline.fluidAudioDiarizationModelsConsented = true
        #expect(TranscriptionPreset.current(settings: settings) == nil)
    }

    @Test func nextUnmetStepFollowsConsentOrder() {
        // Nothing applied yet: a cloud preset starts at its provider.
        let target = TranscriptionPreset.fastCloud.choice(for: .english)
        // basic already shares fastCloud's VAD — start from a different one
        // so the .vad step exists at the end of the chain.
        var current = TranscriptionPreset.basic.choice(for: .english)
        current.vad = .fluidAudio
        #expect(TranscriptionPreset.nextUnmetStep(target: target, current: current) == .cloudProvider)

        // Each gated field unlocks the next, in the order the view drives
        // them: provider → diarization model → engine → diarization → vad
        // (fastCloud pins no ASR model, so that step is skipped).
        current.cloudProviderID = target.cloudProviderID
        #expect(TranscriptionPreset.nextUnmetStep(target: target, current: current) == .diarizationModel)
        current.diarizationModel = target.diarizationModel
        #expect(TranscriptionPreset.nextUnmetStep(target: target, current: current) == .engine)
        current.engine = target.engine
        #expect(TranscriptionPreset.nextUnmetStep(target: target, current: current) == .diarization)
        current.diarization = target.diarization
        #expect(TranscriptionPreset.nextUnmetStep(target: target, current: current) == .vad)
        current.vad = target.vad
        // Cloud model and preprocessing are ungated leftovers — `nil` means
        // every gated field already matches.
        #expect(TranscriptionPreset.nextUnmetStep(target: target, current: current) == nil)
    }

    @Test func nextUnmetStepReportsASRModelBeforeDiarizationModel() {
        let target = TranscriptionPreset.bestOnDevice.choice(for: .english)
        let current = TranscriptionPreset.basic.choice(for: .english)
        #expect(TranscriptionPreset.nextUnmetStep(target: target, current: current) == .asrModel)
    }

    @Test func everyPresetHasLocalizedCardText() {
        let expectedRows: [TranscriptionPreset: Int] = [
            .bestQuality: 4, .bestOnDevice: 4, .fastCloud: 3, .basic: 2
        ]
        for preset in TranscriptionPreset.allCases {
            #expect(preset.titleKey == "settings.preset.\(preset.stringKey).title")
            #expect(preset.subtitleKey == "settings.preset.\(preset.stringKey).subtitle")
            #expect(!preset.title.isEmpty)
            #expect(!preset.subtitle.isEmpty)
            let rows = preset.cardRows
            #expect(rows.count == expectedRows[preset])
            for row in rows {
                #expect(!row.label.isEmpty)
                #expect(!row.value.isEmpty)
            }
        }
    }

    @Test func cloudModelMatchesCaseInsensitively() {
        var choice = TranscriptionPreset.fastCloud.choice(for: .english)
        choice.cloudModel = " Whisper-Large-V3-Turbo "
        #expect(TranscriptionPreset.matching(choice, language: .english) == .fastCloud)
    }

    /// The settings init must nil out Fluid models whose engine isn't using
    /// them — a leftover `.parakeetV3`/`.pyannote` pick from an earlier
    /// configuration must not stop `basic`/`bestQuality` from matching.
    @MainActor
    @Test func basicPresetMatchesWithStaleFluidModelsStored() throws {
        let defaults = try #require(UserDefaults(suiteName: "preset-basic-\(UUID())"))
        let settings = AppSettings(defaults: defaults)
        settings.pipeline.transcriptionEngine = .appleSpeech
        settings.pipeline.diarizationEngine = .heuristic
        settings.pipeline.preprocessingEngine = .standardDSP
        settings.pipeline.vadEngine = .none
        // Stale picks from a previous FluidAudio configuration.
        settings.pipeline.fluidAudioASRModel = .parakeetV3
        settings.pipeline.fluidAudioDiarizationModel = .pyannote
        #expect(TranscriptionPreset.current(settings: settings) == .basic)
    }

    @MainActor
    @Test func restoringSelectionsKeepsStoredModelsAndGrantedPermissions() throws {
        let suite = "preset-rollback-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(cloudStore: InMemoryCloudKeyValueStore(), defaults: defaults)
        settings.pipeline.transcriptionEngine = .appleSpeech
        settings.pipeline.fluidAudioASRModel = .parakeetV3
        settings.pipeline.fluidAudioDiarizationModel = .pyannote
        settings.transcriptionProviderID = AIProvider.openAI.id
        let previous = TranscriptionPipelineChoice(settings: settings, includingInactive: true)

        settings.pipeline.fluidAudioASRModel = .nemotronUnified
        settings.pipeline.fluidAudioDiarizationModel = .nemotron3
        settings.transcriptionProviderID = AIProvider.elevenLabs.id
        settings.recordCloudTranscriptionConsent(for: .elevenLabs)
        settings.pipeline.fluidAudioASRModelConsents.insert(FluidAudioASRModel.nemotronUnified.rawValue)
        let modelConsents = settings.pipeline.fluidAudioASRModelConsents

        previous.restoreSelections(in: settings)

        #expect(TranscriptionPipelineChoice(settings: settings, includingInactive: true) == previous)
        #expect(settings.hasCloudTranscriptionConsent(for: .elevenLabs))
        #expect(settings.pipeline.fluidAudioASRModelConsents == modelConsents)
    }

    @MainActor
    @Test func bestQualityPresetMatchesWithStaleFluidModelsStored() throws {
        let defaults = try #require(UserDefaults(suiteName: "preset-best-\(UUID())"))
        let settings = AppSettings(defaults: defaults)
        settings.pipeline.transcriptionEngine = .whisperAPI
        settings.transcriptionProviderID = AIProvider.elevenLabs.id
        settings.setTranscriptionModel("scribe_v2", for: .elevenLabs)
        settings.pipeline.diarizationEngine = .transcriptionProviderNative
        settings.pipeline.preprocessingEngine = .none
        settings.pipeline.vadEngine = .fluidAudio
        settings.pipeline.fluidAudioASRModel = .parakeetV3
        settings.pipeline.fluidAudioDiarizationModel = .nemotron3
        #expect(TranscriptionPreset.current(settings: settings) == .bestQuality)
    }
}
