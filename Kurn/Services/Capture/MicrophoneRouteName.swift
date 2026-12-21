//
//  MicrophoneRouteName.swift
//  Kurn
//
//  The user-facing name of the input the audio session is routed to, split
//  out of `RecorderViewModel`: read live from `AVAudioSession`, with a
//  localized name for routes that report only their port-type id.
//

import AVFoundation
import Foundation

@MainActor
enum MicrophoneRouteName {
    /// Name of the input the session is currently routed to, for the
    /// recorder's "Recording · <mic>" status line. Read live from the audio
    /// session — it changes with route switches the same way capture does.
    static var current: String? {
        guard let input = AVAudioSession.sharedInstance().currentRoute.inputs.first else { return nil }
        // `portName` is the user-facing route label, but some routes report
        // the raw port-type id in it ("MicrophoneBuiltIn" on the simulator) —
        // those get a localized name instead of echoing the id.
        if !input.portName.isEmpty, input.portName != input.portType.rawValue {
            return input.portName
        }
        return localizedName(for: input.portType) ?? (input.portName.isEmpty ? nil : input.portName)
    }

    /// Localized stand-in for routes whose `portName` is just the type id.
    static func localizedName(for portType: AVAudioSession.Port) -> String? {
        switch portType {
        case .builtInMic:
            return NSLocalizedString("recorder.mic.builtin", comment: "Built-in microphone")
        case .bluetoothHFP, .bluetoothLE:
            return NSLocalizedString("recorder.mic.bluetooth", comment: "Bluetooth microphone")
        case .headsetMic:
            return NSLocalizedString("recorder.mic.headset", comment: "Headset microphone")
        case .usbAudio:
            return NSLocalizedString("recorder.mic.usb", comment: "USB microphone")
        default:
            return nil
        }
    }
}
