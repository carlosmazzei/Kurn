import Foundation

/// The library list's name search (K8.5). Pure and normalized like entity resolution: a query matches when every one of
/// its tokens is a prefix of some token of the entity's name or of one of its aliases, in any order — "ori port"
/// selects "Orion portal". An empty or whitespace-only query selects everything.
public enum KnowledgeLibraryNameMatch {
    public static func matches(query: String, name: String, aliases: [String] = []) -> Bool {
        let wanted = KnowledgeEntityResolver.normalizedName(query).split(whereSeparator: \.isWhitespace)
        guard !wanted.isEmpty else { return true }
        let offered = ([name] + aliases)
            .flatMap { KnowledgeEntityResolver.normalizedName($0).split(whereSeparator: \.isWhitespace) }
        return wanted.allSatisfy { token in offered.contains { $0.hasPrefix(token) } }
    }
}
