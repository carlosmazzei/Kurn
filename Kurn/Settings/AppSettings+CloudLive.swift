//
//  AppSettings+CloudLive.swift
//  Kurn
//
//  Live transcription by a cloud provider: it sends the audio as it is spoken, so
//  it has a permission of its own, for one destination, apart from the upload of
//  finished recordings. Without that permission or the provider's key there is
//  no cloud live transcription, whatever was chosen.
//

import Foundation
import KurnCore

extension AppSettings {
    /// Every provider that offers live transcription, with or without a key.
    var cloudLiveProviders: [AIProvider] { providers.filter { !$0.liveTranscriptionModels.isEmpty } }

    /// The ones that can be chosen now.
    var usableCloudLiveProviders: [AIProvider] { cloudLiveProviders.filter { credentials.isUsable($0) } }

    /// The provider allowed to receive the audio of recordings while they are made.
    var allowedCloudLiveProvider: AIProvider? {
        usableCloudLiveProviders.first { cloudConsentDestination(for: $0) == capture.cloudLiveDestination }
    }

    /// The cloud model that will transcribe the next recording live, if any.
    var activeCloudLiveModel: CloudLiveModel? {
        capture.cloudLiveModel.flatMap { allowedCloudLiveProvider?.liveTranscriptionModels.contains($0) == true ? $0 : nil }
    }

    var liveTranscriptionEngine: LiveTranscriptionEngine {
        activeCloudLiveModel.map(LiveTranscriptionEngine.cloud) ?? .onDevice(pipeline.fluidAudioLiveModel)
    }

    /// What the Transcription screen says beside the live row. A cloud model is
    /// named, since the audio leaves the device.
    var liveTranscriptionStatus: String {
        guard capture.liveTranscriptionEnabled else { return NSLocalizedString("common.off", comment: "Off") }
        guard let model = activeCloudLiveModel else { return NSLocalizedString("common.on", comment: "On") }
        return String(format: NSLocalizedString("settings.live_cloud.option", comment: "Name of a cloud live model"), model.displayName)
    }

    var cloudLiveTranscription: CloudLiveTranscription? {
        guard let model = activeCloudLiveModel, let provider = allowedCloudLiveProvider else { return nil }
        return CloudLiveTranscription(provider: provider, model: model, transferPolicy: pipeline.largeTransferPolicy)
    }

    /// The person agreed to send the audio of their recordings to `provider`
    /// while recording.
    func allowCloudLive(_ model: CloudLiveModel, provider: AIProvider) {
        capture.cloudLiveModel = model
        capture.cloudLiveDestination = cloudConsentDestination(for: provider)
        capture.liveTranscriptionEnabled = true
    }

    /// Back to the on-device model; the permission goes with the choice.
    func clearCloudLive() {
        capture.cloudLiveModel = nil
        capture.cloudLiveDestination = nil
    }

    /// Withdrawn, or no longer possible: live transcription turns off rather than
    /// switch engines unasked.
    func stopCloudLive() {
        guard capture.cloudLiveModel != nil else { return }
        clearCloudLive()
        capture.liveTranscriptionEnabled = false
    }
}
