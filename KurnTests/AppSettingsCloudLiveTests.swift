//
//  AppSettingsCloudLiveTests.swift
//  KurnTests
//
//  Audio leaves the device while recording only under a permission for that
//  destination, and stops when the permission or the key goes.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct AppSettingsCloudLiveTests {
    private func makeSettings(suite: String = "kurn-cloud-live-\(UUID().uuidString)", keys: [String: String] = [AIProvider.elevenLabs.keychainAccount: "key"]) -> AppSettings {
        let settings = AppSettings(
            defaults: UserDefaults(suiteName: suite) ?? .standard,
            credentials: CredentialStore(keychain: LiveKeychain(keys))
        )
        return settings
    }

    @Test func liveTranscriptionStaysOnDeviceUntilTheCloudIsAllowed() {
        let settings = makeSettings()
        #expect(settings.liveTranscriptionEngine == .onDevice(.automatic))
        settings.capture.cloudLiveModel = .scribeV2Realtime
        #expect(settings.cloudLiveTranscription == nil)
        #expect(settings.liveTranscriptionEngine == .onDevice(.automatic))
    }

    @Test func uploadingFinishedRecordingsDoesNotAllowLiveAudio() {
        let settings = makeSettings()
        settings.recordCloudTranscriptionConsent(for: .elevenLabs)
        settings.capture.cloudLiveModel = .scribeV2Realtime
        #expect(settings.activeCloudLiveModel == nil)
        settings.allowCloudLive(.scribeV2Realtime, provider: .openAI)
        #expect(settings.activeCloudLiveModel == nil)
    }

    @Test func allowingItIsRememberedForThatDestinationOnly() {
        let suite = "kurn-cloud-live-\(UUID().uuidString)"
        let settings = makeSettings(suite: suite)
        settings.allowCloudLive(.scribeV3Live, provider: .elevenLabs)
        #expect(settings.capture.liveTranscriptionEnabled)
        #expect(settings.liveTranscriptionEngine == .cloud(.scribeV3Live))
        #expect(settings.cloudLiveTranscription?.provider.id == AIProvider.elevenLabs.id)
        #expect(!settings.hasCloudTranscriptionConsent(for: .elevenLabs))
        #expect(settings.cloudConsentDestinationsForDisplay.contains(settings.cloudConsentDestination(for: .elevenLabs)))
        #expect(makeSettings(suite: suite).activeCloudLiveModel == .scribeV3Live)
        #expect(PrivacyCloudCopy.features(using: .elevenLabs, settings: settings) == [PrivacyCloudCopy.text("feature.live")])
    }

    @Test func theStatusNamesOnlyACloudModel() {
        let settings = makeSettings()
        #expect(settings.liveTranscriptionStatus == NSLocalizedString("common.off", comment: ""))
        settings.capture.liveTranscriptionEnabled = true
        #expect(settings.liveTranscriptionStatus == NSLocalizedString("common.on", comment: ""))
        settings.allowCloudLive(.scribeV3Live, provider: .elevenLabs)
        #expect(settings.liveTranscriptionStatus.contains(CloudLiveModel.scribeV3Live.displayName))
    }

    @Test func withdrawingAudioTurnsItOff() {
        let settings = makeSettings()
        settings.allowCloudLive(.scribeV2Realtime, provider: .elevenLabs)
        settings.revokeAllCloudConsent(settings.cloudConsentDestination(for: .elevenLabs))
        #expect(settings.activeCloudLiveModel == nil)
        #expect(settings.capture.cloudLiveDestination == nil)
        #expect(!settings.capture.liveTranscriptionEnabled)
    }

    @Test func withdrawingAnotherDestinationChangesNothing() {
        let settings = makeSettings()
        settings.allowCloudLive(.scribeV2Realtime, provider: .elevenLabs)
        settings.revokeAllCloudConsent(settings.cloudConsentDestination(for: .openAI))
        #expect(settings.activeCloudLiveModel == .scribeV2Realtime)
    }

    @Test func onlyProvidersWithLiveModelsAreOffered() {
        let settings = makeSettings()
        #expect(Set(settings.cloudLiveProviders.map(\.id)) == [AIProvider.elevenLabs.id, AIProvider.openAI.id])
        #expect(AIProvider.groq.liveTranscriptionModels.isEmpty)
        #expect(settings.usableCloudLiveProviders.map(\.id) == [AIProvider.elevenLabs.id])
        #expect(settings.allowedCloudLiveProvider == nil)
        #expect(makeSettings(keys: [:]).usableCloudLiveProviders.isEmpty)
    }

    @Test func allowingOneProviderDoesNotAllowAnother() {
        let settings = makeSettings(keys: [
            AIProvider.elevenLabs.keychainAccount: "key", AIProvider.openAI.keychainAccount: "key"
        ])
        settings.allowCloudLive(.gptLiveTranscribe, provider: .openAI)
        #expect(settings.liveTranscriptionEngine == .cloud(.gptLiveTranscribe))
        #expect(settings.allowedCloudLiveProvider?.id == AIProvider.openAI.id)
        settings.capture.cloudLiveModel = .scribeV2Realtime
        #expect(settings.activeCloudLiveModel == nil)
    }

    @Test func thePermissionStatesEachModelsTraffic() {
        #expect(CloudLiveModel.scribeV2Realtime.megabytesPerHour == 150)
        #expect(CloudLiveModel.gptLiveTranscribe.megabytesPerHour == 230)
    }

    @Test func removingTheKeyTurnsItOff() {
        let settings = makeSettings()
        settings.allowCloudLive(.scribeV2Realtime, provider: .elevenLabs)
        settings.credentials.saveKey("", for: .elevenLabs)
        #expect(settings.capture.cloudLiveModel == nil)
        #expect(!settings.capture.liveTranscriptionEnabled)
    }

    @Test func theSwitchNeedsNoDownloadWhileTheCloudIsChosen() {
        let settings = makeSettings()
        let downloads = ModelDownloadController()
        settings.allowCloudLive(.scribeV2Realtime, provider: .elevenLabs)
        downloads.setLiveTranscriptionEnabled(false, settings: settings)
        #expect(!settings.capture.liveTranscriptionEnabled)
        downloads.setLiveTranscriptionEnabled(true, settings: settings)
        #expect(settings.capture.liveTranscriptionEnabled)
        #expect(!downloads.showingASRConsent)
    }

    @Test func choosingAnOnDeviceModelEndsThePermission() {
        let settings = makeSettings()
        settings.allowCloudLive(.scribeV2Realtime, provider: .elevenLabs)
        FluidAudioModelSelection.live(.automatic, enable: false).apply(settings: settings)
        #expect(settings.liveTranscriptionEngine == .onDevice(.automatic))
        #expect(settings.capture.cloudLiveDestination == nil)
    }
}
