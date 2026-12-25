//
//  LiveSpeechSession.swift
//  KurnProviders
//
//  One recording transcribed live by a cloud provider, across however many
//  connections it takes. It decides when to commit, holds the audio the server has
//  not confirmed, so a dropped connection is continued on a new one without losing
//  or repeating speech, and assembles the text. Independent of the provider
//  (`LiveSpeechWire`) and of the socket, which is the app's.
//

import Foundation

public struct LiveSpeechSession: Sendable {
    /// Loudness, relative to the segment so far, that counts as a pause.
    static let pauseLevel = 0.35
    static let replayChunk: TimeInterval = 0.5

    private struct Segment {
        var audio = Data()
        var energy = 0.0
        var isCommitted = false
    }

    private struct Item {
        let id: String
        var text = ""
        var isSettled = false
    }

    private let limits: LiveSpeechLimits
    private let bytesPerSecond: Double
    /// Audio not yet confirmed. The last segment is open.
    private var segments = [Segment()]
    private var committed = ""
    /// Texts not settled, or settled while an earlier one is not, in spoken order.
    private var items: [Item] = []
    /// Named items already in `committed`: anything later about them is not news.
    private var finished: Set<String> = []
    /// After a reconnection the server hears the held audio again; until its text
    /// is as long as what was already shown, it is not news.
    private var shownLength = 0

    public init(sampleRate: Int, limits: LiveSpeechLimits = LiveSpeechLimits()) {
        self.limits = limits
        bytesPerSecond = Double(sampleRate * 2)
    }

    /// Everything transcribed so far.
    public var text: String { items.reduce(committed) { Self.joining($0, $1.text) } }

    /// Whether every commit was answered.
    public var isSettled: Bool { !segments.contains(where: \.isCommitted) }

    /// Unconfirmed audio, all of which a new connection has to hear again.
    public var heldDuration: TimeInterval {
        duration(ofBytes: segments.reduce(0) { $0 + $1.audio.count })
    }

    /// Adds audio and returns the message that sends it.
    public mutating func append(_ audio: Data) -> LiveSpeechMessage {
        let last = segments.count - 1
        let energy = Self.energy(of: audio)
        let previous = segments[last]
        segments[last].audio.append(audio)
        segments[last].energy += energy
        let duration = self.duration(ofBytes: segments[last].audio.count)
        let isPause = Self.level(energy, audio.count) <= Self.pauseLevel * Self.level(previous.energy, previous.audio.count)
        let commits = duration >= limits.maximumSegment || (duration >= limits.preferredSegment && isPause)
        if commits { closeSegment() }
        return message(audio, commit: commits)
    }

    /// Commits what is left at the end of the recording, or nil when nothing is.
    public mutating func close() -> LiveSpeechMessage? {
        guard !segments[segments.count - 1].audio.isEmpty else { return nil }
        let silence = Data(count: Int(limits.closingSilence * bytesPerSecond / 2) * 2)
        segments[segments.count - 1].audio.append(silence)
        closeSegment()
        return message(silence, commit: true)
    }

    /// Starts over on a new connection: the messages that send the unconfirmed
    /// audio again, with its commits.
    public mutating func replay() -> [LiveSpeechMessage] {
        shownLength = max(shownLength, text.count)
        items = []
        let size = Int(Self.replayChunk * bytesPerSecond / 2) * 2
        return segments.flatMap { segment -> [LiveSpeechMessage] in
            let bytes = [UInt8](segment.audio)
            return stride(from: 0, to: bytes.count, by: size).map { start in
                let end = min(start + size, bytes.count)
                return message(Data(bytes[start..<end]), commit: segment.isCommitted && end == bytes.count)
            }
        }
    }

    /// Applies a server event and returns the whole text when there is more of it to show.
    public mutating func receive(_ event: LiveSpeechEvent) -> String? {
        switch event {
        case .opened(let id):
            _ = index(of: id)
            return nil
        case .partial(let text, let id):
            guard let index = index(of: id) else { return nil }
            items[index].text = text
        case .addition(let text, let id):
            guard let index = index(of: id) else { return nil }
            items[index].text += text
        case .committed(let text, let id):
            guard let index = index(of: id) else { return nil }
            items[index].text = text
            items[index].isSettled = true
            while items.first?.isSettled == true { settleFirst() }
        case .started, .failed, .other:
            return nil
        }
        guard text.count >= shownLength else { return nil }
        shownLength = 0
        return text
    }

    /// Where an item's text goes, making room for one not seen before; nil when it
    /// is already settled for good.
    private mutating func index(of id: String) -> Int? {
        guard !finished.contains(id) else { return nil }
        if let index = items.firstIndex(where: { $0.id == id && !$0.isSettled }) { return index }
        items.append(Item(id: id))
        return items.count - 1
    }

    private mutating func settleFirst() {
        let item = items.removeFirst()
        committed = Self.joining(committed, item.text)
        if !item.id.isEmpty { finished.insert(item.id) }
        if segments[0].isCommitted {
            segments.removeFirst()
        } else {
            // The server committed on its own: what it heard is settled.
            segments[0] = Segment()
        }
    }

    private func message(_ audio: Data, commit: Bool) -> LiveSpeechMessage {
        LiveSpeechMessage(audio: audio, duration: duration(ofBytes: audio.count), commit: commit)
    }

    private func duration(ofBytes count: Int) -> TimeInterval { Double(count) / bytesPerSecond }

    private mutating func closeSegment() {
        segments[segments.count - 1].isCommitted = true
        segments.append(Segment())
    }

    private static func joining(_ first: String, _ second: String) -> String {
        let next = second.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = first.last, let start = next.first else { return first.isEmpty ? next : first }
        // Chinese and Japanese are not spaced.
        return isIdeographic(last) || isIdeographic(start) ? first + next : first + " " + next
    }

    private static func isIdeographic(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x3000...0x9FFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }
    }

    private static func energy(of audio: Data) -> Double {
        audio.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count - 1, by: 2).reduce(0.0) { sum, offset in
                let sample = Double(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)))
                return sum + sample * sample
            }
        }
    }

    private static func level(_ energy: Double, _ byteCount: Int) -> Double {
        byteCount > 0 ? (energy / Double(byteCount / 2)).squareRoot() : 0
    }
}
