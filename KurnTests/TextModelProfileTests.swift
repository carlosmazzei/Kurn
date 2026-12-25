//
//  TextModelProfileTests.swift
//  KurnTests
//
//  A provider's own recent report comes first, whichever provider that is, and
//  the catalog fills in what it leaves out.
//

import AgentHarness
import Foundation
import KurnCore
import KurnProviders
import Testing
@testable import Kurn

struct TextModelProfileTests {
    private static let model = "~vendor/unlisted-latest"

    private func isolatedStore() throws -> ModelContextWindowStore {
        ModelContextWindowStore(defaults: try #require(UserDefaults(suiteName: "TextModelProfileTests.\(UUID())")))
    }

    private static let custom = AIProvider(id: "local", displayName: "Local", kind: .openAICompatible,
                                           baseURLString: "https://llm.example.com/v1")

    @Test(arguments: [AIProvider.openRouter, .groq, .openAI, .anthropic, .google, custom])
    func anUncataloguedModelWritesAsMuchAsItsProviderReports(provider: AIProvider) throws {
        let facts = try isolatedStore()
        let unknown = TextModelProfile.resolve(provider: provider, model: Self.model, facts: facts)
        #expect(unknown.outputLimit == nil)
        #expect(unknown.summaryOutputTokens == LLMHTTP.summaryMaxOutputTokens)

        facts.recordLimits([Self.model: AgentModelLimits(contextWindowTokens: 1_048_576, maxOutputTokens: 943_718)], provider: provider)
        let known = TextModelProfile.resolve(provider: provider, model: Self.model, facts: facts)
        #expect(known.outputLimit == TextModelProfile.reportedOutputCap)
        #expect(known.summaryOutputTokens == TextModelProfile.reportedOutputCap)
        #expect(TextGenerationOptions.knowledgeExtraction(for: provider, modelOutputLimit: known.outputLimit).maxOutputTokens == 32_768)
    }

    @Test func aReportedLimitStaysWithinHalfTheWindow() throws {
        let facts = try isolatedStore()
        facts.recordLimits([Self.model: AgentModelLimits(contextWindowTokens: 16_384, maxOutputTokens: 16_384)], provider: .openRouter)
        #expect(TextModelProfile.resolve(provider: .openRouter, model: Self.model, facts: facts).outputBudget == 8_192)
    }

    @Test func aFreshReportComesBeforeTheCatalogAndAnOldOneAfterIt() throws {
        let suite = "TextModelProfileTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let start = Date()
        let model = "claude-sonnet-5-5"
        let facts = ModelContextWindowStore(defaults: defaults, now: { start })
        for id in [model, Self.model] {
            facts.recordLimits([id: AgentModelLimits(contextWindowTokens: 200_000, maxOutputTokens: 10_000, fetchedAt: start)], provider: .anthropic)
        }
        #expect(TextModelProfile.resolve(provider: .anthropic, model: model, facts: facts).outputLimit == 10_000)

        let later = ModelContextWindowStore(defaults: defaults, now: { start.addingTimeInterval(48 * 60 * 60) })
        #expect(TextModelProfile.resolve(provider: .anthropic, model: model, facts: later).outputLimit
            == ModelContextCatalog.maxOutputTokens(for: model))
        #expect(TextModelProfile.resolve(provider: .anthropic, model: Self.model, facts: later).outputLimit == 10_000)
    }

    @MainActor @Test func eachModelInUseIsAskedAboutOnce() throws {
        let settings = AppSettings(defaults: try #require(UserDefaults(suiteName: "TextModelProfileTests.\(UUID())")))
        let models = ProviderModelMetadataService.modelsInUse(settings)
        #expect(models.first?.provider == settings.aiProvider)
        #expect(!models.enumerated().contains { index, use in models.dropFirst(index + 1).contains(use) })
    }

    @Test(arguments: [AIProvider.openRouter, custom])
    func onlyAModelReportedAsThinkingByDefaultIsAskedToThinkLess(provider: AIProvider) throws {
        let facts = try isolatedStore()
        #expect(TextModelProfile.resolve(provider: provider, model: Self.model, facts: facts).reasoningEffort == nil)
        facts.recordListing([Self.model: ListedModelFacts(canLowerReasoning: true), "other": ListedModelFacts()], provider: provider)
        #expect(TextModelProfile.resolve(provider: provider, model: Self.model, facts: facts).reasoningEffort == "low")
        #expect(TextModelProfile.resolve(provider: provider, model: "other", facts: facts).reasoningEffort == nil)
        #expect(TextModelProfile.resolve(provider: .groq, model: Self.model, facts: facts).reasoningEffort == nil)
    }

    @Test func openAIsOwnRuleNeedsNoReport() throws {
        let facts = try isolatedStore()
        #expect(TextModelProfile.resolve(provider: .openAI, model: "gpt-6.1-terra", facts: facts).reasoningEffort == "low")
        #expect(TextModelProfile.resolve(provider: .openAI, model: "gpt-4o", facts: facts).reasoningEffort == nil)
        #expect(TextModelProfile.resolve(provider: .openRouter, model: "gpt-6.1-terra", facts: facts).reasoningEffort == nil)
    }
}
