//
//  WholeClipVAD.swift
//  Kurn
//
//  The `.none` VAD; reports the whole clip so nothing is removed before transcription.
//

import AVFoundation
import Foundation
import KurnCore

actor WholeClipVAD: VoiceActivityDetecting {

    /// One region covering the whole clip.
    func detectSpeech(url: URL) async -> [SpeechRegion] {
        let duration = (try? await AVURLAsset(url: url).load(.duration)).map(CMTimeGetSeconds) ?? 0
        return [SpeechRegion(start: 0, end: max(0, duration))]
    }
}
