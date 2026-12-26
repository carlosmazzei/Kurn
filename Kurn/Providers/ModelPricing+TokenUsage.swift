//
//  ModelPricing+TokenUsage.swift
//  Kurn
//
//  What a request cost at the price its own provider quotes, else at the
//  catalog's (`ModelContextWindowStore.price`). The arithmetic is KurnProviders'
//  `ModelPricing`.
//

import AgentHarness
import KurnProviders

extension ModelPricing {
    /// Estimated USD cost of `usage`, or `nil` when neither the provider nor the catalog has a price.
    static func estimatedCostUSD(provider: AIProvider, model: String, usage: AgentUsage,
                                 facts: ModelContextWindowStore = .shared) -> Double? {
        facts.price(for: provider, model: model).flatMap { estimatedCostUSD(model: model, usage: usage, price: $0) }
    }

    /// The same for a plain token count, which has no cache split.
    static func estimatedCostUSD(provider: AIProvider, model: String, usage: TokenUsage,
                                 facts: ModelContextWindowStore = .shared) -> Double? {
        estimatedCostUSD(provider: provider, model: model,
                         usage: AgentUsage(inputTokens: usage.promptTokens, outputTokens: usage.completionTokens), facts: facts)
    }
}
