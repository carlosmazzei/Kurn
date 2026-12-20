//
//  DefaultModelCatalogTests.swift
//  KurnTests
//
//  Each built-in provider's `defaultModel` must resolve against the bundled
//  catalogs and price table it is presented alongside: a default the catalogs
//  do not know would ship with no context window, no capability facts and no
//  cost estimate.
//

import AgentHarness
import KurnProviders
import Testing
@testable import Kurn

struct DefaultModelCatalogTests {

    @Test func openAIDefaultResolvesPriceWindowAndCapabilities() throws {
        let model = AIProvider.openAI.defaultModel
        #expect(model == "gpt-6.1-terra")
        let cost = try #require(ModelPricing.estimatedCostUSD(
            model: model, usage: TokenUsage(promptTokens: 1_000_000, completionTokens: 1_000_000)))
        #expect(abs(cost - (1 + 5)) < 1e-9)
        let window = try #require(ModelContextCatalog.entry(for: model))
        #expect(window.tokens == 1_050_000 && window.maxOutputTokens == 128_000)
        let capabilities = ModelCapabilityCatalog.resolve(api: "openAIResponses", model: model)
        #expect(capabilities.tools == .supported && capabilities.reasoning == .supported
                && capabilities.imageInput == .supported && capabilities.promptCache == .automatic)
    }

    @Test func anthropicDefaultResolvesPriceWindowAndCapabilities() throws {
        let model = AIProvider.anthropic.defaultModel
        #expect(model == "claude-sonnet-5-5")
        let cost = try #require(ModelPricing.estimatedCostUSD(
            model: model, usage: TokenUsage(promptTokens: 1_000_000, completionTokens: 1_000_000)))
        #expect(abs(cost - (2 + 10)) < 1e-9)
        let window = try #require(ModelContextCatalog.entry(for: model))
        #expect(window.tokens == 1_000_000 && window.maxOutputTokens == 128_000)
        let capabilities = ModelCapabilityCatalog.resolve(api: "anthropic", model: model)
        #expect(capabilities.tools == .supported && capabilities.reasoning == .supported
                && capabilities.imageInput == .supported && capabilities.promptCache == .explicit)
    }

    @Test func geminiDefaultResolvesPriceWindowAndCapabilities() throws {
        let model = AIProvider.google.defaultModel
        #expect(model == "gemini-4-hydrogen")
        let cost = try #require(ModelPricing.estimatedCostUSD(
            model: model, usage: TokenUsage(promptTokens: 1_000_000, completionTokens: 1_000_000)))
        #expect(abs(cost - (1.5 + 7.5)) < 1e-9)
        let window = try #require(ModelContextCatalog.entry(for: model))
        #expect(window.tokens == 1_048_576 && window.maxOutputTokens == 65_536)
        let capabilities = ModelCapabilityCatalog.resolve(api: "gemini", model: model)
        #expect(capabilities.tools == .supported && capabilities.reasoning == .supported
                && capabilities.imageInput == .supported && capabilities.promptCache == .automatic)
    }

    @Test func groqDefaultResolvesPriceWindowAndCapabilities() throws {
        let model = AIProvider.groq.defaultModel
        #expect(model == "openai/gpt-oss-120b")
        let cost = try #require(ModelPricing.estimatedCostUSD(
            model: model, usage: TokenUsage(promptTokens: 1_000_000, completionTokens: 1_000_000)))
        #expect(abs(cost - (0.33 + 0.71)) < 1e-9)
        let window = try #require(ModelContextCatalog.entry(for: model))
        #expect(window.tokens == 131_072 && window.maxOutputTokens == 65_536)
        let capabilities = ModelCapabilityCatalog.resolve(api: "openAI", model: model)
        #expect(capabilities.tools == .supported && capabilities.reasoning == .supported
                && capabilities.imageInput == .unsupported)
    }
}
