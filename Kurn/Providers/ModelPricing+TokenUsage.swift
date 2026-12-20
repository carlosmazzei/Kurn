//
//  ModelPricing+TokenUsage.swift
//  Kurn
//
//  The price of a summary's plain token count, which a provider reports as
//  `TokenUsage` (no cache split): the same as an uncached agent request. The
//  price table itself is KurnProviders' `ModelPricing`.
//

import AgentHarness
import KurnProviders

extension ModelPricing {
    /// Estimated USD cost of `usage` under `model`, or `nil` when the model
    /// isn't recognized.
    static func estimatedCostUSD(model: String, usage: TokenUsage) -> Double? {
        estimatedCostUSD(model: model, usage: AgentUsage(inputTokens: usage.promptTokens, outputTokens: usage.completionTokens))
    }
}
