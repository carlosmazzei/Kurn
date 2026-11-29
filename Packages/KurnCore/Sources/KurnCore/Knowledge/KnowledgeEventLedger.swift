//
//  KnowledgeEventLedger.swift
//  KurnCore
//
//  K7.2: reconciles the stored events of an entity with a fresh derivation
//  (`KnowledgeEventDerivation`). An event's row identity is a pure function of
//  its key, so a recomputation that finds the same change finds the same row:
//  what is derived and absent is inserted, what is stored and no longer derived
//  (a retracted or replaced claim) is deleted, and nothing else is touched.
//  Pure and Foundation-only; the store applies the plan in its own transaction.
//

import Foundation

public enum KnowledgeEventLedger {
    /// What the store must do so that its derived events equal a fresh derivation.
    public struct Plan: Equatable, Sendable {
        public let insert: [KnowledgeEventDerivation.Event]
        public let delete: [UUID]
        public var isEmpty: Bool { insert.isEmpty && delete.isEmpty }
    }

    /// `stored` holds the IDs of the rows a previous reconciliation wrote for these entities.
    public static func plan(stored: Set<UUID>, derived: [KnowledgeEventDerivation.Event]) -> Plan {
        var seen = Set<UUID>(), insert: [KnowledgeEventDerivation.Event] = []
        for event in derived where seen.insert(event.stableID).inserted && !stored.contains(event.stableID) {
            insert.append(event)
        }
        return Plan(insert: insert, delete: stored.subtracting(seen).sorted { $0.uuidString < $1.uuidString })
    }

    /// A version-5-shaped UUID from two FNV-1a passes over the key's UTF-8 bytes. Deterministic across
    /// processes (unlike `Hasher`), not a security hash: a collision would need two different keys to agree on 122 bits.
    public static func stableID(for key: String) -> UUID {
        func fnv(_ seed: UInt64) -> UInt64 {
            var hash = seed
            for byte in key.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01B3
            }
            return hash
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        for (offset, word) in [fnv(0xCBF2_9CE4_8422_2325), fnv(0x9E37_79B9_7F4A_7C15)].enumerated() {
            for index in 0..<8 { bytes[offset * 8 + index] = UInt8(truncatingIfNeeded: word >> UInt64(56 - index * 8)) }
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
