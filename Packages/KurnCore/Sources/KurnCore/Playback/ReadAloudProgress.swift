//
//  ReadAloudProgress.swift
//  KurnCore
//
//  The two things the read-aloud bar can state truthfully: how much of the
//  text has been read, and how long the listener has been waiting or
//  listening. Audio is synthesized one chunk at a time, so there is no total
//  duration to show and no progress for a request in flight.
//

import Foundation

public enum ReadAloudProgress {
    /// The share of the whole text read so far (0...1), weighing each chunk by
    /// its length. `within` is how far into chunk `index` playback is.
    public static func fraction(chunkLengths: [Int], index: Int, within: Double) -> Double {
        let total = chunkLengths.reduce(0, +)
        guard total > 0, chunkLengths.indices.contains(index) else { return 0 }
        let part = within.isFinite ? min(max(within, 0), 1) : 0
        let done = Double(chunkLengths[..<index].reduce(0, +)) + part * Double(chunkLengths[index])
        return min(done / Double(total), 1)
    }
}

/// Counts the seconds spent waiting for audio (restarting with every wait) and
/// the seconds spent listening (kept across pauses and waits).
public struct ReadAloudClock: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case idle, waiting, listening, paused
    }

    private var state: State = .idle
    private var since = Date.distantPast
    private var listened: TimeInterval = 0

    public init() {}

    public mutating func enter(_ next: State, at date: Date) {
        guard next != state else { return }
        if state == .listening { listened += max(0, date.timeIntervalSince(since)) }
        if next == .idle { listened = 0 }
        state = next
        since = date
    }

    /// The current wait while waiting, otherwise the time listened.
    public func elapsed(at date: Date) -> TimeInterval {
        let running = max(0, date.timeIntervalSince(since))
        switch state {
        case .idle: return 0
        case .waiting: return running
        case .listening: return listened + running
        case .paused: return listened
        }
    }
}
