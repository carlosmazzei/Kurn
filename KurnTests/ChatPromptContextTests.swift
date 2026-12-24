import AgentHarness
import Foundation
import Testing
@testable import Kurn

/// The chat prompt's user context (today's date, time zone, locale) and the reasoning level a
/// request carries for a provider and model.
@MainActor
struct ChatPromptContextTests {
    private let now = Date(timeIntervalSince1970: 1_794_700_800) // 2026-11-15T00:00:00Z

    @Test func theUserContextIsTheLocalDayInEnglish() throws {
        let saoPaulo = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        let text = HarnessChatService.userContext(now: now, timeZone: saoPaulo, locale: Locale(identifier: "pt_BR"))
        // Midnight UTC is still the evening before in São Paulo.
        #expect(text.contains("today is Saturday, 2026-11-14"))
        #expect(text.contains("America/Sao_Paulo, UTC-03:00") && text.contains("locale pt_BR"))
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        #expect(HarnessChatService.userContext(now: now, timeZone: tokyo, locale: Locale(identifier: "ja_JP"))
            .contains("Sunday, 2026-11-15 (time zone Asia/Tokyo, UTC+09:00"))
    }

    @Test func theContextSitsBetweenTheInstructionsAndTheDocuments() throws {
        let prompt = try HarnessChatService.system(artifacts: [], now: now, timeZone: .gmt, locale: Locale(identifier: "en_US"))
        #expect(prompt.sections.map(\.name) == ["instructions", "user_context", "documents"])
        #expect(prompt.sections[0].text == HarnessChatService.instructions)
        // Another day changes only the context section.
        let tomorrow = try HarnessChatService.system(artifacts: [], now: now.addingTimeInterval(86_400), timeZone: .gmt,
                                                     locale: Locale(identifier: "en_US"))
        #expect(prompt.patch(to: tomorrow).changes.map(\.name) == ["user_context"])
    }

    @Test func theKnowledgePolicyFollowsTheInstructionsOnlyWhenKnowledgeIsOffered() throws {
        let prompt = try HarnessChatService.system(artifacts: [], knowledge: .tools, now: now, timeZone: .gmt,
                                                   locale: Locale(identifier: "en_US"))
        #expect(prompt.sections.map(\.name) == ["instructions", "user_context", "documents", "knowledge_policy"])
        #expect(prompt.sections[3].text == HarnessChatService.knowledgePolicy)
        for tool in ["get_coverage", "search_knowledge", "read_transcript", "get_context_pack"] {
            #expect(HarnessChatService.knowledgePolicy.contains(tool))
        }
        // Each route names its own tools, not just somewhere in the prompt.
        let routes: [(String, [String])] = [
            ("- Local", ["resolve_entity", "get_context_pack", "get_entity"]),
            ("- Temporal", ["compare_state", "get_timeline", "trace_influence"]),
            ("- Said by", ["as_of", "search_knowledge", "get_entity"]),
            ("- Open work", ["list_open_actions"]),
            ("- Links", ["get_graph", "includeInferred"]),
            ("- Global", ["search_communities", "get_community"]),
            ("- Verbatim", ["transcript tools"])
        ]
        let lines = HarnessChatService.knowledgePolicy.split(separator: "\n").map(String.init)
        for (prefix, tools) in routes {
            let line = try #require(lines.first { $0.hasPrefix(prefix) })
            for tool in tools { #expect(line.contains(tool)) }
        }
        let without = try HarnessChatService.system(artifacts: [], now: now, timeZone: .gmt, locale: Locale(identifier: "en_US"))
        #expect(!without.sections.map(\.name).contains("knowledge_policy"))
        // Gaining or losing knowledge patches only the policy section, which replay appends last.
        #expect(without.patch(to: prompt).changes.map(\.name) == ["knowledge_policy"])
        #expect(prompt.patch(to: without).changes.map { $0.text == nil } == [true])
        // Replaying each patch rebuilds the target prompt, order and removal included.
        #expect(without.applying(without.patch(to: prompt)) == prompt)
        #expect(prompt.applying(prompt.patch(to: without)) == without)
    }

    private func isolatedStore(_ name: String) throws -> (ModelContextWindowStore, UserDefaults) {
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return (ModelContextWindowStore(defaults: defaults, now: { Date(timeIntervalSince1970: 1_794_700_800) }), defaults)
    }

    @Test func aLevelIsSentOnlyWhereTheModelCanTakeIt() throws {
        let (store, _) = try isolatedStore("ChatPromptContextTests.offer")
        let gpt = ChatReasoningPreference.capabilities(provider: .openAI, model: "gpt-5.4", store: store)
        #expect(ChatReasoningPreference.api(for: .openAI) == "openAIResponses")
        #expect(ChatReasoningPreference.level(.high, provider: .openAI, capabilities: gpt) == .high)
        #expect(ChatReasoningPreference.level(nil, provider: .openAI, capabilities: gpt) == nil)
        // A model known not to reason gets none.
        let older = ChatReasoningPreference.capabilities(provider: .openAI, model: "gpt-4.1-mini", store: store)
        #expect(!ChatReasoningPreference.isOffered(provider: .openAI, capabilities: older))
        #expect(ChatReasoningPreference.level(.low, provider: .openAI, capabilities: older) == nil)
        // An official vendor with an unknown model is offered; a compatible endpoint is not.
        let claude = ChatReasoningPreference.capabilities(provider: .anthropic, model: "claude-sonnet-4-5", store: store)
        #expect(claude.reasoning == .unknown && ChatReasoningPreference.isOffered(provider: .anthropic, capabilities: claude))
        let groq = ChatReasoningPreference.capabilities(provider: .groq, model: "llama-3.3-70b-versatile", store: store)
        #expect(ChatReasoningPreference.api(for: .groq) == "openAI")
        #expect(!ChatReasoningPreference.isOffered(provider: .groq, capabilities: groq))
    }

    @Test func whatTheProviderReportedOverridesTheCatalog() throws {
        let (store, defaults) = try isolatedStore("ChatPromptContextTests.reported")
        defaults.set("high", forKey: AppSettings.Keys.chatReasoningLevel)
        // An uncatalogued Gemini model is offered until its metadata says it does not think.
        #expect(ChatReasoningPreference.level(for: .google, model: "gemini-new", defaults: defaults, store: store) == .high)
        store.recordCapabilities(AgentReportedCapabilities(reasoning: false, fetchedAt: Date(timeIntervalSince1970: 1_794_700_800)),
                                 provider: .google, model: "gemini-new")
        #expect(ChatReasoningPreference.level(for: .google, model: "gemini-new", defaults: defaults, store: store) == nil)
    }

    @Test func theStoredChoiceRoundTrips() throws {
        let (store, defaults) = try isolatedStore("ChatPromptContextTests")
        #expect(ChatReasoningPreference.stored(defaults) == nil)
        defaults.set("medium", forKey: AppSettings.Keys.chatReasoningLevel)
        #expect(ChatReasoningPreference.stored(defaults) == .medium)
        defaults.set("extreme", forKey: AppSettings.Keys.chatReasoningLevel)
        #expect(ChatReasoningPreference.stored(defaults) == nil)
        #expect(ChatReasoningPreference.level(for: .openAI, model: "gpt-5.4", defaults: defaults, store: store) == nil)
        defaults.set("low", forKey: AppSettings.Keys.chatReasoningLevel)
        #expect(ChatReasoningPreference.level(for: .openAI, model: "gpt-5.4", defaults: defaults, store: store) == .low)
    }

    @Test func theFactorySetsTheLevelOnEachVendorsClient() throws {
        let openAI = ProviderFactory.applying(.high, to: OpenAIProvider(apiKey: "k"))
        #expect((openAI as? OpenAIProvider)?.reasoning == .high)
        let anthropic = ProviderFactory.applying(.low, to: AnthropicProvider(apiKey: "k"))
        #expect((anthropic as? AnthropicProvider)?.reasoning == .low)
        let google = ProviderFactory.applying(.medium, to: GoogleProvider(apiKey: "k"))
        #expect((google as? GoogleProvider)?.reasoning == .medium)
    }
}
