import Foundation
import KurnCore

/// The `knowledge_brief` system-prompt section (K7.3): KurnCore's `KnowledgeBrief` of one authorized read, worded
/// in the knowledge tools' compact text. It is orientation for choosing what to query, never evidence, so every
/// line carries the ID the tools take and no quote. It reads no clock, so the section changes only when the
/// knowledge does (its revision and claims) and the vendor's prompt cache holds between runs.
enum ChatKnowledgeBrief {
    /// The brief of a fresh, authorized read of `meetings`, or nil when the read is refused or fails, or there is
    /// nothing to say: a run without a brief is only less oriented, never blocked.
    static func text(source: ChatKnowledgeSource, meetings: Set<UUID>, provider: AIProvider) async -> String? {
        guard let read = try? await ChatKnowledgeTools.authorizedRead(source: source, meetings: meetings, provider: provider,
                                                                      selection: nil) else { return nil }
        return text(KnowledgeBrief.build(pages: read.pages), revision: read.revision)
    }

    static func text(_ brief: KnowledgeBrief, revision: Int) -> String? {
        guard !brief.isEmpty else { return nil }
        var lines = ["Knowledge brief: what the compiled knowledge of the selected meetings holds (revision \(revision); "
            + "\(brief.entityCount) entities, \(brief.claimCount) claims, \(brief.meetingCount) meetings). It is a map for "
            + "choosing what to query, never evidence: read an entity with get_context_pack before stating a fact from it."]
        if !brief.entities.isEmpty {
            lines.append("busiest entities (entity | name | kind | claims):")
            lines += brief.entities.map { "- \($0.id.uuidString) | \(field($0.name)) | \($0.kind.rawValue) | \($0.claims)" }
        }
        if !brief.openActions.isEmpty {
            lines.append("open actions, by their latest stated status (action | name | status):")
            lines += brief.openActions.map { "- \($0.id.uuidString) | \(field($0.name)) | \($0.status.rawValue)" }
        }
        if !brief.changes.isEmpty {
            lines.append("latest stated changes (entity | name | change | what it became | stated):")
            lines += brief.changes.map {
                "- \($0.entityID.uuidString) | \(field($0.entityName)) | \($0.kind.rawValue) | \(field($0.detail)) | "
                    + ($0.stated?.text ?? "no stated date") + ($0.isLate ? " (late)" : "")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func field(_ text: String) -> String { ChatSourceToolText.field(text, limit: 80) }
}
