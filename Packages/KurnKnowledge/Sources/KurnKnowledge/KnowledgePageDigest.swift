import Foundation

/// What a stored entity page is valid against (K8.3). A page is a cache of the canonical rows, never a source of truth:
/// it is reused only while this digest equals the digest of the page the same claims project to now. The global canonical
/// revision and the generated narrative are left out, since neither changes what the page states.
public enum KnowledgePageDigest {
    /// FNV-1a over the page's entity, sections and (for a bounded copy) how many claims it leaves out, as sorted-key JSON, 16 lowercase hex digits. It is a change detector,
    /// not a security hash.
    public static func of(_ page: KnowledgeWikiPage) throws -> String {
        struct Content: Encodable {
            let entity: KnowledgeWikiSnapshot.Entity
            let sections: [KnowledgeWikiPage.Section]
            /// Only a bounded copy has it (K8.3), so every complete page keeps the digest it always had.
            let omittedClaims: Int?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(Content(entity: page.entity, sections: page.sections, omittedClaims: page.omittedClaims))
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    /// Whether `text` has the shape `of(_:)` writes.
    public static func isWellFormed(_ text: String) -> Bool {
        text.utf8.count == 16 && text.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }
    }
}
