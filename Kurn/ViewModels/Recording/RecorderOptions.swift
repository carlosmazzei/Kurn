import Foundation
import KurnCore

/// Recording-preference bundle for `RecorderViewModel.init`, grouping
/// settings-derived options so the initializer doesn't accumulate a
/// parameter per preference.
struct RecorderOptions {
    var micPickup: MicPickup = .wholeRoom
    var audioQuality: AudioQuality = .high
    var alwaysUseBuiltInMic: Bool = false
    var liveTranscriptionEnabled: Bool = false
    var liveTranscriptionModelsConsented: Bool = false
    var largeTransferPolicy: LargeTransferPolicy = .wifiOnly
    var hideLiveActivityMeetingTitle: Bool = true
    var liveTranscriptionModel: FluidAudioLiveModel = .default
    /// Set when a cloud provider transcribes live, in place of the model above.
    var cloudLiveTranscription: CloudLiveTranscription?
}
