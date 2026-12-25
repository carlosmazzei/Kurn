//
//  CaptureSettings.swift
//  Kurn
//
//  The recording preferences, split out of `AppSettings`: microphone pickup
//  and choice, the encoder bit rate, the live transcription preview and
//  whether the Live Activity and Watch hide the meeting title.
//  `AppSettings.capture` owns the one instance, under the same `UserDefaults`
//  keys as before.
//

import Foundation
import KurnCore
import Observation

@MainActor
@Observable
final class CaptureSettings {
    private typealias Keys = AppSettings.Keys

    let defaults: UserDefaults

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

    /// Opt-in live transcription during recording. Off by default; its text is
    /// saved only where a recording has no transcript.
    var liveTranscriptionEnabled: Bool {
        didSet { defaults.set(liveTranscriptionEnabled, forKey: Keys.liveTranscriptionEnabled) }
    }

    /// The cloud model chosen for live transcription, nil for the on-device one,
    /// and the destination the person allowed it to send audio to. Read through
    /// `AppSettings.activeCloudLiveModel`, which checks both.
    var cloudLiveModel: CloudLiveModel? {
        didSet { defaults.set(cloudLiveModel?.rawValue, forKey: Keys.cloudLiveModel) }
    }
    var cloudLiveDestination: String? {
        didSet { defaults.set(cloudLiveDestination, forKey: Keys.cloudLiveDestination) }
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

    init(defaults: UserDefaults) {
        self.defaults = defaults
        micPickup = defaults.enumValue(forKey: Keys.micPickup, default: .wholeRoom)
        // `.standard` (48 kbps mono at the recorder's fixed 24kHz) is transparent
        // for speech, so it is the default rather than `.high`. Users who already
        // picked a tier keep it — they still gain from the fixed sample rate.
        audioQuality = defaults.enumValue(forKey: Keys.audioQuality, default: .standard)
        alwaysUseBuiltInMic = defaults.bool(forKey: Keys.alwaysUseBuiltInMic)
        liveTranscriptionEnabled = defaults.bool(forKey: Keys.liveTranscriptionEnabled)
        cloudLiveModel = defaults.string(forKey: Keys.cloudLiveModel).flatMap(CloudLiveModel.init(rawValue:))
        cloudLiveDestination = defaults.string(forKey: Keys.cloudLiveDestination)
        hideLiveActivityMeetingTitle = defaults.bool(forKey: Keys.hideLiveActivityMeetingTitle, default: true)
    }
}
