//
//  EnergySilenceFloor.swift
//  KurnCore
//
//  The level below which the energy VAD calls a frame silence, derived from the
//  recording's own frame levels.
//
//  A fixed floor assumes every recording is made at the same level. A meeting
//  captured quietly has most of its speech under -40 dBFS, so a fixed -40 dBFS
//  floor drops the speech with the silence: on four 5-minute AMI Mix-Headset
//  clips it missed 62-85% of the annotated speech on three of them. The floor
//  here sits just above the recording's background level and keeps that speech.
//

import Foundation

public enum EnergySilenceFloor {

    /// The floor never rises above this, so a loud recording is treated as it
    /// was with the fixed floor.
    public static let highest: Float = -40

    /// The floor never falls below this: digital silence measures -160 dBFS and
    /// would otherwise drag the floor under any real background.
    public static let lowest: Float = -70

    /// How far above the background level (the 10th-percentile frame) the floor sits.
    public static let backgroundMargin: Float = 6

    /// How far the loud level (the 95th-percentile frame) must stand over the
    /// 10th-percentile frame for that frame to be background. A narrower spread
    /// means the recording has no pauses and its 10th percentile is speech.
    public static let speechOverBackground: Float = 15

    /// How far below the loud level the floor sits in a recording with no pauses.
    public static let loudRange: Float = 25

    /// The silence floor in dBFS for a series of per-frame levels in dBFS.
    public static func floor(frameLevels: [Float]) -> Float {
        guard !frameLevels.isEmpty else { return highest }
        let sorted = frameLevels.sorted()
        let background = percentile(0.10, of: sorted)
        let loud = percentile(0.95, of: sorted)
        // Only one bound applies. Taking the lower of the two put the floor
        // under a background 20-25 dB below the speech, so the pauses counted
        // as speech and the clip came back as one region.
        let level = loud - background >= speechOverBackground
            ? background + backgroundMargin
            : loud - loudRange
        return max(lowest, min(highest, level))
    }

    private static func percentile(_ fraction: Float, of sorted: [Float]) -> Float {
        sorted[min(sorted.count - 1, Int(Float(sorted.count) * fraction))]
    }
}
