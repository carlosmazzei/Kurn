//
//  ModelPricing.swift
//  Kurn
//
//  Approximate USD cost per token for chat models this app's cloud providers
//  commonly serve, so the chat UI can show a rough per-answer cost alongside
//  the token counts a provider's own API reports (`TokenUsage`). Deliberately
//  narrow and best-effort: vendor pricing changes over time and varies by
//  tier/region, and the catalog cannot track that — a model it doesn't
//  recognize (a custom endpoint, a brand-new release) shows token counts
//  with no cost rather than a guess, which is why every call site treats a
//  `nil` result as "no estimate available", never as zero.
//

import AgentHarness
import Foundation

enum ModelPricing {
    /// The list price for `model`, from the model catalog (`catalog/model-catalog-v1.json`): an
    /// installed remote catalog's exact entry, else the bundled one, else the family whose ID
    /// prefix matches longest (so "gpt-4o-mini-2024-07-18" is priced as "gpt-4o-mini", not as the
    /// shorter "gpt-4o"). Figures are list prices at the catalog's review date and will drift;
    /// update them in the JSON, never here. A model the catalog does not recognize has no price.
    private static func rate(for model: String) -> (input: Double, output: Double, cacheRead: Double, cacheWrite: Double)? {
        guard let price = ModelCatalog.pricing(for: model) else { return nil }
        // The catalog quotes USD per million tokens; dividing once here keeps the cost a plain
        // multiplication. Cache reads and writes are the vendor's multiples of the input rate.
        return (price.inputPerMillion / 1_000_000, price.outputPerMillion / 1_000_000, price.cacheRead, price.cacheWrite)
    }

    /// Estimated USD cost of `usage` under `model`, or `nil` when the model
    /// isn't recognized.
    static func estimatedCostUSD(model: String, usage: TokenUsage) -> Double? {
        estimatedCostUSD(model: model, usage: AgentUsage(inputTokens: usage.promptTokens, outputTokens: usage.completionTokens))
    }

    /// Estimated USD cost of an agent request's `usage`: the input it read from or wrote to the
    /// provider's prompt cache at the cache's own rate, the rest of the input and the output at the
    /// model's. Cached counts are part of `inputTokens`, never added to it.
    static func estimatedCostUSD(model: String, usage: AgentUsage) -> Double? {
        guard let rate = rate(for: model) else { return nil }
        let read = min(usage.cacheReadTokens ?? 0, usage.inputTokens)
        let written = min(usage.cacheWriteTokens ?? 0, usage.inputTokens - read)
        let uncached = usage.inputTokens - read - written
        return (Double(uncached) + Double(read) * rate.cacheRead + Double(written) * rate.cacheWrite) * rate.input
            + Double(usage.outputTokens) * rate.output
    }
}
