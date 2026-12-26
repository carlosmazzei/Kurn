//
//  ProviderModelListResponses.swift
//  KurnProviders
//
//  The `/models` listings of the three vendor shapes, decoded into model IDs
//  and the context/output limits each reports. A malformed or missing limit
//  is dropped field by field rather than discarding the model.
//

import AgentHarness
import Foundation

public protocol ProviderModelPage: Decodable {
    var nextPageItem: URLQueryItem? { get }
}

/// What a listing says about a model beyond its limits. Only aggregators such as OpenRouter say this much.
public struct ListedModelFacts: Codable, Sendable, Equatable {
    /// The model thinks unless told otherwise and can be told to think little.
    public let canLowerReasoning: Bool
    public let price: ModelPrice?

    public init(canLowerReasoning: Bool = false, price: ModelPrice? = nil) {
        self.canLowerReasoning = canLowerReasoning
        self.price = price
    }
}

public struct OpenAIModelListResponse: ProviderModelPage {
    public struct Model: Decodable {
        public struct TopProvider: Decodable {
            public let contextLength: Int?
            public let maxCompletionTokens: Int?
            enum CodingKeys: String, CodingKey {
                case contextLength = "context_length"
                case maxCompletionTokens = "max_completion_tokens"
            }
            public init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                contextLength = values.positiveInt(.contextLength)
                maxCompletionTokens = values.positiveInt(.maxCompletionTokens)
            }
        }
        /// OpenRouter's reasoning facts. Without a `supported_efforts` key the model takes no effort; null means any.
        private struct Reasoning: Decodable {
            let mandatory: Bool?
            let enabledByDefault: Bool?
            let defaultEffort: String?
            let takesLowEffort: Bool
            enum CodingKeys: String, CodingKey {
                case mandatory
                case enabledByDefault = "default_enabled"
                case defaultEffort = "default_effort"
                case efforts = "supported_efforts"
            }
            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                mandatory = try? values.decodeIfPresent(Bool.self, forKey: .mandatory)
                enabledByDefault = try? values.decodeIfPresent(Bool.self, forKey: .enabledByDefault)
                defaultEffort = try? values.decodeIfPresent(String.self, forKey: .defaultEffort)
                let efforts = try? values.decodeIfPresent([String].self, forKey: .efforts)
                takesLowEffort = efforts?.contains("low") ?? values.contains(.efforts)
            }
            var isOnByDefault: Bool {
                mandatory == true || (enabledByDefault ?? (defaultEffort.map { $0 != "none" } ?? false))
            }
        }
        /// OpenRouter's rates, USD per token as decimal strings. A router with no price of its own quotes -1. The
        /// higher rates past a prompt size or at some hours (`overrides`) are not applied.
        private struct Pricing: Decodable {
            let price: ModelPrice?
            enum CodingKeys: String, CodingKey {
                case prompt, completion
                case cacheRead = "input_cache_read"
                case cacheWrite = "input_cache_write"
            }
            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                func rate(_ key: CodingKeys) -> Double? {
                    guard let text = try? values.decode(String.self, forKey: key), let value = Double(text),
                          value.isFinite, value >= 0 else { return nil }
                    return value
                }
                guard let input = rate(.prompt), let output = rate(.completion) else { price = nil; return }
                price = ModelPrice(input: input, output: output, cacheRead: rate(.cacheRead), cacheWrite: rate(.cacheWrite))
            }
        }
        public let id: String
        public let active: Bool?
        public let limits: AgentModelLimits
        public let facts: ListedModelFacts

        enum CodingKeys: String, CodingKey {
            case id, active, reasoning, pricing
            case contextWindow = "context_window"
            case contextLength = "context_length"
            case maxCompletionTokens = "max_completion_tokens"
            case topProvider = "top_provider"
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(String.self, forKey: .id)
            active = try? values.decodeIfPresent(Bool.self, forKey: .active)
            let advertised = values.positiveInt(.contextWindow) ?? values.positiveInt(.contextLength)
            let routed = try? values.decodeIfPresent(TopProvider.self, forKey: .topProvider)
            let context = [advertised, routed?.contextLength].compactMap { $0 }.filter { $0 > 0 }.min()
            let output = [values.positiveInt(.maxCompletionTokens), routed?.maxCompletionTokens]
                .compactMap { $0 }.filter { $0 > 0 }.min()
            limits = AgentModelLimits(contextWindowTokens: context, maxOutputTokens: output)
            let reasoning = try? values.decodeIfPresent(Reasoning.self, forKey: .reasoning)
            let pricing = try? values.decodeIfPresent(Pricing.self, forKey: .pricing)
            facts = ListedModelFacts(canLowerReasoning: reasoning.map { $0.isOnByDefault && $0.takesLowEffort } ?? false,
                                     price: pricing?.price)
        }
    }
    public let data: [Model]
    public var nextPageItem: URLQueryItem? { nil }
}

public struct AnthropicModelListResponse: ProviderModelPage {
    public struct Model: Decodable {
        public let id: String
        public let limits: AgentModelLimits
        enum CodingKeys: String, CodingKey {
            case id
            case maxInputTokens = "max_input_tokens"
            case maxTokens = "max_tokens"
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(String.self, forKey: .id)
            limits = AgentModelLimits(contextWindowTokens: values.positiveInt(.maxInputTokens),
                                      maxOutputTokens: values.positiveInt(.maxTokens), limitKind: .input)
        }
    }
    public let data: [Model]
    public let hasMore: Bool?
    public let lastID: String?
    enum CodingKeys: String, CodingKey { case data; case hasMore = "has_more"; case lastID = "last_id" }

    public var nextPageItem: URLQueryItem? {
        hasMore == true ? URLQueryItem(name: "after_id", value: lastID) : nil
    }
}

public struct GoogleModelListResponse: ProviderModelPage {
    public struct Model: Decodable {
        public let name: String
        public let supportedGenerationMethods: [String]
        public let limits: AgentModelLimits
        /// Whether the model supports thinking, when the listing says so.
        public let thinking: Bool?
        public var requestID: String { name.hasPrefix("models/") ? String(name.dropFirst(7)) : name }
        enum CodingKeys: String, CodingKey { case name, supportedGenerationMethods, inputTokenLimit, outputTokenLimit, thinking }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            name = try values.decode(String.self, forKey: .name)
            supportedGenerationMethods = try values.decode([String].self, forKey: .supportedGenerationMethods)
            limits = AgentModelLimits(contextWindowTokens: values.positiveInt(.inputTokenLimit),
                                      maxOutputTokens: values.positiveInt(.outputTokenLimit), limitKind: .input)
            thinking = try? values.decodeIfPresent(Bool.self, forKey: .thinking)
        }
    }
    public let models: [Model]
    public let nextPageToken: String?
    public var nextPageItem: URLQueryItem? { nextPageToken.map { URLQueryItem(name: "pageToken", value: $0) } }
}

private extension KeyedDecodingContainer {
    func positiveInt(_ key: Key) -> Int? {
        guard let value = try? decodeIfPresent(Int.self, forKey: key), value > 0, value <= 100_000_000 else { return nil }
        return value
    }
}
