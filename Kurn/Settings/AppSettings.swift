//
//  AppSettings.swift
//  Kurn
//
//  Observable, UserDefaults-backed app preferences. API keys are NOT stored here
//  — they live in the Keychain (see KeychainManager). Only non-secret defaults
//  belong in this file.
//

import AgentHarness
import Foundation
import KurnCore
import Observation

/// UserDefaults key for diagnostic-reports consent, hoisted out of `AppSettings.Keys`
/// so `DiagnosticsSubscriber` can read it directly without
/// holding an `AppSettings` reference — see that type for why. The key itself is
/// declared by `DiagnosticPayloadIntake`, which sits below Settings/.
enum AppSettingsKeys {
    static let diagnosticReportsConsented = DiagnosticPayloadIntake.consentKey
}

@MainActor
@Observable
final class AppSettings {
    /// iCloud key-value storage key for the synced custom-template payload.
    /// Not in `Keys` (that enum is `UserDefaults` keys) — this one lives in
    /// `CloudKeyValueStore` instead.
    static let cloudTemplatesKey = "cloud.summaryTemplates"

    let defaults: UserDefaults
    let cloudStore: CloudKeyValueStore

    /// The provider API keys, observable for the UI. Every key write goes
    /// through it, and each one re-applies `ensureProviderSelectionsAreUsable`.
    let credentials: CredentialStore

    /// The transcription pipeline's engines, their models and the downloads
    /// consented for them (`PipelineSettings`). A `var` only so SwiftUI's
    /// `@Bindable` can bind through it (`$settings.pipeline.vadEngine`); it is
    /// never replaced after `init`.
    var pipeline: PipelineSettings

    var providers: [AIProvider] {
        didSet { persistProviders() }
    }

    /// Choosing a summary provider is its on-request grant, and, while a
    /// per-recording feature is on, its automatic grant too: those toggles mean
    /// "send to my summary provider" (CLAUDE.md, "Cloud consent").
    /// A fallback the app makes on its own (a removed key or provider) is not
    /// a choice: it records no automatic grant, and the per-recording features
    /// turn off unless the replacement already holds one.
    var aiProviderID: String {
        didSet {
            defaults.set(aiProviderID, forKey: Keys.provider)
            // A fallback never brings back a destination whose permissions were all removed.
            if !isRepointingSelection || !cloudConsents.isWithdrawn(cloudConsentDestination(for: aiProvider)) {
                grantCloudConsent(aiProvider, for: .onRequest)
            }
            guard wikiEnabled || correctionEnabled || aiTitleCloudEnabled else { return }
            if !isRepointingSelection {
                grantCloudConsent(aiProvider, for: .automatic)
            } else if !allowsCloud(aiProvider, for: .automatic) {
                wikiEnabled = false
                correctionEnabled = false
                aiTitleCloudEnabled = false
            }
        }
    }

    @ObservationIgnored var isRepointingSelection = false

    /// Provider used for cloud (Whisper) transcription, chosen independently of
    /// the summary `aiProvider`. Only meaningful when `transcriptionEngine` is
    /// `.whisperAPI`. Defaults to OpenAI to preserve the previous behavior.
    var transcriptionProviderID: String {
        didSet { defaults.set(transcriptionProviderID, forKey: Keys.transcriptionProvider) }
    }

    var defaultMode: TranscriptionMode {
        didSet { defaults.set(defaultMode.rawValue, forKey: Keys.defaultMode) }
    }

    var defaultLanguage: MeetingLanguage {
        didSet { defaults.set(defaultLanguage.rawValue, forKey: Keys.defaultLanguage) }
    }

    /// Built-in microphone pickup preference. Defaults to whole-room capture.
    var micPickup: MicPickup {
        didSet { defaults.set(micPickup.rawValue, forKey: Keys.micPickup) }
    }

    /// Recording audio quality (encoder bit rate). Defaults to high.
    var audioQuality: AudioQuality {
        didSet { defaults.set(audioQuality.rawValue, forKey: Keys.audioQuality) }
    }

    /// When on, recordings always use the iPhone's built-in microphone, even
    /// if an external (e.g. Bluetooth) input is connected, and the recorder
    /// never asks which microphone to use. Off by default, so a connected
    /// accessory is offered as a choice when more than one input is available.
    var alwaysUseBuiltInMic: Bool {
        didSet { defaults.set(alwaysUseBuiltInMic, forKey: Keys.alwaysUseBuiltInMic) }
    }

    /// How the meetings list is sorted. Defaults to newest first to match the
    /// previous hard-coded behavior. See `MeetingsSortOrder.apply(to:)`.
    var meetingsSortOrder: MeetingsSortOrder {
        didSet { defaults.set(meetingsSortOrder.rawValue, forKey: Keys.meetingsSortOrder) }
    }

    /// Whether auto-tagging is enabled. When on, the app can suggest tags after
    /// a transcription finishes and the user can apply them with one tap.
    var autoTaggingEnabled: Bool {
        didSet { defaults.set(autoTaggingEnabled, forKey: Keys.autoTaggingEnabled) }
    }

    /// Opt-in live transcription preview during recording (FluidAudio streaming
    /// ASR). Off by default; never replaces the post-recording transcript.
    var liveTranscriptionEnabled: Bool {
        didSet { defaults.set(liveTranscriptionEnabled, forKey: Keys.liveTranscriptionEnabled) }
    }

    /// Whether on-device semantic indexing, search, and meeting chat retrieval
    /// are active. On by default: embeddings run fully on-device (Apple's
    /// `NLContextualEmbedding`, no third-party model), and the vectors persist in
    /// the encrypted SwiftData store. Turning it off makes list search fall back
    /// to substring matching and disables the chat retrieval index; it does not
    /// delete existing chunks (use "Clear index" in Settings for that).
    var semanticSearchEnabled: Bool {
        didSet { defaults.set(semanticSearchEnabled, forKey: Keys.semanticSearchEnabled) }
    }

    /// Whether the LLM-generated per-meeting "wiki" is built and used by the
    /// library-wide chat's synthesis path. Unlike `semanticSearchEnabled`, this
    /// is **off by default**: generating articles makes cloud LLM calls (one per
    /// meeting), so it must be an explicit opt-in. When on, articles are generated
    /// after each transcription and backfilled in small batches, and cross-meeting
    /// "synthesis" questions are answered over the articles instead of raw
    /// passages.
    var wikiEnabled: Bool {
        didSet { defaults.set(wikiEnabled, forKey: Keys.wikiEnabled); if wikiEnabled { grantCloudConsent(wikiGenerationProvider, for: .automatic) } }
    }

    /// Whether the opt-in LLM transcription-correction stage runs after fusion,
    /// fixing spelling, punctuation, and misheard words on low- (or unknown-)
    /// confidence segments using the summary AI provider. Off by default — like
    /// `wikiEnabled`, it makes cloud LLM calls per transcription and needs
    /// explicit opt-in. See `LLMTranscriptCorrector`.
    var correctionEnabled: Bool {
        didSet { defaults.set(correctionEnabled, forKey: Keys.correctionEnabled); if correctionEnabled { grantCloudConsent(aiProvider, for: .automatic) } }
    }

    /// Whether a meeting's title is generated automatically after
    /// transcription when the summary provider is a cloud vendor. Off by
    /// default: it sends the whole transcript off the device on every
    /// transcription, which choosing a provider for on-demand summaries does
    /// not imply. The on-device provider is never gated, and an explicit
    /// "regenerate title" always runs. See `AITitleCoordinator`.
    var aiTitleCloudEnabled: Bool {
        didSet { defaults.set(aiTitleCloudEnabled, forKey: Keys.aiTitleCloudEnabled); if aiTitleCloudEnabled { grantCloudConsent(aiProvider, for: .automatic) } }
    }

    /// Whether custom summary templates sync via iCloud key-value storage, so
    /// they survive a device switch. Off by default: it's the first setting
    /// that leaves the device, even though — unlike `wikiEnabled`/
    /// `correctionEnabled` — no cloud LLM call or network request is involved.
    /// Toggling it on reconciles immediately in both directions; toggling it
    /// off clears the iCloud copy rather than leaving it to go stale.
    var templatesSyncEnabled: Bool {
        didSet {
            defaults.set(templatesSyncEnabled, forKey: Keys.templatesSyncEnabled)
            if templatesSyncEnabled {
                reconcileTemplatesWithCloud()
            } else {
                cloudStore.setData(nil, forKey: Self.cloudTemplatesKey)
            }
        }
    }

    /// When on, the recordings UI requires Face ID / Touch ID / passcode once
    /// per foreground session before listing meetings or playing audio. Audio
    /// files are always encrypted at rest by iOS Data Protection regardless
    /// of this toggle. Defaults to on so the secure path is the default.
    var requireAuthForRecordings: Bool {
        didSet { defaults.set(requireAuthForRecordings, forKey: Keys.requireAuthForRecordings) }
    }

    /// When on, the Lock Screen / Dynamic Island Live Activity shows a generic
    /// "Recording…" label instead of the real meeting title, since the Live
    /// Activity is visible to anyone glancing at a locked phone. Defaults to
    /// on so the private option is the default.
    var hideLiveActivityMeetingTitle: Bool {
        didSet {
            defaults.set(hideLiveActivityMeetingTitle, forKey: Keys.hideLiveActivityMeetingTitle)
        }
    }

    /// When on, playback prefers an enhanced copy of each recording — equalized,
    /// level-controlled and loudness-normalized — generated on first use. Off by
    /// default: it changes what the user hears relative to what was recorded, and
    /// it costs a second audio file per recording.
    var playbackEnhancementEnabled: Bool {
        didSet { defaults.set(playbackEnhancementEnabled, forKey: Keys.playbackEnhancementEnabled) }
    }

    private(set) var cloudTranscriptionConsentKeys: Set<String> {
        didSet {
            defaults.set(
                Array(cloudTranscriptionConsentKeys).sorted(),
                forKey: Keys.cloudTranscriptionConsentKeys
            )
        }
    }

    /// Audio is a different kind of content than the text other automatic
    /// features send, so it keeps its own per-destination upload consent and
    /// the two never authorize each other; revoking automatic sending in
    /// Privacy & Cloud clears both (`AppSettings+CloudConsent.swift`).
    func hasCloudTranscriptionConsent(for provider: AIProvider) -> Bool {
        cloudTranscriptionConsentKeys.contains(cloudTranscriptionConsentKey(for: provider))
    }

    func recordCloudTranscriptionConsent(for provider: AIProvider) {
        cloudTranscriptionConsentKeys.insert(cloudTranscriptionConsentKey(for: provider))
    }

    func hasCloudTranscriptionConsent(destination: String) -> Bool {
        cloudTranscriptionConsentKeys.contains(destination)
    }

    func removeCloudTranscriptionConsent(_ destination: String) {
        cloudTranscriptionConsentKeys.remove(destination)
    }

    private func cloudTranscriptionConsentKey(for provider: AIProvider) -> String {
        "\(provider.id)|\(provider.baseURLString)"
    }

    /// Whether the user has opted in to on-device MetricKit diagnostic reports
    /// (crashes + hangs). Off by default: until this is `true`,
    /// `DiagnosticsSubscriber` discards every payload it receives instead of
    /// persisting it, so nothing is captured without explicit consent. Even
    /// when on, nothing leaves the device automatically — reports only leave
    /// via an explicit "Share" action on a specific report.
    var diagnosticReportsConsented: Bool {
        didSet {
            defaults.set(diagnosticReportsConsented, forKey: AppSettingsKeys.diagnosticReportsConsented)
        }
    }

    /// Minimum severity emitted by `AppLog`. Persisted here and pushed to
    /// `AppLog.minimumLevel` so the choice survives relaunches. `.off` disables
    /// all app logging.
    var logLevel: LogLevel {
        didSet {
            defaults.set(logLevel.rawValue, forKey: Keys.logLevel)
            AppLog.minimumLevel = logLevel
        }
    }

    /// The running "log everything for an hour" window, if any. It remembers the
    /// level to go back to; `endVerboseLoggingIfExpired(now:)` restores it.
    /// Kept apart from `logLevel` so a window that outlives the process is
    /// still ended by the next launch instead of leaving debug logging on.
    var verboseLogWindow: VerboseLogWindow? {
        didSet {
            if let window = verboseLogWindow {
                defaults.set(JSONStorage.encode(window), forKey: Keys.verboseLogWindow)
            } else {
                defaults.removeObject(forKey: Keys.verboseLogWindow)
            }
        }
    }

    /// Local-only usage counters (recordings completed, engine/template usage),
    /// shown read-only in the "My Data" screen. Never transmitted anywhere.
    private var usageStats: UsageStats {
        didSet {
            if let data = try? JSONEncoder().encode(usageStats) {
                defaults.set(data, forKey: Keys.usageStats)
            }
        }
    }

    /// Read-aloud provider, voice, model and speed (`ReadAloudPreferences`).
    /// On-device by default, so nothing is sent anywhere until the user picks
    /// a cloud voice in Settings.
    var readAloud: ReadAloudPreferences {
        didSet {
            if let data = try? JSONEncoder().encode(readAloud) {
                defaults.set(data, forKey: Keys.readAloud)
            }
        }
    }

    /// Read-only snapshot for the "My Data" screen.
    var usageStatsSnapshot: UsageStats { usageStats }

    func recordRecordingCompleted() {
        usageStats.recordingsCompleted += 1
    }

    func recordTranscriptionEngineUsed(_ engine: TranscriptionEngine) {
        usageStats.transcriptionEngineUsage[engine.rawValue, default: 0] += 1
    }

    func recordSummaryTemplateUsed(_ templateID: String) {
        usageStats.summaryTemplateUsage[templateID, default: 0] += 1
    }

    /// Clear every local usage counter. Surfaced as "Clear my data" on the
    /// usage insights screen.
    func resetUsageStats() {
        usageStats = UsageStats()
    }

    /// The picked Wiki writer provider; `nil` means "Same as summaries" —
    /// `wikiGenerationProvider` then follows `aiProvider`. Persisting only:
    /// the cloud consent is granted by the settings row that sets this, never
    /// silently here.
    var wikiProviderID: String? {
        didSet {
            if let wikiProviderID {
                defaults.set(wikiProviderID, forKey: Keys.wikiProvider)
            } else {
                defaults.removeObject(forKey: Keys.wikiProvider)
            }
        }
    }

    /// Per-provider chosen Wiki model (rawValue → model id); absent entries
    /// fall back through `wikiGenerationModel`'s rules.
    var wikiModels: [String: String] {
        didSet {
            if let data = try? JSONEncoder().encode(wikiModels) {
                defaults.set(data, forKey: Keys.wikiModels)
            }
        }
    }

    /// Per-provider chosen summary model (rawValue → model id).
    var summaryModels: [String: String] {
        didSet {
            if let data = try? JSONEncoder().encode(summaryModels) {
                defaults.set(data, forKey: Keys.summaryModels)
            }
        }
    }

    /// The chat's reasoning level (`ChatReasoningPreference`); nil is the vendor's default.
    var chatReasoningLevel: AgentReasoningLevel? { didSet { defaults.set(chatReasoningLevel?.rawValue, forKey: Keys.chatReasoningLevel) } }

    /// Per-provider chosen transcription (Whisper) model (rawValue → model id).
    var transcriptionModels: [String: String] {
        didSet {
            if let data = try? JSONEncoder().encode(transcriptionModels) {
                defaults.set(data, forKey: Keys.transcriptionModels)
            }
        }
    }

    /// Summary templates (built-in presets + user-defined). Built-ins are seeded
    /// from `SummaryTemplate.defaultTemplates` and merged on launch.
    var summaryTemplates: [SummaryTemplate] {
        didSet { persistTemplates() }
    }

    /// Id of the template chosen for the most recent summary, used to preselect
    /// the picker. Falls back to the first available template.
    var lastSummaryTemplateID: String {
        didSet { defaults.set(lastSummaryTemplateID, forKey: Keys.lastSummaryTemplate) }
    }

    /// Shared default `UserDefaults` backing `AppSettings` and services that
    /// read settings directly. Resolves to `.standard` outside UI-test runs
    /// and to the isolated UI-test suite when `UI-Testing-ResetDefaults` is set.
    nonisolated static var defaultDefaults: UserDefaults {
        #if DEBUG
        UITestLaunchOptions.settingsDefaults()
        #else
        .standard
        #endif
    }

    init(
        cloudStore: CloudKeyValueStore = CloudSettingsSync.shared,
        defaults: UserDefaults = AppSettings.defaultDefaults,
        credentials: CredentialStore = CredentialStore()
    ) {
        self.cloudStore = cloudStore
        self.defaults = defaults
        self.credentials = credentials
        // An empty stored list is treated as absent: it can only come from a
        // corrupt write, and shipping the app with no providers at all is worse
        // than re-seeding the built-ins.
        let loadedProviders = defaults.decoded([AIProvider].self, forKey: Keys.providers)
            .flatMap { $0.isEmpty ? nil : $0 }
            .map(Self.mergedProviders) ?? AIProvider.defaultProviders
        providers = loadedProviders
        // A fresh install (no stored value yet) defaults to the on-device
        // provider rather than a cloud vendor requiring a key — this is what
        // actually closes invariant I1 for a user who never opens Settings. An
        // existing stored selection, cloud or on-device, is always honored.
        let storedProviderID = defaults.string(forKey: Keys.provider) ?? AIProvider.appleOnDevice.id
        aiProviderID = loadedProviders.contains(where: { $0.id == storedProviderID })
            ? storedProviderID
            : AIProvider.appleOnDevice.id
        let storedTranscriptionProviderID = defaults.string(forKey: Keys.transcriptionProvider)
            ?? AIProvider.openAI.id
        transcriptionProviderID = loadedProviders.contains(where: {
            $0.id == storedTranscriptionProviderID && $0.supportsTranscription
        }) ? storedTranscriptionProviderID : AIProvider.openAI.id
        let resolvedDefaultMode = defaults.enumValue(forKey: Keys.defaultMode, default: TranscriptionMode.onDevice)
        defaultMode = resolvedDefaultMode
        let resolvedDefaultLanguage = defaults.enumValue(forKey: Keys.defaultLanguage, default: MeetingLanguage.autoDetect)
        defaultLanguage = resolvedDefaultLanguage
        micPickup = defaults.enumValue(forKey: Keys.micPickup, default: .wholeRoom)
        // `.standard` (48 kbps mono at the recorder's fixed 24kHz) is transparent
        // for speech, so it is the default rather than `.high`. Users who already
        // picked a tier keep it — they still gain from the fixed sample rate.
        audioQuality = defaults.enumValue(forKey: Keys.audioQuality, default: .standard)
        alwaysUseBuiltInMic = defaults.bool(forKey: Keys.alwaysUseBuiltInMic)
        meetingsSortOrder = defaults.enumValue(forKey: Keys.meetingsSortOrder, default: .dateNewest)
        autoTaggingEnabled = defaults.bool(forKey: Keys.autoTaggingEnabled, default: false)
        liveTranscriptionEnabled = defaults.bool(forKey: Keys.liveTranscriptionEnabled)
        semanticSearchEnabled = defaults.bool(forKey: Keys.semanticSearchEnabled, default: true)
        // Off by default: wiki generation makes paid cloud LLM calls, so it is an
        // explicit opt-in.
        wikiEnabled = defaults.bool(forKey: Keys.wikiEnabled, default: false)
        // Off by default: transcription correction makes paid cloud LLM calls,
        // so it is an explicit opt-in, same as wiki generation.
        correctionEnabled = defaults.bool(forKey: Keys.correctionEnabled, default: false)
        aiTitleCloudEnabled = defaults.bool(forKey: Keys.aiTitleCloudEnabled, default: false)
        // Screenshot automation (fastlane `snapshot`) always forces this off so
        // the recordings lock screen never blocks an unattended UI test run;
        // so does the injected store-open failure, whose recovery actions
        // re-authenticate (`ModelStoreRecoveryViewModel`) and would otherwise
        // stop at a prompt no UI test can answer.
        #if DEBUG
        let unattendedUITestRun = ProcessInfo.processInfo.arguments.contains("UI-Testing-Screenshots")
            || ProcessInfo.processInfo.environment["UI_TESTING_STORE_OPEN_FAILURE_REASON"] != nil
        requireAuthForRecordings = unattendedUITestRun
            ? false
            : defaults.bool(forKey: Keys.requireAuthForRecordings, default: true)
        #else
        requireAuthForRecordings = defaults.bool(forKey: Keys.requireAuthForRecordings, default: true)
        #endif
        hideLiveActivityMeetingTitle = defaults.bool(forKey: Keys.hideLiveActivityMeetingTitle, default: true)
        playbackEnhancementEnabled = defaults.bool(forKey: Keys.playbackEnhancementEnabled)
        pipeline = PipelineSettings(
            defaults: defaults,
            legacyMode: resolvedDefaultMode,
            legacyLanguage: resolvedDefaultLanguage
        )
        cloudTranscriptionConsentKeys = Set(
            defaults.stringArray(forKey: Keys.cloudTranscriptionConsentKeys) ?? []
        )
        diagnosticReportsConsented = defaults.bool(forKey: AppSettingsKeys.diagnosticReportsConsented)
        // Fall back to the environment-derived default (set on `AppLog` at
        // launch) when the user hasn't chosen a level yet.
        let resolvedLogLevel = defaults.enumValue(forKey: Keys.logLevel, default: AppLog.minimumLevel)
        logLevel = resolvedLogLevel
        AppLog.minimumLevel = resolvedLogLevel
        verboseLogWindow = defaults.decoded(VerboseLogWindow.self, forKey: Keys.verboseLogWindow)
        summaryModels = defaults.decoded([String: String].self, forKey: Keys.summaryModels) ?? [:]
        wikiProviderID = defaults.string(forKey: Keys.wikiProvider)
        wikiModels = defaults.decoded([String: String].self, forKey: Keys.wikiModels) ?? [:]
        chatReasoningLevel = ChatReasoningPreference.stored(defaults)
        transcriptionModels = defaults.decoded([String: String].self, forKey: Keys.transcriptionModels) ?? [:]
        usageStats = defaults.decoded(UsageStats.self, forKey: Keys.usageStats) ?? UsageStats()
        readAloud = defaults.decoded(ReadAloudPreferences.self, forKey: Keys.readAloud) ?? ReadAloudPreferences()
        // As with `providers`, an empty stored list re-seeds the built-in presets.
        let loadedTemplates = defaults.decoded([SummaryTemplate].self, forKey: Keys.summaryTemplates)
            .flatMap { $0.isEmpty ? nil : $0 }
            .map(Self.mergedTemplates) ?? SummaryTemplate.defaultTemplates
        summaryTemplates = loadedTemplates
        let storedTemplateID = defaults.string(forKey: Keys.lastSummaryTemplate)
            ?? SummaryTemplate.general.id
        lastSummaryTemplateID = loadedTemplates.contains(where: { $0.id == storedTemplateID })
            ? storedTemplateID
            : (loadedTemplates.first?.id ?? SummaryTemplate.general.id)
        templatesSyncEnabled = defaults.bool(forKey: Keys.templatesSyncEnabled, default: false)

        migrateCloudConsentsIfNeeded()
        // A window that ended while the app was not running ends at launch.
        endVerboseLoggingIfExpired()
        if templatesSyncEnabled {
            reconcileTemplatesWithCloud()
        }
        // Registered last: the closure captures `self` weakly and dispatches
        // back to the main actor, so it must not run before every stored
        // property above has its initial value.
        cloudStore.didChangeExternally = { [weak self] changedKeys in
            guard changedKeys.contains(AppSettings.cloudTemplatesKey) else { return }
            Task { @MainActor in
                guard let self, self.templatesSyncEnabled else { return }
                self.reconcileTemplatesWithCloud()
            }
        }
        credentials.onChange = { [weak self] in
            self?.ensureProviderSelectionsAreUsable()
        }
    }

    private func persistProviders() {
        if let data = try? JSONEncoder().encode(providers) {
            defaults.set(data, forKey: Keys.providers)
        }
    }

    private func persistTemplates() {
        if let data = try? JSONEncoder().encode(summaryTemplates) {
            defaults.set(data, forKey: Keys.summaryTemplates)
        }
    }
}
