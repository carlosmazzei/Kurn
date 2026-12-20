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
        public let id: String
        public let active: Bool?
        public let limits: AgentModelLimits

        enum CodingKeys: String, CodingKey {
            case id, active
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
