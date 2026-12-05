//
//  EnergySilenceFloorTests.swift
//  KurnCoreTests
//
//  The energy VAD's silence floor follows the recording's own level.
//

import Foundation
import Testing
@testable import KurnCore

struct EnergySilenceFloorTests {

    /// `count` frames at `level` dBFS.
    private func frames(_ level: Float, _ count: Int) -> [Float] {
        [Float](repeating: level, count: count)
    }

    @Test func aLoudRecordingKeepsTheFixedFloor() {
        // Background at -45, speech at -15: neither bound falls under -40.
        let levels = frames(-45, 40) + frames(-15, 60)
        #expect(EnergySilenceFloor.floor(frameLevels: levels) == -40)
    }

    @Test func aQuietRecordingLowersTheFloorUnderItsSpeech() {
        // Speech at -50 dBFS is under the fixed floor; background is at -80.
        let levels = frames(-80, 40) + frames(-50, 60)
        let floor = EnergySilenceFloor.floor(frameLevels: levels)
        #expect(floor < -50)
        #expect(floor > -80)
    }

    @Test func theFloorSitsJustAboveTheBackground() {
        let levels = frames(-66, 40) + frames(-30, 60)
        #expect(EnergySilenceFloor.floor(frameLevels: levels) == -60)
    }

    @Test func digitalSilenceDoesNotDragTheFloorDown() {
        let levels = frames(-160, 40) + frames(-20, 60)
        #expect(EnergySilenceFloor.floor(frameLevels: levels) == EnergySilenceFloor.lowest)
    }

    @Test func aQuietRecordingWithoutPausesKeepsItsSpeech() {
        // No background frames at all: the 10th percentile is speech, so only
        // the distance from the loud level keeps the floor under it.
        let levels = frames(-52, 50) + frames(-45, 50)
        #expect(EnergySilenceFloor.floor(frameLevels: levels) < -52)
    }

    @Test func aNoisyBackgroundStaysUnderTheFloor() {
        // Background 20 dB under the speech: the floor must stay above it, or
        // every pause counts as speech.
        let levels = frames(-50, 40) + frames(-30, 60)
        #expect(EnergySilenceFloor.floor(frameLevels: levels) == -44)
    }

    @Test func anEmptySeriesUsesTheFixedFloor() {
        #expect(EnergySilenceFloor.floor(frameLevels: []) == EnergySilenceFloor.highest)
    }
}
