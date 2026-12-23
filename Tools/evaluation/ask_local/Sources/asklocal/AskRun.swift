import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import LineModel
@testable import Kurn

struct Setup {
    let fixture: KnowledgeAskEvalFixture
    let reader: FixtureReader
    let tools: [AgentTool]
    let workspace: ChatDocumentWorkspace
    let system: String
    let limits: AgentLimits
}

@MainActor
func setup(_ fixture: KnowledgeAskEvalFixture, variant: String, summaries: [String: String]) async throws -> Setup {
    let reader = FixtureReader(fixture, summaries: summaries), workspace = ChatDocumentWorkspace(), provider = AIProvider.anthropic
    let offersKnowledge = variant == "knowledge_plus_sources"
    let scope = ChatSourceScope(kind: .meetings, selectedIDs: fixture.meetingIDs,
                                parts: offersKnowledge ? [.transcript, .summary, .attachments, .knowledge] : [.transcript, .summary])
    let today = fixture.today
    var tools = ChatSourceTools.make(reader: reader, allowedMeetingIDs: fixture.meetingIDs, scope: scope) + ChatDocumentTools.make(workspace: workspace)
    var brief: String?
    if offersKnowledge {
        let source = KnowledgeAskEvalRunner.knowledgeSource(fixture: fixture, provider: provider)
        tools += ChatKnowledgeTools.make(source: source, meetings: fixture.meetingIDs, provider: provider, now: { today })
        brief = await ChatKnowledgeBrief.text(source: source, meetings: fixture.meetingIDs, provider: provider)
    }
    let system = try HarnessChatService.system(artifacts: [], knowledge: offersKnowledge, brief: brief, now: today, timeZone: .gmt,
                                               locale: Locale(identifier: "en_US")).text
    return Setup(fixture: fixture, reader: reader, tools: tools, workspace: workspace, system: system,
                 limits: AgentBudgetPlanner.limits(for: reader.workload))
}
func write(_ value: JSONValue) throws { FileHandle.standardOutput.write(Data((try value.encodedString() + "\n").utf8)) }
func load(_ path: String) -> [String: String] {
    (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: URL(fileURLWithPath: path)))) ?? [:]
}

/// One question through `NativeHarness` with the app's tools, limits, retry policy and declined confirmations.
@MainActor
func ask(_ item: KnowledgeAskEvalFiles.Question, _ made: Setup, model: String) async throws -> JSONValue {
    let window = ModelContextWindows.resolve(model: model)
    let harness = NativeHarness(model: LineModel(send: { try write($0) }, receive: { readLine() }), limits: made.limits,
                                contextPolicy: AgentContextPolicy(contextWindow: window.contextWindowTokens, maxOutputTokens: window.maxOutputTokens),
                                retryPolicy: .none, confirm: { _ in false })
    let earlier = item.earlier.map { "(Earlier in this conversation the person asked: \($0.question)\nand you answered: \($0.answer))\n\n" } ?? ""
    var calls: [JSONValue] = [], outcome: AgentRunOutcome?
    let tools = made.tools
    for try await event in harness.run(systemPrompt: made.system, history: [], prompt: earlier + item.question, tools: tools) {
        switch event {
        case .toolFinished(_, let name, _, let failed): calls.append(.object(["name": .string(name), "failed": .bool(failed)]))
        case .runFinished(let finished): outcome = finished
        default: break
        }
    }
    guard let outcome else { throw LineModel.Failure(description: "no outcome") }
    let documents = await made.workspace.snapshot()
    return .object([
        "text": .string(outcome.finalText), "stop": .string(outcome.stopReason.rawValue), "calls": .array(calls),
        "input": .number(Double(outcome.totalUsage.inputTokens)), "output": .number(Double(outcome.totalUsage.outputTokens)),
        "documents": .array(documents.map { .object(["title": .string($0.title), "markdown": .string($0.markdown)]) })
    ])
}
