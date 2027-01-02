//
//  UITestLaunchOptions.swift
//  Kurn
//
//  Launch arguments only the UI test flows pass. `#if DEBUG` only, compiled
//  out of Release, like the "UI-Testing-Screenshots" seam in `KurnApp`.
//

#if DEBUG
import os
import UIKit

enum UITestLaunchOptions {
    /// Turns off UIKit animations — sheet presentation, navigation pushes,
    /// swipe-action reveals. A tap that lands while one of them is still
    /// running is silently dropped, which is the commonest source of a flow
    /// failing later on an unrelated "element missing"; without them each
    /// transition also stops costing its animation time.
    static let disableAnimations = "UI-Testing-DisableAnimations"
    /// Switches `AppSettings` onto a dedicated UI-testing `UserDefaults` suite
    /// and clears only that suite before launch, so flow tests start from a
    /// fresh install without wiping a developer installation's standard defaults.
    static let resetDefaults = "UI-Testing-ResetDefaults"
    static let isolatedDefaultsSuiteName = "com.kurn.ui-testing-defaults"
    /// Pins the app to `accessibilityExtraExtraExtraLarge` (AX5) via UIKit's
    /// preferred content size category launch argument (U0.2).
    static let accessibilityContentSize = "UI-Testing-AX5"
    /// Pins the app to the standard `large` Dynamic Type category so default-size
    /// baseline runs never inherit a simulator's leftover text size (U0.1).
    static let defaultContentSize = "UI-Testing-DefaultDynamicType"
    /// Keeps a confirmation that leaves on its own on screen long enough to be
    /// checked: on a slow runner one look at the screen can outlast it.
    static let holdConfirmations = "UI-Testing-HoldConfirmations"
    private static let contentSizeKey = "-UIPreferredContentSizeCategoryName"
    private static let ax5Value = UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
    private static let defaultValue = UIContentSizeCategory.large.rawValue

    @MainActor
    static func apply(arguments: [String] = ProcessInfo.processInfo.arguments) {
        if arguments.contains(disableAnimations) {
            UIView.setAnimationsEnabled(false)
        }
        if arguments.contains(resetDefaults) {
            UserDefaults().removePersistentDomain(forName: isolatedDefaultsSuiteName)
        }
        if arguments.contains(accessibilityContentSize), !arguments.contains(contentSizeKey) {
            UserDefaults.standard.set(ax5Value, forKey: "UIPreferredContentSizeCategoryName")
        } else if arguments.contains(defaultContentSize), !arguments.contains(contentSizeKey) {
            UserDefaults.standard.set(defaultValue, forKey: "UIPreferredContentSizeCategoryName")
        }
    }

    static func settingsDefaults(arguments: [String] = ProcessInfo.processInfo.arguments) -> UserDefaults {
        guard arguments.contains(resetDefaults),
              let suite = UserDefaults(suiteName: isolatedDefaultsSuiteName) else {
            return .standard
        }
        suite.addSuite(named: UserDefaults.argumentDomain)
        return suite
    }

    /// The app's settings for a UI test launch. The Ask review needs a provider
    /// that can chat, so it gets a fake key held in memory and the on-request
    /// grant: the real Keychain is untouched, and `ProviderFactory` reads only
    /// that one, so nothing can be sent with the fake key.
    @MainActor
    static func makeSettings(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppSettings {
        let defaults = settingsDefaults(arguments: arguments)
        // A list of its own per launch, like the defaults: one test's terms never reach the next.
        let glossary = arguments.contains(resetDefaults)
            ? GlossaryStore(file: GlossaryFile(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("UITestGlossary-\(UUID().uuidString)", isDirectory: true)))
            : GlossaryStore()
        guard arguments.contains("UI-Testing-AskReview") else {
            return AppSettings(defaults: defaults, glossary: glossary)
        }
        let settings = AppSettings(defaults: defaults, credentials: CredentialStore(keychain: AskReviewKeychain()), glossary: glossary)
        settings.chooseChatProvider(.anthropic)
        return settings
    }

    /// A recorder whose microphone reads as denied until the app has been in
    /// the background, as if the person had allowed it in Settings. After that
    /// the real permission decides.
    @MainActor
    static func recorderWithDeniedMicrophone(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> AudioRecorderService? {
        guard arguments.contains("UI-Testing-MicrophoneDenied") else { return nil }
        return AudioRecorderService(
            microphonePermission: {
                guard MicrophoneGrantedInSettings.shared.isGranted else { return false }
                return await AudioRecorderService.systemMicrophonePermission()
            },
            hasMicrophoneAccess: { MicrophoneGrantedInSettings.shared.isGranted }
        )
    }

    @MainActor
    static func modelDownloads(arguments: [String] = ProcessInfo.processInfo.arguments) -> ModelDownloadController? {
        guard arguments.contains("UI-Testing-PresetDownloads") else { return nil }
        let holdsFirstStep = arguments.contains("UI-Testing-HoldFirstPresetDownload")
        return ModelDownloadController(
            downloader: { set, _, onProgress in
                onProgress(.init(fractionCompleted: 0.5, phase: .downloading))
                if set == .fluidAudioDiarization(.nemotron3) || (holdsFirstStep && set == .fluidAudioASR(.nemotronUnified)) {
                    try await Task.sleep(for: .seconds(3_600))
                }
            },
            isFluidAudioASRInstalled: { _ in false },
            isFluidAudioDiarizationInstalled: { _ in false }
        )
    }
}

/// Turns true the first time the app goes to the background.
private final class MicrophoneGrantedInSettings: Sendable {
    static let shared = MicrophoneGrantedInSettings()
    private let granted = OSAllocatedUnfairLock(initialState: false)

    var isGranted: Bool { granted.withLock { $0 } }

    private init() {
        _ = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
        ) { [granted] _ in granted.withLock { $0 = true } }
    }
}

/// Answers every account with the same fake key and stores nothing.
private final class AskReviewKeychain: KeychainAccessing {
    func get(_ account: String) -> KeychainReadOutcome { .found("ui-testing-fake-key") }
    func set(_ value: String, for account: String) -> KeychainWriteOutcome { .success }
    func delete(_ account: String) -> KeychainWriteOutcome { .success }
    func deleteAll() -> KeychainWriteOutcome { .success }
}
#endif
