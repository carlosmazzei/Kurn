//
//  ChatMessage.swift
//  Kurn
//
//  The chat values a saved conversation stores. They live in Models/ because
//  `ChatSession` persists them; the providers that produce them read them from
//  here (`lower-layer-dependency` keeps Models/ from naming a Providers type).
//

import Foundation

/// One turn in a chat conversation. `system` is passed separately to
/// `LLMProvider.chat`, so message lists normally hold only `user`/`assistant`.
struct ChatMessage: Sendable, Equatable {
    enum Role: String, Sendable, Codable { case system, user, assistant }
    let role: Role
    let content: String

    init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

/// Token counts a provider reported for one call, when the vendor's API
/// exposes them. Never estimated or inferred locally — only what the
/// provider itself returned in-band with the response, so a cost
/// estimate built on it (`ModelPricing`) inherits the same accuracy the
/// vendor's own billing does. `nil` at the call site (rather than this type)
/// is how "this vendor/response didn't report usage" is expressed.
struct TokenUsage: Sendable, Equatable, Codable {
    let promptTokens: Int
    let completionTokens: Int
    var totalTokens: Int { promptTokens + completionTokens }
}
