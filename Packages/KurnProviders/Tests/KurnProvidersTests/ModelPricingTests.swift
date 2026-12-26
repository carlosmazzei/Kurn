//
//  ModelPricingTests.swift
//  KurnProvidersTests
//
//  Pure logic, no network: prefix matching (including the "longest prefix
//  wins" rule that keeps a specific model from being shadowed by a shorter
//  family entry) and the "unrecognized model reports no estimate" contract.
//

import AgentHarness
import KurnProviders
import Testing

struct ModelPricingTests {

    @Test func knownModelReturnsAPositiveEstimate() {
        let usage = AgentUsage(inputTokens: 1_000_000, outputTokens: 1_000_000)
        let cost = ModelPricing.estimatedCostUSD(model: "gpt-4o", usage: usage)
        #expect(cost != nil)
        #expect(cost! > 0)
    }

    @Test func unrecognizedModelReturnsNilRatherThanAGuess() {
        let usage = AgentUsage(inputTokens: 100, outputTokens: 100)
        #expect(ModelPricing.estimatedCostUSD(model: "some-future-model-xyz", usage: usage) == nil)
    }

    @Test func matchIsCaseInsensitiveAndPrefixBased() {
        let usage = AgentUsage(inputTokens: 1_000, outputTokens: 1_000)
        let lower = ModelPricing.estimatedCostUSD(model: "gpt-4o-mini-2024-07-18", usage: usage)
        let upper = ModelPricing.estimatedCostUSD(model: "GPT-4O-MINI-2024-07-18", usage: usage)
        #expect(lower != nil)
        #expect(lower == upper)
    }

    /// "gpt-4o-mini" must not be priced as the shorter "gpt-4o" entry — the
    /// longest matching prefix has to win, not table order.
    @Test func longestPrefixWinsOverAShorterFamilyEntry() {
        let usage = AgentUsage(inputTokens: 1_000_000, outputTokens: 1_000_000)
        let miniCost = ModelPricing.estimatedCostUSD(model: "gpt-4o-mini", usage: usage)
        let fullCost = ModelPricing.estimatedCostUSD(model: "gpt-4o", usage: usage)
        #expect(miniCost != nil)
        #expect(fullCost != nil)
        #expect(miniCost! < fullCost!)
    }

    @Test func costScalesWithTokenCount() {
        let single = AgentUsage(inputTokens: 1_000, outputTokens: 0)
        let double = AgentUsage(inputTokens: 2_000, outputTokens: 0)
        let singleCost = ModelPricing.estimatedCostUSD(model: "claude-3-5-sonnet", usage: single)
        let doubleCost = ModelPricing.estimatedCostUSD(model: "claude-3-5-sonnet", usage: double)
        #expect(singleCost != nil)
        #expect(doubleCost == singleCost.map { $0 * 2 })
    }

    /// Cached input is priced at the cache's own rate: a read at the vendor's discount, an
    /// Anthropic cache write at its surcharge, and the rest of the input at the full rate.
    @Test func cacheReadsAndWritesArePricedAtTheirOwnRates() throws {
        let plain = try #require(ModelPricing.estimatedCostUSD(model: "claude-3-5-sonnet",
                                                               usage: AgentUsage(inputTokens: 1_000_000, outputTokens: 0)))
        let cached = try #require(ModelPricing.estimatedCostUSD(model: "claude-3-5-sonnet", usage: AgentUsage(
            inputTokens: 1_000_000, outputTokens: 0, cacheReadTokens: 600_000, cacheWriteTokens: 200_000)))
        // 200k uncached at $3/M, 600k read at 10% and 200k written at 125%.
        #expect(abs(plain - 3) < 1e-9)
        #expect(abs(cached - (0.6 + 0.18 + 0.75)) < 1e-9)

        // OpenAI and Gemini discount reads and charge no write surcharge.
        let gpt = try #require(ModelPricing.estimatedCostUSD(model: "gpt-5", usage: AgentUsage(
            inputTokens: 1_000_000, outputTokens: 0, cacheReadTokens: 1_000_000)))
        #expect(abs(gpt - 0.125) < 1e-9)
        // A model without cache pricing charges cached input as input, and counts never exceed it.
        let llama = try #require(ModelPricing.estimatedCostUSD(model: "llama-3.3-70b", usage: AgentUsage(
            inputTokens: 1_000_000, outputTokens: 0, cacheReadTokens: 2_000_000)))
        #expect(abs(llama - 0.59) < 1e-9)
    }

    @Test func gpt61TerraUsesItsPublishedRates() throws {
        // The extraction log's run: 27,234 prompt + 5,716 completion tokens.
        let cost = try #require(ModelPricing.estimatedCostUSD(
            model: "gpt-6.1-terra", usage: AgentUsage(inputTokens: 27_234, outputTokens: 5_716)))
        #expect(abs(cost - (27_234 * 1e-6 + 5_716 * 5e-6)) < 1e-9)
    }

    @Test func theProvidersOwnPriceComesBeforeTheCatalogs() throws {
        let usage = AgentUsage(inputTokens: 1_000, outputTokens: 100, cacheReadTokens: 400, cacheWriteTokens: 100)
        let price = ModelPrice(input: 0.01, output: 0.1, cacheRead: 0.001)
        let cost = try #require(ModelPricing.estimatedCostUSD(model: "gpt-4o", usage: usage, price: price))
        #expect(abs(cost - (500 * 0.01 + 400 * 0.001 + 100 * 0.01 + 100 * 0.1)) < 1e-9)
        #expect(ModelPricing.estimatedCostUSD(model: "unlisted", usage: usage, price: ModelPrice(input: 0, output: 0)) == 0)
    }
}
