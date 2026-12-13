//
//  ModelPricing.swift
//  Kurn
//
//  Approximate USD cost per token for chat models this app's cloud providers
//  commonly serve, so the chat UI can show a rough per-answer cost alongside
//  the token counts a provider's own API reports (`TokenUsage`). Deliberately
//  narrow and best-effort: vendor pricing changes over time and varies by
//  tier/region, and this table cannot track that — a model it doesn't
//  recognize (a custom endpoint, a brand-new release) shows token counts
//  with no cost rather than a guess, which is why every call site treats a
//  `nil` result as "no estimate available", never as zero.
//

import AgentHarness
import Foundation

enum ModelPricing {
    /// USD per single token. Vendors quote per 1M tokens; dividing once here
    /// keeps every call site a plain multiplication.
    private struct Rate {
        let input: Double
        let output: Double
        /// Prompt-cache reads and writes as fractions of the input rate: the vendor's own discount
        /// on a cached read and surcharge on writing the cache (Anthropic's five-minute cache).
        var cacheRead = 1.0
        var cacheWrite = 1.0
    }

    /// Matched by case-insensitive prefix against the configured model
    /// string (e.g. "gpt-4o-mini-2024-07-18" matches the "gpt-4o-mini"
    /// entry), longest prefix wins so a specific entry isn't shadowed by a
    /// shorter family match ("gpt-4o" vs "gpt-4o-mini"). Figures are
    /// approximate list prices as of this file's writing and will drift —
    /// update them when a provider's published pricing changes materially,
    /// but treat staleness as expected, not a bug to chase to zero.
    private static let rates: [(prefix: String, rate: Rate)] = [
        ("gpt-4o-mini", Rate(input: 0.15e-6, output: 0.6e-6, cacheRead: 0.5)),
        ("gpt-4o", Rate(input: 2.5e-6, output: 10e-6, cacheRead: 0.5)),
        ("gpt-4.1-mini", Rate(input: 0.4e-6, output: 1.6e-6, cacheRead: 0.25)),
        ("gpt-4.1", Rate(input: 2e-6, output: 8e-6, cacheRead: 0.25)),
        // developers.openai.com/api/docs/pricing (Standard, short context ≤272K; 2026-12-13).
        // Prompts over 272k input tokens cost more; not modelled. The gpt-6 and gpt-5.6 families
        // charge 30-minute cache writes at 1.25× input; gpt-5.5 and older list no cache write.
        ("gpt-6.3-astra", Rate(input: 8e-6, output: 40e-6, cacheRead: 0.05, cacheWrite: 1.25)),
        ("gpt-6.2-sol", Rate(input: 2e-6, output: 10e-6, cacheRead: 0.05, cacheWrite: 1.25)),
        ("gpt-6.2-astra", Rate(input: 8e-6, output: 40e-6, cacheRead: 0.05, cacheWrite: 1.25)),
        ("gpt-6.1-terra", Rate(input: 1e-6, output: 5e-6, cacheRead: 0.05, cacheWrite: 1.25)),
        ("gpt-6.1-sol", Rate(input: 2e-6, output: 10e-6, cacheRead: 0.05, cacheWrite: 1.25)),
        ("gpt-6-astra", Rate(input: 10e-6, output: 50e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("gpt-6-sol", Rate(input: 2e-6, output: 10e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("gpt-6-luna", Rate(input: 0.1e-6, output: 0.5e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("gpt-5.6-sol", Rate(input: 5e-6, output: 30e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("gpt-5.6-terra", Rate(input: 2e-6, output: 12e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("gpt-5.6-luna", Rate(input: 0.2e-6, output: 1.2e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("gpt-5.5", Rate(input: 5e-6, output: 30e-6, cacheRead: 0.1)),
        ("gpt-5.4-mini", Rate(input: 0.75e-6, output: 4.5e-6, cacheRead: 0.1)),
        ("gpt-5.4-nano", Rate(input: 0.2e-6, output: 1.25e-6, cacheRead: 0.1)),
        ("gpt-5.4", Rate(input: 2.5e-6, output: 15e-6, cacheRead: 0.1)),
        ("gpt-5.2", Rate(input: 1.75e-6, output: 14e-6, cacheRead: 0.1)),
        ("gpt-5.1", Rate(input: 1.25e-6, output: 10e-6, cacheRead: 0.1)),
        ("gpt-5", Rate(input: 1.25e-6, output: 10e-6, cacheRead: 0.1)),
        // platform.claude.com/docs/en/models/overview (2026-12-13): five-minute cache writes are
        // 1.25× input for every Claude; cache reads are the stated fraction of input (10% default).
        ("claude-fable-5-2", Rate(input: 8e-6, output: 40e-6, cacheRead: 0.025, cacheWrite: 1.25)),
        ("claude-fable-5-1", Rate(input: 10e-6, output: 50e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-opus-5-5", Rate(input: 4e-6, output: 20e-6, cacheRead: 0.05, cacheWrite: 1.25)),
        ("claude-sonnet-5-5", Rate(input: 2e-6, output: 10e-6, cacheRead: 0.05, cacheWrite: 1.25)),
        ("claude-haiku-5-5", Rate(input: 0.1e-6, output: 0.5e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-opus-5", Rate(input: 5e-6, output: 25e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-sonnet-5", Rate(input: 2e-6, output: 10e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-opus-4", Rate(input: 5e-6, output: 25e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-sonnet-4-6", Rate(input: 3e-6, output: 15e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-haiku-4-5", Rate(input: 1e-6, output: 5e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-3-5-haiku", Rate(input: 0.8e-6, output: 4e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-3-5-sonnet", Rate(input: 3e-6, output: 15e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude-opus", Rate(input: 15e-6, output: 75e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        ("claude", Rate(input: 3e-6, output: 15e-6, cacheRead: 0.1, cacheWrite: 1.25)),
        // ai.google.dev/gemini-api/docs/pricing (2026-12-13). The gemini-3.8-flash and
        // gemini-3.6-flash rates are promotional through 2026-12-31; gemini-4-argon is deprecated
        // 2026-12-15 and requests route to gemini-4-carbon. gemini-2.5-pro/flash are deprecated and
        // route to gemini-3.8-flash and gemini-3.5-flash-lite respectively.
        ("gemini-4-carbon", Rate(input: 4e-6, output: 20e-6, cacheRead: 0.05)),
        ("gemini-4-neon", Rate(input: 3e-6, output: 15e-6, cacheRead: 0.05)),
        ("gemini-4-hydrogen", Rate(input: 1.5e-6, output: 7.5e-6, cacheRead: 0.05)),
        ("gemini-4-argon", Rate(input: 4e-6, output: 20e-6, cacheRead: 0.05)),
        ("gemini-3.8-flash", Rate(input: 0.75e-6, output: 3.75e-6, cacheRead: 0.1)),
        ("gemini-3.6-flash", Rate(input: 0.75e-6, output: 3.75e-6, cacheRead: 0.1)),
        ("gemini-3.5-flash-lite", Rate(input: 0.3e-6, output: 2.5e-6, cacheRead: 0.1)),
        ("gemini-3.1-flash-lite", Rate(input: 0.25e-6, output: 1.5e-6, cacheRead: 0.1)),
        ("gemini-2.5-flash-lite", Rate(input: 0.1e-6, output: 0.4e-6, cacheRead: 0.1)),
        ("gemini-1.5-flash", Rate(input: 0.075e-6, output: 0.3e-6, cacheRead: 0.25)),
        ("gemini-1.5-pro", Rate(input: 1.25e-6, output: 5e-6, cacheRead: 0.25)),
        ("gemini", Rate(input: 1.25e-6, output: 5e-6, cacheRead: 0.25)),
        // console.groq.com/docs/models (2026-12-13), developer plan list prices. The model is stored
        // with or without the "openai/" vendor prefix, so both forms get a prefix.
        ("openai/gpt-oss-120b", Rate(input: 0.33e-6, output: 0.71e-6)),
        ("openai/gpt-oss-20b", Rate(input: 0.17e-6, output: 0.36e-6)),
        ("gpt-oss-120b", Rate(input: 0.33e-6, output: 0.71e-6)),
        ("gpt-oss-20b", Rate(input: 0.17e-6, output: 0.36e-6)),
        // llama-3.3-70b-versatile and llama-3.1-8b-instant are Enterprise-only on Groq since their
        // 2026-08-16 shutdown of the developer tier; kept for any stored selection still naming one.
        ("llama-3.3-70b", Rate(input: 0.59e-6, output: 0.79e-6)),
        ("llama-3.1-8b", Rate(input: 0.05e-6, output: 0.08e-6)),
        ("llama", Rate(input: 0.59e-6, output: 0.79e-6))
    ]

    /// The rate for `model`: an installed remote catalog's exact entry (`ModelCatalogOverlay`), which
    /// carries reviewed list prices between releases, else the longest matching prefix above.
    private static func rate(for model: String) -> Rate? {
        if let price = ModelCatalogOverlay.entry(for: model)?.entry.pricing {
            return Rate(input: price.inputPerMillion / 1_000_000, output: price.outputPerMillion / 1_000_000,
                        cacheRead: price.cacheRead, cacheWrite: price.cacheWrite)
        }
        let lowerModel = model.lowercased()
        return rates
            .filter({ lowerModel.hasPrefix($0.prefix) })
            .max(by: { $0.prefix.count < $1.prefix.count })?
            .rate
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
