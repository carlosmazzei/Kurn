//
//  ModelPricingTokenUsageTests.swift
//  KurnTests
//
//  The app's `TokenUsage` overload of KurnProviders' price table; the table
//  itself is tested in `Packages/KurnProviders/Tests`.
//

import AgentHarness
import KurnProviders
import Testing
@testable import Kurn

struct ModelPricingTokenUsageTests {
    @Test func aPlainTokenCountIsPricedAsAnUncachedAgentRequest() throws {
        let agent = try #require(ModelPricing.estimatedCostUSD(
            model: "claude-3-5-sonnet", usage: AgentUsage(inputTokens: 1_000_000, outputTokens: 500)))
        #expect(ModelPricing.estimatedCostUSD(
            model: "claude-3-5-sonnet", usage: TokenUsage(promptTokens: 1_000_000, completionTokens: 500)) == agent)
    }

    @Test func anUnrecognizedModelHasNoEstimate() {
        #expect(ModelPricing.estimatedCostUSD(
            model: "some-future-model-xyz", usage: TokenUsage(promptTokens: 10, completionTokens: 10)) == nil)
    }
}
