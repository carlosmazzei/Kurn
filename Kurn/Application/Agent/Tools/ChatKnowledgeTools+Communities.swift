import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge

/// K7.5: Ask can orient itself in a library through the communities of the identities the selected meetings tie
/// together (`KnowledgeCommunities`). Both tools are projections of the same authorized read as the other knowledge
/// tools, computed on every call and never stored, so a retracted claim changes the next answer. A community is a map
/// for choosing what to read, never evidence: its claims are read and cited through `get_evidence`.
/// The detector refuses more than `KnowledgeCommunities.maximumNodes` linked identities, but the wiki projection that
/// feeds every knowledge read already refuses more than 2,048 entities, so in practice that bound is a backstop.
extension ChatKnowledgeTools {
    static let communityArguments: [String: Set<String>] = [
        "search_communities": ["query", "offset", "limit"],
        "get_community": ["communityID", "offset", "limit"],
    ]

    /// The longest `query` the search takes, in characters.
    static let communityQueryLimit = 200

    static func executeCommunity(_ name: String, params: Parameters, read: KnowledgeBrowserRead) throws -> AgentToolOutput {
        let partition: KnowledgeCommunities.Partition
        do {
            partition = try KnowledgeCommunities.detect(pages: read.pages)
        } catch {
            throw Invalid("Too many linked entities to partition; narrow the sources, then use resolve_entity and get_graph.")
        }
        return name == "search_communities"
            ? try searchCommunities(params, partition: partition, read: read)
            : try community(params, partition: partition, read: read)
    }

    private static func searchCommunities(_ params: Parameters, partition: KnowledgeCommunities.Partition,
                                          read: KnowledgeBrowserRead) throws -> AgentToolOutput {
        let query: String? = try params.values["query"].map { _ in try params.string("query", limit: communityQueryLimit) }
        let names = ChatKnowledgeToolText.names(read.pages)
        let entities = Dictionary(read.pages.map { ($0.entity.id, $0.entity) }, uniquingKeysWith: { first, _ in first })
        let shown = partition.communities.filter { community in
            guard let query else { return true }
            return community.members.contains { id in entities[id].map { match(query, $0) != nil } ?? false }
        }
        var header = "communities of the selected meetings, largest first (community | members | claims | leaders): "
            + "\(shown.count) of \(partition.communities.count) shown over \(partition.linkedCount) linked entities"
        if partition.isolatedCount > 0 { header += "; \(partition.isolatedCount) entities have no community" }
        if !partition.converged { header += "; the grouping did not settle (still deterministic)" }
        header += "\norientation only, never evidence: open one with get_community, then read and cite its claims with get_evidence"
        return ChatKnowledgeToolText.output(header: header,
                                            lines: shown.map { ChatKnowledgeToolText.community($0, names: names) },
                                            offset: params.offset, limit: params.limit, read: read)
    }

    private static func community(_ params: Parameters, partition: KnowledgeCommunities.Partition,
                                  read: KnowledgeBrowserRead) throws -> AgentToolOutput {
        guard case .string(let id) = params.values["communityID"], isMemberHash(id) else { throw Invalid("Invalid communityID.") }
        guard let community = partition.communities.first(where: { $0.memberHash == id }) else {
            throw Invalid("Unknown communityID; communities change when meetings do, so search again.")
        }
        let names = ChatKnowledgeToolText.names(read.pages)
        let kinds = Dictionary(read.pages.map { ($0.entity.id, $0.entity.kind) }, uniquingKeysWith: { first, _ in first })
        let entries = Dictionary(read.pages.flatMap { $0.sections.flatMap(\.entries) }.map { ($0.fact.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        let inside = community.claimIDs.compactMap { entries[$0] }
        var claimsOf: [UUID: Int] = [:]
        for entry in inside {
            claimsOf[entry.subject.id, default: 0] += 1
            if let object = entry.object { claimsOf[object.id, default: 0] += 1 }
        }
        let leaders = Set(community.leaders)
        let members = community.members.map {
            ChatKnowledgeToolText.communityMember($0, name: names[$0] ?? "", kind: kinds[$0], claims: claimsOf[$0] ?? 0,
                                                  isLeader: leaders.contains($0))
        }
        let header = "community \(community.memberHash) | members: \(community.members.count) | claims: \(inside.count)"
            + "\norientation only, never evidence. members (entity | name | kind | claims inside), then the claims between them "
            + "(assertion | claim | qualifiers | meeting | first evidence): read an entity with get_entity, a passage with get_evidence"
        // Only a narrative still current for the community detected now is shown; it is orientation, never evidence.
        let overview = read.communityNarratives.first { KnowledgeCommunityNarrative.isCurrent($0, for: community) }
        let paragraphs = (overview?.paragraphs ?? []).enumerated().map {
            ChatKnowledgeToolText.communityParagraph($1, index: $0 + 1)
        }
        let note = paragraphs.isEmpty ? "\nno generated overview for this community yet"
            : "\ngenerated overview first (paragraph | text | cited assertions); it is not evidence: cite the claims it names"
        return ChatKnowledgeToolText.output(header: header + note,
                                            lines: paragraphs + members + inside.map { ChatKnowledgeToolText.claim($0) },
                                            offset: params.offset, limit: params.limit, read: read)
    }

    /// A member hash is 16 lowercase hex digits.
    static func isMemberHash(_ text: String) -> Bool {
        text.utf8.count == 16 && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    static func communitySchema(_ name: String) -> (properties: [String: JSONValue], required: [String], description: String) {
        if name == "search_communities" {
            return (["query": .object(["type": .string("string"), "minLength": .number(1),
                                       "maxLength": .number(Double(communityQueryLimit))])],
                    [],
                    "List the communities (groups of people, projects, teams and decisions that stated claims tie together) "
                        + "of the selected meetings, largest first, optionally only those with a member the query names. "
                        + "Use it for broad questions (what is this part of the library about, which themes or groups exist) "
                        + "before reading single entities. A community is orientation, never evidence.")
        }
        return (["communityID": .object(["type": .string("string"), "minLength": .number(16), "maxLength": .number(16),
                                         "description": .string("A community ID from search_communities.")])],
                ["communityID"],
                "Read one community: its members, then the claims stated between them, each with the evidence to cite. "
                    + "A community ID changes when its members do, so search again if one is unknown.")
    }
}

extension ChatKnowledgeToolText {
    /// Leaders show as `name (id)` with the name clipped well inside the line, so a long one never cuts the ID after it.
    static func community(_ community: KnowledgeCommunities.Community, names: [UUID: String]) -> Rendered {
        let leaders = community.leaders.map { "\(ChatSourceToolText.field(names[$0] ?? "", limit: 60)) (\($0.uuidString))" }.joined(separator: ", ")
        return Rendered(text: "- community \(community.memberHash) | members: \(community.members.count)"
            + " | claims: \(community.claimIDs.count) | leaders: \(leaders)")
    }

    static func communityParagraph(_ paragraph: KnowledgeCommunityNarrative.Narrative.Paragraph, index: Int) -> Rendered {
        let text = ChatSourceToolText.renderedField(paragraph.text, limit: 2_000)
        let cites = paragraph.claimIDs.map(\.uuidString).joined(separator: ", ")
        return Rendered(text: "- overview \(index) | \(text.text) | \(cites)", omittedScalars: text.omittedScalars)
    }

    static func communityMember(_ id: UUID, name: String, kind: KnowledgeEntityKind?, claims: Int, isLeader: Bool) -> Rendered {
        let shown = ChatSourceToolText.renderedField(name, limit: 200)
        return Rendered(text: "- entity \(id.uuidString) | \(shown.text) | kind: \(kind?.rawValue ?? "unknown")"
            + " | claims inside: \(claims)\(isLeader ? " | leader" : "")", omittedScalars: shown.omittedScalars)
    }
}
