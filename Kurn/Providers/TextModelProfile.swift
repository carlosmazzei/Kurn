//
//  TextModelProfile.swift
//  Kurn
//
//  What a text request asks of a model: how much it may write and how hard it
//  thinks. Every vendor client, the context budget and Knowledge extraction read
//  it here, so a rule holds for every provider. What the provider's own API recently
//  reported answers first; the catalog is the fallback for what it leaves out.
//

import AgentHarness
import Foundation
import KurnCore
import KurnProviders

struct TextModelProfile: Sendable, Equatable {
    /// The most the model may write; nil when neither the catalog nor the provider says.
    let outputLimit: Int?
    /// The output budget of a summary, and the one chat and documents grow to. It is kept within half the window so
    /// input and output always fit together; nil when the limit is unknown.
    let outputBudget: Int?
    /// The effort sent with chat, document and extraction requests, or nil to leave the model alone. Thinking counts
    /// against the output budget, so a model that thinks hard by default can spend all of it before it answers.
    let reasoningEffort: String?

    var summaryOutputTokens: Int { outputBudget ?? LLMHTTP.summaryMaxOutputTokens }

    /// For a model the catalog has not reviewed: a reported limit can be its whole window, and a vendor may hold credit
    /// for all that is asked.
    static let reportedOutputCap = 32_768

    static func resolve(provider: AIProvider, model: String, facts: ModelContextWindowStore = .shared) -> Self {
        let output = output(provider: provider, model: model, facts: facts)
        return Self(outputLimit: output?.limit, outputBudget: output?.budget,
                    reasoningEffort: lowersReasoning(provider: provider, model: model, facts: facts) ? "low" : nil)
    }

    private static func output(provider: AIProvider, model: String, facts: ModelContextWindowStore) -> (limit: Int, budget: Int)? {
        // A fresh report, else the catalog; a report past its day counts only where the catalog has nothing.
        let resolved = facts.resolution(for: provider, model: model)
        let reported = facts.limits(for: provider, model: model)
        guard let stated = resolved.maxOutputTokens ?? reported?.maxOutputTokens else { return nil }
        let limit = ModelContextCatalog.maxOutputTokens(for: model) == nil ? min(reportedOutputCap, stated) : stated
        let window = resolved.source == .fixedFallback ? reported?.contextWindowTokens : resolved.contextWindowTokens
        return (limit, max(1, window.map { min(limit, $0 / 2) } ?? limit))
    }

    /// OpenAI documents the effort for its own models; any other endpoint is sent one only for a model it reported as
    /// thinking by default and taking a low effort, since an unknown parameter can be rejected.
    private static func lowersReasoning(provider: AIProvider, model: String, facts: ModelContextWindowStore) -> Bool {
        if provider.id == AIProvider.openAI.id { return OpenAIChatRequest.usesLowReasoningEffort(model) }
        return facts.listedFacts(for: provider, model: model)?.canLowerReasoning == true
    }
}
