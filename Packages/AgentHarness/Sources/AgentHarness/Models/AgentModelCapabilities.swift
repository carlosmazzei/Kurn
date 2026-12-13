import Foundation

/// What a run's model can do, as known when the run started (NH07, C03). A versioned snapshot
/// recorded with the run (its context resolution and its `agent.run-start.v1` entry), so a reopened
/// conversation reads the facts the run was planned against instead of today's catalog.
///
/// Every capability is `unknown` unless the bundled catalog or the provider says otherwise: a name
/// the catalog does not recognize never inherits facts from a similar one. The snapshot holds no
/// credentials, endpoint or content.
public struct AgentModelCapabilities: Codable, Sendable, Equatable {
    /// The snapshot format. A later version may add fields; a reader ignores what it does not know.
    public static let currentVersion = 1

    public enum Support: String, Codable, Sendable { case supported, unsupported, unknown }

    /// How the vendor caches prompts for this model: by itself (`automatic`), only where a request
    /// marks what to cache (`explicit`), or not at all.
    public enum PromptCache: String, Codable, Sendable { case automatic, explicit, none, unknown }

    /// Where the facts came from: an exact catalog entry, a reviewed model-family rule, the provider's
    /// own model metadata (overriding the catalog for what it reported), or nowhere.
    public enum Source: String, Codable, Sendable { case catalog, family, api, unknown }

    public let version: Int
    /// The wire API the run's requests use (`anthropic`, `openAI`, `openAIResponses`, `gemini`).
    public let api: String
    /// The model the run asked for, as selected.
    public let modelID: String
    /// The model the provider resolved `modelID` to, when it reported one that differs (an alias).
    public let canonicalModelID: String?
    public let tools: Support
    public let reasoning: Support
    /// The reasoning effort the adapter sends with every request, or nil when it sends none.
    public let reasoningEffort: String?
    public let imageInput: Support
    public let promptCache: PromptCache
    public let source: Source
    public let catalogVersion: String?

    public init(api: String, modelID: String, canonicalModelID: String? = nil, tools: Support = .unknown,
                reasoning: Support = .unknown, reasoningEffort: String? = nil, imageInput: Support = .unknown,
                promptCache: PromptCache = .unknown, source: Source = .unknown, catalogVersion: String? = nil,
                version: Int = AgentModelCapabilities.currentVersion) {
        self.version = version
        self.api = api
        self.modelID = modelID
        self.canonicalModelID = canonicalModelID == modelID ? nil : canonicalModelID
        self.tools = tools
        self.reasoning = reasoning
        self.reasoningEffort = reasoningEffort
        self.imageInput = imageInput
        self.promptCache = promptCache
        self.source = source
        self.catalogVersion = catalogVersion
    }

    private enum CodingKeys: String, CodingKey {
        case version, api, modelID, canonicalModelID, tools, reasoning, reasoningEffort, imageInput, promptCache, source,
             catalogVersion
    }

    /// Tolerant on purpose: a value written by a later version (an unknown case) reads as `unknown`
    /// rather than making the run's record unreadable.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func value<Value: RawRepresentable>(_ key: CodingKeys, _ fallback: Value) -> Value where Value.RawValue == String {
            (try? values.decodeIfPresent(String.self, forKey: key)).flatMap { $0.flatMap(Value.init(rawValue:)) } ?? fallback
        }
        self.init(api: try values.decode(String.self, forKey: .api),
                  modelID: try values.decode(String.self, forKey: .modelID),
                  canonicalModelID: try? values.decodeIfPresent(String.self, forKey: .canonicalModelID),
                  tools: value(.tools, Support.unknown), reasoning: value(.reasoning, Support.unknown),
                  reasoningEffort: try? values.decodeIfPresent(String.self, forKey: .reasoningEffort),
                  imageInput: value(.imageInput, Support.unknown), promptCache: value(.promptCache, PromptCache.unknown),
                  source: value(.source, Source.unknown),
                  catalogVersion: try? values.decodeIfPresent(String.self, forKey: .catalogVersion),
                  version: (try? values.decodeIfPresent(Int.self, forKey: .version)) ?? 1)
    }
}

/// Capability facts the provider's own model metadata reported (today Gemini's `thinking`), and the
/// canonical ID it resolved an alias to. Each is optional and independent, with its own receipt time,
/// so a later response that omits a fact neither erases it nor renews its age. `fetchedAt` is when the
/// provider was last asked, whatever it reported. Nothing is inferred.
public struct AgentReportedCapabilities: Codable, Sendable, Equatable {
    public let canonicalModelID: String?
    public let reasoning: Bool?
    public let fetchedAt: Date
    public let canonicalFetchedAt: Date?
    public let reasoningFetchedAt: Date?

    public init(canonicalModelID: String? = nil, reasoning: Bool? = nil, fetchedAt: Date = Date(),
                canonicalFetchedAt: Date? = nil, reasoningFetchedAt: Date? = nil) {
        self.canonicalModelID = canonicalModelID
        self.reasoning = reasoning
        self.fetchedAt = fetchedAt
        self.canonicalFetchedAt = canonicalModelID == nil ? nil : canonicalFetchedAt ?? fetchedAt
        self.reasoningFetchedAt = reasoning == nil ? nil : reasoningFetchedAt ?? fetchedAt
    }

    public var isEmpty: Bool { canonicalModelID == nil && reasoning == nil }

    /// `next` replaces only the facts it carries; the rest keep their value and their own age.
    public func merging(_ next: AgentReportedCapabilities) -> AgentReportedCapabilities {
        AgentReportedCapabilities(
            canonicalModelID: next.canonicalModelID ?? canonicalModelID, reasoning: next.reasoning ?? reasoning,
            fetchedAt: max(fetchedAt, next.fetchedAt),
            canonicalFetchedAt: next.canonicalModelID != nil ? next.canonicalFetchedAt : canonicalFetchedAt,
            reasoningFetchedAt: next.reasoning != nil ? next.reasoningFetchedAt : reasoningFetchedAt)
    }
}

/// Bundled capability facts, read from the bundled catalog document (`catalog/model-catalog-v1.json`).
/// Exact entries come first; a family rule applies only to a prefix whose every current model shares
/// the fact. Anything else stays `unknown`.
public enum ModelCapabilityCatalog {
    public static var version: String { ModelCatalogDocument.bundled.version }

    struct Facts: Equatable {
        let tools: AgentModelCapabilities.Support
        let reasoning: AgentModelCapabilities.Support
        let imageInput: AgentModelCapabilities.Support

        init(tools: AgentModelCapabilities.Support, reasoning: AgentModelCapabilities.Support,
             imageInput: AgentModelCapabilities.Support) {
            self.tools = tools
            self.reasoning = reasoning
            self.imageInput = imageInput
        }

        /// What a catalog entry states; a fact it leaves out is `unknown`.
        init(_ entry: ModelCatalogDocument.Entry) {
            self.init(tools: entry.tools ?? .unknown, reasoning: entry.reasoning ?? .unknown,
                      imageInput: entry.imageInput ?? .unknown)
        }
    }

    /// The snapshot for `model` on `api`. `reported` overrides what the catalog says about the same
    /// fact, but only while its metadata is fresh; `reasoningEffort` is what the adapter will send.
    public static func resolve(api: String, model: String, reported: AgentReportedCapabilities? = nil,
                               reasoningEffort: String? = nil, now: Date = Date()) -> AgentModelCapabilities {
        // Each fact counts only while its own report is fresh.
        let canonical = reported.flatMap { value in
            value.canonicalFetchedAt.map { ModelContextWindows.isFresh($0, now: now) } == true ? value.canonicalModelID : nil
        }
        let reportedReasoning = reported.flatMap { value in
            value.reasoningFetchedAt.map { ModelContextWindows.isFresh($0, now: now) } == true ? value.reasoning : nil
        }
        // A qualified alias mapping lets the canonical model's facts apply to the alias.
        let match = facts(for: canonical ?? model) ?? (canonical == nil ? nil : facts(for: model))
        var reasoning = match?.facts.reasoning ?? .unknown
        var source = match?.source ?? .unknown
        if let reported = reportedReasoning {
            reasoning = reported ? .supported : .unsupported
            source = .api
        }
        return AgentModelCapabilities(
            api: api, modelID: model, canonicalModelID: canonical,
            tools: match?.facts.tools ?? .unknown, reasoning: reasoning, reasoningEffort: reasoningEffort,
            imageInput: match?.facts.imageInput ?? .unknown,
            promptCache: match == nil ? .unknown : promptCache(api: api, model: canonical ?? model),
            source: source, catalogVersion: match?.version)
    }

    /// The facts for `model` with where they came from. An installed remote catalog
    /// (`ModelCatalogOverlay`) wins for each fact it states, over an exact entry or a family rule.
    static func facts(for model: String) -> (facts: Facts, source: AgentModelCapabilities.Source, version: String)? {
        let name = model.split(separator: "/").last.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        guard !name.isEmpty else { return nil }
        let bundled = ModelCatalogDocument.bundled.capabilities(for: name).map {
            (facts: Facts($0.entry), source: $0.isFamily ? AgentModelCapabilities.Source.family : .catalog)
        }
        if let remote = ModelCatalogOverlay.entry(for: name),
           remote.entry.tools != nil || remote.entry.reasoning != nil || remote.entry.imageInput != nil {
            let facts = Facts(tools: remote.entry.tools ?? bundled?.facts.tools ?? .unknown,
                              reasoning: remote.entry.reasoning ?? bundled?.facts.reasoning ?? .unknown,
                              imageInput: remote.entry.imageInput ?? bundled?.facts.imageInput ?? .unknown)
            return (facts, .catalog, remote.provenance)
        }
        return bundled.map { ($0.facts, $0.source, version) }
    }

    /// The vendor's caching mechanism, which belongs to the API serving the model: a compatible
    /// endpoint (OpenRouter, Groq, a custom server) may cache or not, so it stays unknown.
    private static func promptCache(api: String, model: String) -> AgentModelCapabilities.PromptCache {
        switch api {
        case "anthropic": return .explicit
        case "openAIResponses": return .automatic
        case "gemini":
            let name = model.split(separator: "/").last.map { $0.lowercased() } ?? ""
            return name.hasPrefix("gemini-1") ? .unknown : .automatic
        default: return .unknown
        }
    }
}
