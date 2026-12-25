//
//  ModelPricing.swift
//  KurnProviders
//
//  Approximate USD cost per token for chat models this app's cloud providers
//  commonly serve, so the chat UI can show a rough per-answer cost alongside
//  the token counts a provider's own API reports (`AgentUsage`). Deliberately
//  narrow and best-effort: vendor pricing changes over time and varies by
//  tier/region, and the catalog cannot track that — a model it doesn't
//  recognize (a custom endpoint, a brand-new release) shows token counts
//  with no cost rather than a guess, which is why every call site treats a
//  `nil` result as "no estimate available", never as zero.
//

import AgentHarness
import Foundation

/// What a model costs, in USD per token.
public struct ModelPrice: Codable, Sendable, Equatable {
    public let input: Double
    public let output: Double
    public let cacheRead: Double
    public let cacheWrite: Double

    /// A cache rate left out is the plain input rate.
    public init(input: Double, output: Double, cacheRead: Double? = nil, cacheWrite: Double? = nil) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead ?? input
        self.cacheWrite = cacheWrite ?? input
    }

    /// The catalog quotes USD per million tokens, and cache reads and writes as multiples of the input rate.
    init(_ listed: ModelCatalogDocument.Pricing) {
        let input = listed.inputPerMillion / 1_000_000
        self.init(input: input, output: listed.outputPerMillion / 1_000_000,
                  cacheRead: input * listed.cacheRead, cacheWrite: input * listed.cacheWrite)
    }
}

public enum ModelPricing {
    /// The list price for `model`, from the model catalog (`catalog/model-catalog-v1.json`): an
    /// installed remote catalog's exact entry, else the bundled one, else the family whose ID
    /// prefix matches longest (so "gpt-4o-mini-2024-07-18" is priced as "gpt-4o-mini", not as the
    /// shorter "gpt-4o"). Figures are list prices at the catalog's review date and will drift;
    /// update them in the JSON, never here. A model the catalog does not recognize has no price.
    public static func catalogPrice(for model: String) -> ModelPrice? {
        ModelCatalog.pricing(for: model).map(ModelPrice.init)
    }

    /// Estimated USD cost of an agent request's `usage`: the input it read from or wrote to the
    /// provider's prompt cache at the cache's own rate, the rest of the input and the output at the
    /// model's. Cached counts are part of `inputTokens`, never added to it. `price` is the one the
    /// provider quotes; without it the catalog's is used.
    public static func estimatedCostUSD(model: String, usage: AgentUsage, price: ModelPrice? = nil) -> Double? {
        guard let price = price ?? catalogPrice(for: model) else { return nil }
        let read = min(usage.cacheReadTokens ?? 0, usage.inputTokens)
        let written = min(usage.cacheWriteTokens ?? 0, usage.inputTokens - read)
        let uncached = usage.inputTokens - read - written
        return Double(uncached) * price.input + Double(read) * price.cacheRead + Double(written) * price.cacheWrite
            + Double(usage.outputTokens) * price.output
    }
}
