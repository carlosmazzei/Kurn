//
//  PipelineSettings.swift
//  Kurn
//
//  The transcription pipeline's preferences, split out of `AppSettings`: the
//  engine chosen for each stage, the model variant each FluidAudio, whisper.cpp
//  or sherpa-onnx choice runs, the user's consent to download each model set,
//  and whether large transfers may use expensive or constrained networks.
//  `AppSettings.pipeline` owns the one instance; the same `UserDefaults` keys
//  as before (`AppSettings.Keys`), so nothing is migrated.
//

import Foundation
import KurnCore
import Observation

@MainActor
@Observable
final class PipelineSettings {
    private typealias Keys = AppSettings.Keys

    let defaults: UserDefaults

    /// Speaker diarization engine used by the transcription pipeline. Defaults
    /// to the always-available heuristic engine.
    var diarizationEngine: DiarizationEngine {
        didSet { defaults.set(diarizationEngine.rawValue, forKey: Keys.diarizationEngine) }
    }

    /// Exact number of speakers to pin on the FluidAudio (neural) diarizer.
    /// `0` means "let it decide". On far-field/single-mic audio the neural
    /// pipeline's VBx step collapses every cluster into one speaker; pinning a
    /// count makes FluidAudio re-cluster the raw speaker embeddings with KMeans
    /// into exactly that many speakers instead. Ignored by the heuristic
    /// engine, which auto-detects from pitch/timbre.
    ///
    /// This replaced a *minimum* speaker setting, which could not work: the
    /// library only applies a speaker-count constraint when the count it
    /// detected falls outside the bounds, and the count it compares is the
    /// pre-clustering estimate (tens, on any real meeting), so a floor of 2 or 3
    /// was always already satisfied. See `FluidAudioDiarizer.tunedConfig`.
    var fluidAudioSpeakerCount: Int {
        didSet { defaults.set(fluidAudioSpeakerCount, forKey: Keys.fluidAudioSpeakerCount) }
    }

    /// When on, the diarization stage runs a dedicated lighter cleanup
    /// (`DiarizationPreprocessor`) on the original recording and feeds the
    /// resulting WAV to both diarizer engines. When off, diarization uses the
    /// original recording directly. It never reuses the ASR-tuned `.m4a`
    /// produced by `AudioPreprocessor`.
    var diarizationPreprocessingEnabled: Bool {
        didSet { defaults.set(diarizationPreprocessingEnabled, forKey: Keys.diarizationPreprocessingEnabled) }
    }

    /// Engine that turns audio into text. Replaces the legacy `defaultMode` +
    /// on-device-multilingual pairing; `init` migrates the old keys into this.
    var transcriptionEngine: TranscriptionEngine {
        didSet { defaults.set(transcriptionEngine.rawValue, forKey: Keys.transcriptionEngine) }
    }

    /// GGML weight file the on-device Whisper (whisper.cpp) engine runs. Only
    /// meaningful when `transcriptionEngine` is `.whisperCpp`.
    var whisperCppModel: WhisperCppModel {
        didSet { defaults.set(whisperCppModel.rawValue, forKey: Keys.whisperCppModel) }
    }

    var fluidAudioASRModel: FluidAudioASRModel {
        didSet { defaults.set(fluidAudioASRModel.rawValue, forKey: Keys.fluidAudioASRModel) }
    }

    var fluidAudioLiveModel: FluidAudioLiveModel {
        didSet { defaults.set(fluidAudioLiveModel.rawValue, forKey: Keys.fluidAudioLiveModel) }
    }

    var fluidAudioDiarizationModel: FluidAudioDiarizationModel {
        didSet { defaults.set(fluidAudioDiarizationModel.rawValue, forKey: Keys.fluidAudioDiarizationModel) }
    }

    var fluidAudioSegmentationBatchSize: FluidAudioSegmentationBatchSize {
        didSet { defaults.set(fluidAudioSegmentationBatchSize.rawValue, forKey: Keys.fluidAudioSegmentationBatchSize) }
    }

    var fluidAudioASRModelConsents: Set<String> {
        didSet { defaults.set(fluidAudioASRModelConsents.sorted(), forKey: Keys.fluidAudioASRModelConsents) }
    }

    var fluidAudioNemotronModelsConsented: Bool {
        didSet { defaults.set(fluidAudioNemotronModelsConsented, forKey: Keys.fluidAudioNemotronModelsConsented) }
    }

    var fluidAudioUnifiedStreamingConsented: Bool {
        didSet { defaults.set(fluidAudioUnifiedStreamingConsented, forKey: Keys.fluidAudioUnifiedStreamingConsented) }
    }

    /// Offline audio-cleanup engine applied before the transcription path.
    var preprocessingEngine: PreprocessingEngine {
        didSet { defaults.set(preprocessingEngine.rawValue, forKey: Keys.preprocessingEngine) }
    }

    /// Voice-activity-detection engine used for speech-region segmentation.
    var vadEngine: VADEngine {
        didSet { defaults.set(vadEngine.rawValue, forKey: Keys.vadEngine) }
    }

    /// Language-detection engine run before transcription to refine the language.
    var languageDetectionEngine: LanguageDetectionEngine {
        didSet { defaults.set(languageDetectionEngine.rawValue, forKey: Keys.languageDetectionEngine) }
    }

    /// Whether the user has consented to downloading FluidAudio's streaming ASR
    /// models (independent of the diarization model consent below).
    var fluidAudioASRModelsConsented: Bool {
        didSet { defaults.set(fluidAudioASRModelsConsented, forKey: Keys.fluidAudioASRModelsConsented) }
    }

    /// Whether the user has consented to downloading FluidAudio's multilingual
    /// on-device batch ASR model (Parakeet TDT v3). When enabled, "Auto" meetings
    /// transcribed on-device detect the language from the audio instead of
    /// falling back to Apple Speech with the device locale.
    var fluidAudioBatchASRModelsConsented: Bool {
        didSet { defaults.set(fluidAudioBatchASRModelsConsented, forKey: Keys.fluidAudioBatchASRModelsConsented) }
    }

    /// Whether the user has consented to downloading FluidAudio's diarization
    /// models (independent of the ASR model consent above).
    var fluidAudioDiarizationModelsConsented: Bool {
        didSet { defaults.set(fluidAudioDiarizationModelsConsented, forKey: Keys.fluidAudioDiarizationModelsConsented) }
    }

    /// Whether the user has consented to downloading FluidAudio's Silero VAD
    /// model (used by the FluidAudio voice-activity-detection engine).
    var fluidAudioVADModelsConsented: Bool {
        didSet { defaults.set(fluidAudioVADModelsConsented, forKey: Keys.fluidAudioVADModelsConsented) }
    }

    /// Whether the user has consented to downloading whisper.cpp's GGML weights
    /// for the on-device Whisper engine. Which variant is downloaded is a
    /// separate choice (`whisperCppModel`).
    var whisperCppModelsConsented: Bool {
        didSet { defaults.set(whisperCppModelsConsented, forKey: Keys.whisperCppModelsConsented) }
    }

    /// Whether the user has consented to downloading sherpa-onnx's diarization
    /// models (segmentation + speaker embedding), independent of the
    /// FluidAudio diarization consent above — the two are separate downloads
    /// for separate engines.
    var sherpaOnnxModelsConsented: Bool {
        didSet { defaults.set(sherpaOnnxModelsConsented, forKey: Keys.sherpaOnnxModelsConsented) }
    }

    var allowsExpensiveNetworkTransfers: Bool {
        didSet { defaults.set(allowsExpensiveNetworkTransfers, forKey: Keys.allowsExpensiveNetworkTransfers) }
    }

    var allowsConstrainedNetworkTransfers: Bool {
        didSet { defaults.set(allowsConstrainedNetworkTransfers, forKey: Keys.allowsConstrainedNetworkTransfers) }
    }

    /// `legacyMode`/`legacyLanguage` are the stored `AppSettings` defaults a
    /// pre-engine install chose; with no stored engine they decide the initial
    /// one (`AppSettings.migratedTranscriptionEngine`).
    init(defaults: UserDefaults, legacyMode: TranscriptionMode, legacyLanguage: MeetingLanguage) {
        self.defaults = defaults
        // FluidAudio rather than the heuristic engine, which is what every user
        // got who never opened Settings. `PipelineConfiguration.effectiveDiarization`
        // steps back down to the heuristic until the models are consented to, so
        // this default never triggers a download on its own.
        diarizationEngine = defaults.enumValue(forKey: Keys.diarizationEngine, default: .fluidAudio)
        // Migration: the old key held a *minimum* speaker count that never
        // engaged (see `fluidAudioSpeakerCount`). Carry the number over as the
        // pinned count — it is the count the user believed they were asking for.
        if let pinned = defaults.object(forKey: Keys.fluidAudioSpeakerCount) as? Int {
            fluidAudioSpeakerCount = pinned
        } else {
            fluidAudioSpeakerCount = defaults.integer(forKey: Keys.legacyFluidAudioMinSpeakers)
        }
        diarizationPreprocessingEnabled = defaults.bool(forKey: Keys.diarizationPreprocessingEnabled, default: true)
        fluidAudioASRModelsConsented = defaults.bool(forKey: Keys.fluidAudioASRModelsConsented)
        let batchASRConsented = defaults.bool(forKey: Keys.fluidAudioBatchASRModelsConsented)
        fluidAudioBatchASRModelsConsented = batchASRConsented
        fluidAudioDiarizationModelsConsented = defaults.bool(forKey: Keys.fluidAudioDiarizationModelsConsented)
        fluidAudioVADModelsConsented = defaults.bool(forKey: Keys.fluidAudioVADModelsConsented)
        whisperCppModelsConsented = defaults.bool(forKey: Keys.whisperCppModelsConsented)
        sherpaOnnxModelsConsented = defaults.bool(forKey: Keys.sherpaOnnxModelsConsented)
        allowsExpensiveNetworkTransfers = defaults.bool(forKey: Keys.allowsExpensiveNetworkTransfers)
        allowsConstrainedNetworkTransfers = defaults.bool(forKey: Keys.allowsConstrainedNetworkTransfers)
        // Transcription engine: prefer the stored value; otherwise migrate the
        // legacy `defaultMode` + on-device-multilingual pairing into the new
        // single explicit choice.
        transcriptionEngine = defaults.string(forKey: Keys.transcriptionEngine)
            .flatMap(TranscriptionEngine.init(rawValue:))
            ?? AppSettings.migratedTranscriptionEngine(
                mode: legacyMode,
                language: legacyLanguage,
                multilingualConsented: batchASRConsented
            )
        preprocessingEngine = defaults.enumValue(forKey: Keys.preprocessingEngine, default: .standardDSP)
        vadEngine = defaults.enumValue(forKey: Keys.vadEngine, default: .none)
        languageDetectionEngine = defaults.enumValue(forKey: Keys.languageDetectionEngine, default: .byTranscriber)
        whisperCppModel = defaults.enumValue(forKey: Keys.whisperCppModel, default: WhisperCppModel.default)
        fluidAudioASRModel = defaults.enumValue(forKey: Keys.fluidAudioASRModel, default: FluidAudioASRModel.default)
        fluidAudioLiveModel = defaults.enumValue(forKey: Keys.fluidAudioLiveModel, default: FluidAudioLiveModel.default)
        fluidAudioDiarizationModel = defaults.enumValue(
            forKey: Keys.fluidAudioDiarizationModel,
            default: FluidAudioDiarizationModel.default
        )
        fluidAudioSegmentationBatchSize = FluidAudioSegmentationBatchSize(
            rawValue: defaults.integer(forKey: Keys.fluidAudioSegmentationBatchSize)
        ) ?? .default
        fluidAudioASRModelConsents = Set(defaults.stringArray(forKey: Keys.fluidAudioASRModelConsents) ?? [])
        fluidAudioNemotronModelsConsented = defaults.bool(forKey: Keys.fluidAudioNemotronModelsConsented)
        fluidAudioUnifiedStreamingConsented = defaults.bool(forKey: Keys.fluidAudioUnifiedStreamingConsented)
    }
}
