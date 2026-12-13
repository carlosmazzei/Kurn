import Foundation

/// Bundled capacity facts, reviewed against official model cards on 2026-12-13.
/// Availability still comes from the user's endpoint. No unrecognized future variant
/// inherits a capacity just because its name begins with a familiar model name.
public enum ModelContextCatalog {
    public static let version = "2026-12-13"

    public struct Entry: Sendable, Equatable {
        public let tokens: Int
        /// Nil when no catalog states it: a window alone says nothing about how much a model writes.
        public let maxOutputTokens: Int?
        public let limitKind: AgentContextResolution.LimitKind
        public let reference: String
        /// The catalog the facts came from: this one's `version`, or a remote document's provenance.
        public var catalogVersion: String = ModelContextCatalog.version
    }

    /// The facts for `model`: the bundled entry, with whatever an installed remote catalog
    /// (`ModelCatalogOverlay`) states for it taking precedence field by field.
    public static func entry(for model: String) -> Entry? {
        let bundled = bundledEntry(for: model)
        guard let match = ModelCatalogOverlay.entry(for: model) else { return bundled }
        let remote = match.entry, provenance = match.provenance
        guard remote.contextTokens != nil || remote.maxOutputTokens != nil || remote.limitKind != nil else { return bundled }
        guard let tokens = remote.contextTokens ?? bundled?.tokens else { return bundled }
        let output = (remote.maxOutputTokens ?? bundled?.maxOutputTokens).map { min($0, tokens) }
        return Entry(tokens: tokens, maxOutputTokens: output,
                     limitKind: remote.limitKind ?? bundled?.limitKind ?? .combined,
                     reference: bundled?.reference ?? provenance, catalogVersion: provenance)
    }

    /// The output limit the catalogs state for `model`, whether or not they also know its window
    /// (a family-table or provider-reported window still takes a published output limit).
    public static func maxOutputTokens(for model: String) -> Int? {
        ModelCatalogOverlay.entry(for: model)?.entry.maxOutputTokens ?? bundledEntry(for: model)?.maxOutputTokens
    }

    static func bundledEntry(for model: String) -> Entry? {
        let name = model.split(separator: "/").last.map(String.init)?.lowercased() ?? ""
        if let entry = entries[name] { return entry }
        // Only a documented date-shaped snapshot suffix may inherit an exact model's facts.
        guard name.count > 11 else { return nil }
        let suffix = String(name.suffix(11))
        guard suffix.range(of: #"^-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        return entries[String(name.dropLast(11))]
    }

    private static let entries: [String: Entry] = {
        var result: [String: Entry] = [:]
        for model in ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-terra", "gpt-6.1-sol",
                      "gpt-6-astra", "gpt-6-sol", "gpt-6-luna", "gpt-5.6-sol", "gpt-5.6-terra",
                      "gpt-5.6-luna", "gpt-5.5", "gpt-5.4", "gpt-5.4-pro"] {
            result[model] = Entry(tokens: 1_050_000, maxOutputTokens: 128_000, limitKind: .combined,
                                  reference: "https://developers.openai.com/api/docs/models/\(model)")
        }
        for model in ["gpt-5.4-mini", "gpt-5.4-nano", "gpt-5.2", "gpt-5.1", "gpt-5", "gpt-5-mini", "gpt-5-nano"] {
            result[model] = Entry(tokens: 400_000, maxOutputTokens: 128_000, limitKind: .combined,
                                  reference: "https://developers.openai.com/api/docs/models/\(model)")
        }
        for model in ["gpt-4.1", "gpt-4.1-mini", "gpt-4.1-nano"] {
            result[model] = Entry(tokens: 1_047_576, maxOutputTokens: 32_768, limitKind: .combined,
                                  reference: "https://developers.openai.com/api/docs/models/\(model)")
        }
        // platform.claude.com/docs/en/models/overview (2026-12-13): the four current models.
        for model in ["claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"] {
            result[model] = Entry(tokens: 1_000_000, maxOutputTokens: 128_000, limitKind: .input,
                                  reference: "https://platform.claude.com/docs/en/models/overview")
        }
        // gemini-2.5-pro and gemini-2.5-flash are deprecated and route to gemini-3.8-flash and
        // gemini-3.5-flash-lite; their entries stay because the IDs still resolve.
        for model in ["gemini-2.5-pro", "gemini-2.5-flash", "gemini-2.5-flash-lite", "gemini-3.6-flash",
                      "gemini-3.8-flash", "gemini-3.5-flash-lite"] {
            result[model] = Entry(tokens: 1_048_576, maxOutputTokens: 65_536, limitKind: .input,
                                  reference: "https://ai.google.dev/gemini-api/docs/models/\(model)")
        }
        for model in ["gemini-4-carbon", "gemini-4-neon", "gemini-4-hydrogen"] {
            result[model] = Entry(tokens: 1_048_576, maxOutputTokens: 65_536, limitKind: .combined,
                                  reference: "https://ai.google.dev/gemini-api/docs/models/\(model)")
        }
        for model in ["gpt-oss-120b", "gpt-oss-20b"] {
            result[model] = Entry(tokens: 131_072, maxOutputTokens: 65_536, limitKind: .input,
                                  reference: "https://console.groq.com/docs/model/openai/\(model)")
        }
        result["llama-3.3-70b-versatile"] = Entry(
            tokens: 131_072, maxOutputTokens: 32_768, limitKind: .combined,
            reference: "https://console.groq.com/docs/model/llama-3.3-70b-versatile")
        return result
    }()
}
