//
//  EnergyVAD.swift
//  Kurn
//
//  The default voice-activity stage. It reports the whole clip as one speech
//  region, so no audio is removed before transcription: cutting on an energy
//  threshold dropped quiet speech and did not lower WER on the public meeting
//  clips (see CLAUDE.md, "Transcription pipeline"). The FluidAudio VAD is the
//  engine that removes silence.
//
//  `speechFrameRanges(...)` is the gap-detection state machine the heuristic
//  `SpeakerDiarizer` runs over its own frames.
//

import AVFoundation
import Foundation
import KurnCore

actor EnergyVAD: VoiceActivityDetecting {

    /// Tunables of the heuristic diarizer's segmentation.
    static let frameDuration: TimeInterval = 0.1   // 100 ms frames
    static let silenceFloorDBFS: Float = -40       // below this is "silence"
    static let minSilenceFrames = 5                // 0.5 s gap splits regions
    static let minRegionFrames = 2                 // ignore < 200 ms blips

    /// One region covering the whole clip.
    func detectSpeech(url: URL) async -> [SpeechRegion] {
        let duration = (try? await AVURLAsset(url: url).load(.duration)).map(CMTimeGetSeconds) ?? 0
        return [SpeechRegion(start: 0, end: max(0, duration))]
    }

    /// The gap-detection state machine: turn a per-frame dBFS series into speech
    /// frame-index ranges `[start, end]` (inclusive), dropping sub-`minRegionFrames`
    /// blips. Pure and `static`; `SpeakerDiarizer` runs it over its own frames.
    static func speechFrameRanges(
        dbfs: [Float],
        silenceFloor: Float = EnergyVAD.silenceFloorDBFS,
        minSilenceFrames: Int = EnergyVAD.minSilenceFrames,
        minRegionFrames: Int = EnergyVAD.minRegionFrames
    ) -> [(start: Int, end: Int)] {
        var ranges: [(start: Int, end: Int)] = []
        var inSpeech = false
        var regionStart = 0
        var silentRun = 0

        for (i, value) in dbfs.enumerated() {
            let isSpeech = value > silenceFloor
            if isSpeech {
                if !inSpeech {
                    inSpeech = true
                    regionStart = i
                }
                silentRun = 0
            } else if inSpeech {
                silentRun += 1
                if silentRun >= minSilenceFrames {
                    ranges.append((regionStart, i - silentRun))
                    inSpeech = false
                    silentRun = 0
                }
            }
        }
        if inSpeech {
            ranges.append((regionStart, dbfs.count - 1))
        }
        return ranges.filter { $0.end - $0.start + 1 >= minRegionFrames }
    }
}
