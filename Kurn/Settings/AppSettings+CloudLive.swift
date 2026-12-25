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
    /// The provider that offers live transcription, whether or not it has a key.
    var cloudLiveProvider: AIProvider? { providers.first { $0.kind == .elevenLabs } }

    /// The cloud model that will transcribe the next recording live, if any.
    var activeCloudLiveModel: CloudLiveModel? {
        guard let model = capture.cloudLiveModel, let provider = cloudLiveProvider,
              capture.cloudLiveDestination == cloudConsentDestination(for: provider),
              credentials.isUsable(provider) else { return nil }
        return model
    }

    var liveTranscriptionEngine: LiveTranscriptionEngine {
        activeCloudLiveModel.map(LiveTranscriptionEngine.cloud) ?? .onDevice(pipeline.fluidAudioLiveModel)
    }

    var cloudLiveTranscription: CloudLiveTranscription? {
        guard let model = activeCloudLiveModel, let provider = cloudLiveProvider else { return nil }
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
