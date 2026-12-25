//
//  AIProvider.swift
//  Kurn
//
//  A configured LLM vendor (`AIProvider`) and the API shape it speaks
//  (`AIProviderKind`). `isUsable` lives next to the on-device availability
//  check in `Providers/FoundationModelsProvider.swift`.
//

import AgentHarness
import Foundation
import KurnCore

/// API shape a configured LLM provider speaks.
enum AIProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case openAICompatible
    case anthropic
    case googleGemini
    /// ElevenLabs' own API shape (`xi-api-key` auth, Scribe speech-to-text) —
    /// transcription-only, no chat/summarize route. See
    /// `AIProvider.supportsSummarization`.
    case elevenLabs
    /// Apple's on-device `FoundationModels` framework. Unlike the other kinds,
    /// this speaks no HTTP at all — no base URL, no API key — so it is excluded
    /// from `AddProviderView`'s type picker and never reaches `LLMHTTP`.
    case appleOnDevice

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openAICompatible: return "OpenAI-compatible"
        case .anthropic: return "Anthropic"
        case .googleGemini: return "Google Gemini"
        case .elevenLabs: return "ElevenLabs"
        case .appleOnDevice: return "On-Device"
        }
    }

    var defaultBaseURLString: String {
        switch self {
        case .openAICompatible: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .googleGemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .elevenLabs: return "https://api.elevenlabs.io/v1"
        case .appleOnDevice: return ""
        }
    }

    /// Kinds a user can pick when adding or retyping a provider. `.appleOnDevice`
    /// speaks no HTTP and is seeded once as a built-in, never user-created, so it
    /// is excluded from `AddProviderView`/`ProviderEditor`'s type picker.
    static var networkCases: [AIProviderKind] { allCases.filter { $0 != .appleOnDevice } }
}

/// Configured LLM provider used for summaries. Built-ins are presets; users can
/// add more providers by choosing an API shape and a base URL.
struct AIProvider: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var displayName: String
    var kind: AIProviderKind
    var baseURLString: String
    var brandHex: String
    var defaultModel: String
    var isBuiltIn: Bool
    var legacyKeychainAccount: String?

    var rawValue: String { id }

    var keychainAccount: String {
        legacyKeychainAccount ?? "provider_\(id)_api_key"
    }

    /// Whether this provider can run cloud transcription. OpenAI-compatible
    /// vendors expose the `/audio/transcriptions` (Whisper) route — OpenAI, Groq,
    /// and any custom OpenAI-compatible endpoint. ElevenLabs exposes its own
    /// Scribe speech-to-text route. Anthropic/Gemini have no such route, so
    /// they're excluded from the transcription-provider picker.
    var supportsTranscription: Bool { kind == .openAICompatible || kind == .elevenLabs }

    /// The models that transcribe a recording while it is made, over a connection
    /// that stays open (`LiveSpeechWire`). Empty when the provider offers none.
    var liveTranscriptionModels: [CloudLiveModel] {
        switch kind {
        case .elevenLabs: return [.scribeV2Realtime, .scribeV3Live]
        case .openAICompatible: return compatibleVendor.liveTranscriptionModels
        case .anthropic, .googleGemini, .appleOnDevice: return []
        }
    }

    /// Whether this provider can generate summaries/chat replies. Every kind
    /// except `.elevenLabs` (transcription-only) supports this — the inverse
    /// of `supportsTranscription` for Anthropic/Gemini, and true alongside it
    /// for OpenAI-compatible vendors.
    var supportsSummarization: Bool { kind != .elevenLabs }

    /// Whether this provider's transcription route can return native speaker
    /// diarization in the same response (e.g. ElevenLabs Scribe's `diarize`
    /// parameter). Keyed off `kind`, like the other capability flags, so a
    /// future provider of the same shape inherits this for free.
    ///
    /// This is the whole seam for adding a new native-diarization provider:
    /// flip this to `true` for its `kind`, and have its `TranscriptionProvider.transcribe`
    /// populate `RawTranscript.speakerTurns` however its API shapes that data
    /// (per-word speaker ids, per-segment labels, whatever it returns) — no
    /// other file needs to know the wire format. Everything downstream
    /// (`DiarizationEngine.transcriptionProviderNative`,
    /// `PipelineConfiguration.effectiveDiarization`, the Settings picker,
    /// `TranscriptionService.transcribeAndDiarize`) is already generic over
    /// "some provider said yes here", not over ElevenLabs specifically.
    ///
    /// Transcription and diarization otherwise remain fully independent
    /// axes — this flag only ever *adds* one extra diarization option
    /// (`.transcriptionProviderNative`) for a provider that raises it; it
    /// never restricts which of the three local diarizers
    /// (`.heuristic`/`.fluidAudio`/`.sherpaOnnx`) can be paired with any
    /// transcription engine or provider, including one that could diarize
    /// natively. Composing e.g. ElevenLabs for transcription with FluidAudio
    /// for diarization, or Apple Speech for transcription with sherpa-onnx
    /// for diarization, works with no special-casing anywhere, because the
    /// diarization stage never looks at which transcription engine/provider
    /// ran except to decide whether `.transcriptionProviderNative` applies.
    /// See `DiarizationSelectionTests`/`TranscriptionServicePipelineTests`
    /// for the tests that pin this down.
    var supportsNativeDiarization: Bool { kind == .elevenLabs }

    /// Default transcription model to request when the user hasn't picked
    /// one: ElevenLabs' Scribe, else the compatible service's
    /// (`CompatibleVendor`).
    var defaultTranscriptionModel: String {
        kind == .elevenLabs ? "scribe_v1" : compatibleVendor.defaultTranscriptionModel
    }

    /// Known-good models to fall back to when this provider's `/models`
    /// endpoint is unreachable (e.g. Groq's occasionally rejects an
    /// otherwise-valid key with a 403) or returns an empty list. Empty when no
    /// such fallback is known for this provider. The names live in the model
    /// catalog (`providers`, see `catalog/README.md` for why each is there),
    /// keyed by the built-in provider's id; ElevenLabs is keyed by kind so a
    /// custom provider of that kind gets its Scribe models too.
    var fallbackModels: [String] {
        let key = kind == .elevenLabs ? AIProvider.elevenLabs.id : id
        return (ModelCatalog.provider(key)?.fallbackModels ?? []).sorted()
    }

    /// The model a built-in provider starts with, from the model catalog.
    private static func catalogDefaultModel(_ providerID: String) -> String {
        guard let model = ModelCatalog.provider(providerID)?.defaultModel else {
            // static-policy:allow fatal-error - the bundled catalog is generated and tested to name every built-in default
            preconditionFailure("The model catalog has no default model for \(providerID)")
        }
        return model
    }

    static let openAI = AIProvider(
        id: "openAI",
        displayName: "OpenAI",
        kind: .openAICompatible,
        baseURLString: "https://api.openai.com/v1",
        brandHex: "#10A37F",
        defaultModel: catalogDefaultModel("openAI"),
        isBuiltIn: true,
        legacyKeychainAccount: KeychainKey.openAI.rawValue
    )

    static let anthropic = AIProvider(
        id: "anthropic",
        displayName: "Anthropic",
        kind: .anthropic,
        baseURLString: "https://api.anthropic.com/v1",
        brandHex: "#D97757",
        defaultModel: catalogDefaultModel("anthropic"),
        isBuiltIn: true,
        legacyKeychainAccount: KeychainKey.anthropic.rawValue
    )

    static let google = AIProvider(
        id: "google",
        displayName: "Google AI",
        kind: .googleGemini,
        baseURLString: "https://generativelanguage.googleapis.com/v1beta",
        brandHex: "#4285F4",
        defaultModel: catalogDefaultModel("google"),
        isBuiltIn: true,
        legacyKeychainAccount: KeychainKey.google.rawValue
    )

    static let groq = AIProvider(
        id: "groq",
        displayName: "Groq",
        kind: .openAICompatible,
        baseURLString: "https://api.groq.com/openai/v1",
        brandHex: "#F55036",
        defaultModel: catalogDefaultModel("groq"),
        isBuiltIn: true,
        legacyKeychainAccount: KeychainKey.groq.rawValue
    )

    /// An aggregator speaking the OpenAI-compatible shape, with `vendor/model`
    /// identifiers: Chat Completions, a multipart Whisper route and `/audio/speech`.
    static let openRouter = AIProvider(
        id: "openRouter",
        displayName: "OpenRouter",
        kind: .openAICompatible,
        baseURLString: "https://openrouter.ai/api/v1",
        brandHex: "#6467F2",
        defaultModel: catalogDefaultModel("openRouter"),
        isBuiltIn: true,
        legacyKeychainAccount: KeychainKey.openRouter.rawValue
    )

    /// Transcription-only — no chat/summarize route, see
    /// `AIProviderKind.elevenLabs`. `defaultModel` is empty since it has no
    /// chat model to pick.
    static let elevenLabs = AIProvider(
        id: "elevenLabs",
        displayName: "ElevenLabs",
        kind: .elevenLabs,
        baseURLString: "https://api.elevenlabs.io/v1",
        brandHex: "#000000",
        defaultModel: "",
        isBuiltIn: true,
        legacyKeychainAccount: KeychainKey.elevenLabs.rawValue
    )

    /// The on-device provider: no base URL, no API key, and — unlike the other
    /// built-ins — exactly one model, so `defaultModel` is a fixed placeholder
    /// rather than something surfaced as a choice.
    static let appleOnDevice = AIProvider(
        id: "apple-on-device",
        displayName: "Apple On-Device",
        kind: .appleOnDevice,
        baseURLString: "",
        brandHex: "#000000",
        defaultModel: "on-device",
        isBuiltIn: true
    )

    static let defaultProviders: [AIProvider] = [.appleOnDevice, .openAI, .anthropic, .google, .groq, .openRouter, .elevenLabs]

    init(
        id: String,
        displayName: String,
        kind: AIProviderKind,
        baseURLString: String,
        brandHex: String = "#64748B",
        defaultModel: String = "",
        isBuiltIn: Bool = false,
        legacyKeychainAccount: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.kind = kind
        self.baseURLString = baseURLString
        self.brandHex = brandHex
        self.defaultModel = defaultModel
        self.isBuiltIn = isBuiltIn
        self.legacyKeychainAccount = legacyKeychainAccount
    }

    init?(rawValue: String) {
        if let provider = Self.defaultProviders.first(where: { $0.id == rawValue }) {
            self = provider
        } else {
            self = AIProvider(
                id: rawValue,
                displayName: rawValue,
                kind: .openAICompatible,
                baseURLString: AIProviderKind.openAICompatible.defaultBaseURLString
            )
        }
    }

    static func custom(displayName: String, kind: AIProviderKind, baseURLString: String) -> AIProvider {
        AIProvider(
            id: "custom-\(UUID().uuidString)",
            displayName: displayName,
            kind: kind,
            baseURLString: baseURLString
        )
    }
}
