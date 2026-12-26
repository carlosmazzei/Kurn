//
//  ModelPricingTokenUsageTests.swift
//  KurnTests
//
//  The app's `TokenUsage` overload of KurnProviders' price table; the table
//  itself is tested in `Packages/KurnProviders/Tests`.
//

import AgentHarness
import Foundation
import KurnProviders
import Testing
@testable import Kurn

struct ModelPricingTokenUsageTests {
    private static let usage = AgentUsage(inputTokens: 1_000, outputTokens: 100)

    private func store(_ now: @escaping @Sendable () -> Date = { Date() }, suite: String = "ModelPricing.\(UUID())") throws -> ModelContextWindowStore {
        ModelContextWindowStore(defaults: try #require(UserDefaults(suiteName: suite)), now: now)
    }

    @Test func aPlainTokenCountIsPricedAsAnUncachedAgentRequest() throws {
        let facts = try store()
        let agent = try #require(ModelPricing.estimatedCostUSD(model: "claude-3-5-sonnet", usage: Self.usage))
        #expect(ModelPricing.estimatedCostUSD(provider: .anthropic, model: "claude-3-5-sonnet",
                                              usage: TokenUsage(promptTokens: 1_000, completionTokens: 100), facts: facts) == agent)
    }

    @Test func aModelNobodyPricesHasNoEstimate() throws {
        #expect(ModelPricing.estimatedCostUSD(provider: .openRouter, model: "some-future-model-xyz", usage: Self.usage,
                                              facts: try store()) == nil)
    }

    @Test func theProvidersQuoteComesFirstAndOnlyForThatProvider() throws {
        let facts = try store()
        facts.recordListing(["gpt-4o": ListedModelFacts(price: ModelPrice(input: 1, output: 2)), "unpriced/gpt-4o": ListedModelFacts()],
                            provider: .openRouter)
        #expect(ModelPricing.estimatedCostUSD(provider: .openRouter, model: "gpt-4o", usage: Self.usage, facts: facts) == 1_200)
        let catalog = ModelPricing.estimatedCostUSD(model: "gpt-4o", usage: Self.usage)
        #expect(ModelPricing.estimatedCostUSD(provider: .openAI, model: "gpt-4o", usage: Self.usage, facts: facts) == catalog)
        #expect(ModelPricing.estimatedCostUSD(provider: .openRouter, model: "unpriced/gpt-4o", usage: Self.usage, facts: facts) == catalog)
    }

    @Test func anOldQuoteGivesWayToTheCatalogButStillPricesWhatItLacks() throws {
        let suite = "ModelPricing.\(UUID())"
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        try store({ start }, suite: suite).recordListing(
            ["gpt-4o": ListedModelFacts(price: ModelPrice(input: 1, output: 2)), "x/new": ListedModelFacts(price: ModelPrice(input: 1, output: 2))],
            provider: .openRouter)
        let later = try store({ start.addingTimeInterval(48 * 60 * 60) }, suite: suite)
        #expect(later.price(for: .openRouter, model: "gpt-4o") == ModelPricing.catalogPrice(for: "gpt-4o"))
        #expect(later.price(for: .openRouter, model: "x/new") == ModelPrice(input: 1, output: 2))
    }
}
