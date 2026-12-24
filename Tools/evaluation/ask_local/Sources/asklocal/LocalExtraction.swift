import AgentHarness
import Foundation
import KurnCore
import LineModel
@testable import Kurn

/// The app's text-generation route over the line channel: one completion asked for, one reply read.
struct LineLLM: LLMProvider {
    let provider = AIProvider.anthropic

    func summarize(systemPrompt: String, userPrompt: String) async throws -> SummaryResult {
        throw LineModel.Failure(description: "summaries are written by run.py")
    }

    func chat(systemPrompt: String, messages: [ChatMessage], options: TextGenerationOptions) async throws -> String {
        try write(.object([
            "system": .string(systemPrompt), "user": .string(messages.map(\.content).joined(separator: "\n\n")),
            "maxOutputTokens": .number(Double(options.maxOutputTokens)),
        ]))
        struct Reply: Decodable { let text: String?, truncated: Bool?, input: Int?, output: Int? }
        guard let line = readLine() else { throw CancellationError() }
        let reply = try JSONDecoder().decode(Reply.self, from: Data(line.utf8))
        if reply.truncated == true { throw AppError.generationTruncated }
        guard let text = reply.text else { throw LineModel.Failure(description: "a reply without text") }
        TokenUsageRecording.sink?.add(TokenUsage(promptTokens: reply.input ?? 0, completionTokens: reply.output ?? 0))
        return text
    }
}

/// The extractions already asked for, in one JSON file per fixture. A meeting the app would show as failed stays failed.
@MainActor
final class KnowledgeAskEvalRecords {
    private struct Entry: Codable { var made: KnowledgeAskEvalExtraction.Saved?, failed: String? }
    private struct Failed: Error {}

    private let file: URL
    private var saved: [String: Entry] = [:]
    /// A step that is not saved is refused instead of asked for.
    private let isReplayOnly: Bool
    /// Refused steps. The shared code reads one as a meeting whose extraction failed, which this is not.
    private(set) var unrecorded = 0

    init(_ path: String, isReplayOnly: Bool) throws {
        file = URL(fileURLWithPath: path)
        self.isReplayOnly = isReplayOnly
        if FileManager.default.fileExists(atPath: path) { saved = try JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: file)) }
    }

    static func key(_ step: String, _ parts: [String]) -> String {
        "\(step)-\(KnowledgeAskEvalFixture.digest(Data(parts.map { "\($0.utf8.count):\($0)" }.joined(separator: "|").utf8)))"
    }

    func extraction(_ key: String, make: () async throws -> KnowledgeAskEvalExtraction.Saved) async throws -> KnowledgeAskEvalExtraction.Saved {
        if saved[key] == nil {
            guard !isReplayOnly else {
                unrecorded += 1
                throw KnowledgeAskEvalRunner.EvalError.notRecorded
            }
            do {
                saved[key] = Entry(made: try await make())
            } catch let error as CancellationError {
                throw error
            } catch {
                saved[key] = Entry(failed: KnowledgeIdentityEvalRunner.failureCode(error))
            }
            try JSONEncoder().encode(saved).write(to: file, options: .atomic)
        }
        guard let made = saved[key]?.made else { throw Failed() }
        return made
    }
}

/// Standard output is the channel; what the shared evaluation code prints goes beside it.
func print(_ items: Any...) {
    FileHandle.standardError.write(Data((items.map { "\($0)" }.joined(separator: " ") + "\n").utf8))
}

/// What the app would hold for this fixture: extracted, linked by its automatic rules and scored against the golden claims.
@MainActor
func extracted(_ fixture: KnowledgeAskEvalFixture, model: String, records path: String, isReplayOnly: Bool) async throws
    -> KnowledgeAskEvalExtraction.Compiled {
    let records = try KnowledgeAskEvalRecords(path, isReplayOnly: isReplayOnly)
    let compiled = try await KnowledgeAskEvalExtraction.compile(fixture, llm: LineLLM(), provider: .anthropic, model: model, records: records)
    guard records.unrecorded == 0 else { throw KnowledgeAskEvalRunner.EvalError.notRecorded }
    return compiled
}
