//
//  TranscriptSegmentsCache.swift
//  Kurn
//
//  `Transcript.segments` is a computed property over JSON `Data`, and views,
//  filters and backfills read it many times per second (a playing transcript
//  re-reads it on every 10 Hz player tick). This keeps the decoded outcome per
//  transcript so the JSON is parsed once per stored value instead of once per
//  read. An entry is only served while the bytes it was decoded from equal the
//  bytes currently stored, so it can never return stale segments.
//
//  Memory only and rebuildable: nothing leaves the encrypted store, and
//  `NSCache` drops entries under memory pressure.
//

import Foundation
import KurnCore

final class TranscriptSegmentsCache: @unchecked Sendable {
    static let shared = TranscriptSegmentsCache()

    private final class Entry {
        let data: Data
        let outcome: JSONDecodeOutcome<[TranscriptSegment]>
        private let lock = NSLock()
        private var cachedPlainText: String?

        init(data: Data, outcome: JSONDecodeOutcome<[TranscriptSegment]>) {
            self.data = data
            self.outcome = outcome
        }

        var plainText: String {
            lock.lock()
            defer { lock.unlock() }
            if let cachedPlainText { return cachedPlainText }
            let text = TranscriptSegmentsCache.plainText(of: outcome.decodedValue ?? [])
            cachedPlainText = text
            return text
        }
    }

    typealias Decode = @Sendable (Data) -> JSONDecodeOutcome<[TranscriptSegment]>

    private let cache = NSCache<NSUUID, Entry>()
    private let decode: Decode

    /// `costLimit` bounds the stored source bytes; decoded values scale with them.
    init(
        costLimit: Int = 48 * 1024 * 1024,
        decode: @escaping Decode = { JSONStorage.decodeAuthoritative([TranscriptSegment].self, from: $0) }
    ) {
        cache.totalCostLimit = costLimit
        self.decode = decode
    }

    func outcome(for id: UUID, data: Data) -> JSONDecodeOutcome<[TranscriptSegment]> {
        entry(for: id, data: data).outcome
    }

    /// One `Speaker: text` line per segment, built once per stored value.
    func plainText(for id: UUID, data: Data) -> String {
        entry(for: id, data: data).plainText
    }

    static func plainText(of segments: [TranscriptSegment]) -> String {
        segments.map { "\($0.speakerLabel): \($0.text)" }.joined(separator: "\n")
    }

    func removeAll() {
        cache.removeAllObjects()
    }

    private func entry(for id: UUID, data: Data) -> Entry {
        let key = id as NSUUID
        if let cached = cache.object(forKey: key), cached.data == data { return cached }
        let entry = Entry(data: data, outcome: decode(data))
        cache.setObject(entry, forKey: key, cost: data.count)
        return entry
    }
}
