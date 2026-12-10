import AgentHarness
import Foundation
import KurnCore
@testable import Kurn

/// K7.0: the answer as the app gives it. `HarnessChatService` prepares the run (its source, document and knowledge tools,
/// system prompt, planned limits, prompt caching, context window and price table) over a library holding the fixture's
/// meetings, and the evaluation only chooses which parts of the library the scope lets it read. Nothing here rebuilds
/// what the app builds, so a change to the chat's tools or prompt moves the evaluation with it.
extension KnowledgeAskEvalRunner {
    /// What the scope of `variant` lets the harness read; nil for the variants that do not run it.
    static func scope(for variant: Variant, meetings: Set<UUID>) -> ChatSourceScope? {
        let parts: Set<ChatSourcePart>
        switch variant {
        case .sources: parts = [.transcript, .summary]
        case .knowledge: parts = [.knowledge]
        case .combined: parts = [.transcript, .summary, .attachments, .knowledge]
        case .closedBook, .fullTranscript: return nil
        }
        return ChatSourceScope(kind: .meetings, selectedIDs: meetings, parts: parts)
    }

    /// The app's chat service with the evaluation's two seams: the knowledge a run may read (the fixture's golden
    /// assertions under a policy naming the provider) and no metadata request. Everything else is the production default.
    func harnessService(fixture: KnowledgeAskEvalFixture) -> HarnessChatService {
        // The day the fixture's questions are asked on, as the other variants are told, not the real clock.
        let today = fixture.today
        return HarnessChatService(
            isWikiEnabled: { false }, isKnowledgeEnabled: { true },
            contextWindows: ModelContextWindowStore(defaults: UserDefaults(suiteName: "ask-eval-\(UUID().uuidString)") ?? .standard),
            knowledge: Self.knowledgeSource(fixture: fixture, provider: target.provider),
            now: { today }, timeZone: .gmt,
            refreshMetadata: { _, _, _ in .unsupported })
    }

    func harnessAnswer(_ question: KnowledgeAskEvalFiles.Question, variant: Variant, fixture: KnowledgeAskEvalFixture,
                       library: KnowledgeAskEvalLibrary) async throws -> Answer {
        guard let scope = Self.scope(for: variant, meetings: fixture.meetingIDs) else { throw EvalError.invalidInput("variant") }
        let run = try await harnessService(fixture: fixture).prepare(
            model: model, provider: target.provider, modelIdentifier: target.modelIdentifier, context: library.context,
            scope: scope, workspace: ChatDocumentWorkspace(), history: [], question: question.question)
        let recorder = ToolOutputRecorder()
        let tools = run.tools.map { Self.recording($0, into: recorder) }
        var outcome: AgentRunOutcome?
        var toolCalls = 0
        var toolNames: [(name: String, failed: Bool)] = []
        for try await event in run.harness.run(systemPrompt: run.systemPrompt, history: run.history, prompt: run.question,
                                               tools: tools, contextResolution: run.resolution, context: run.context) {
            switch event {
            case .toolFinished(_, let name, _, let failed): toolCalls += 1; toolNames.append((name, failed))
            case .runFinished(let finished): outcome = finished
            default: break
            }
        }
        guard let finished = outcome else { throw EvalError.noOutcome }
        return Answer(text: finished.finalText, toolOutput: recorder.text, toolCalls: toolCalls,
                      stop: finished.stopReason.rawValue, usage: finished.totalUsage,
                      estimatedCostUSD: finished.estimatedCostUSD, toolNames: Self.loggable(toolNames, offered: run.tools))
    }

    /// The app's client for `target` as a text provider, for the summaries the `sources` variants read.
    static func llm(_ target: LiveProviderSmokeTests.Target, key: String, model: String) -> any LLMProvider {
        switch target.provider.kind {
        case .anthropic: AnthropicProvider(provider: target.provider, apiKey: key, model: model)
        case .googleGemini: GoogleProvider(provider: target.provider, apiKey: key, model: model)
        default: OpenAIProvider(provider: target.provider, apiKey: key, model: model)
        }
    }
}
