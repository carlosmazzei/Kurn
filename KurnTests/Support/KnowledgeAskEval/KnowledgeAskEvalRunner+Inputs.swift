import Foundation
@testable import Kurn

/// K7.0: the workflow inputs, read strictly before the first paid call.
extension KnowledgeAskEvalRunner {
    /// The variants named in a workflow input; blank means `Variant.defaults`. A name that is not one is refused, never skipped.
    static func variants(from input: String) throws -> [Variant] {
        let names = input.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !names.isEmpty else { return Variant.defaults }
        return try names.map { name in
            guard let variant = Variant(rawValue: name) else { throw EvalError.invalidInput("variants") }
            return variant
        }
    }

    /// The provider a workflow input names (`openai`, `anthropic` or `google`); blank means OpenAI. A name that
    /// is not one is refused before any paid call, never replaced by another vendor.
    static func target(from input: String) throws -> LiveProviderSmokeTests.Target {
        let name = input.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { return LiveProviderSmokeTests.targets[0] }
        guard let target = LiveProviderSmokeTests.targets.first(where: { $0.name == name }) else {
            throw EvalError.invalidInput("provider")
        }
        return target
    }

    /// The model a workflow input names for `target`. Blank means the app default of an OpenAI-compatible
    /// provider; the eval wants an explicit choice for the other vendors, so a blank is refused before any
    /// paid call rather than spent on a request the run never picked.
    static func model(from input: String, for target: LiveProviderSmokeTests.Target) throws -> String {
        let name = input.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { return name }
        guard target.provider.kind == .openAICompatible else { throw EvalError.invalidInput("model") }
        return target.provider.defaultModel
    }

    /// The question limit in a workflow input; blank means all. Anything but a positive integer is refused.
    static func limit(from input: String, field: String = "limit") throws -> Int? {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        guard let count = Int(text), count > 0 else { throw EvalError.invalidInput(field) }
        return count
    }

    /// The first `limit` questions taking one of each kind and language in turn, in the set's own order within a kind. The
    /// first N of the file were all of one storyline, so a small run measured one kind of question.
    static func balanced(_ questions: [KnowledgeAskEvalFiles.Question], limit: Int?) -> [KnowledgeAskEvalFiles.Question] {
        guard let limit, limit < questions.count else { return questions }
        var groups: [[KnowledgeAskEvalFiles.Question]] = []
        var positions: [String: Int] = [:]
        for question in questions {
            let key = "\(question.kind)/\(question.language)"
            if let position = positions[key] {
                groups[position].append(question)
            } else {
                positions[key] = groups.count
                groups.append([question])
            }
        }
        var chosen: [KnowledgeAskEvalFiles.Question] = []
        for round in 0..<(groups.map(\.count).max() ?? 0) {
            for group in groups where round < group.count && chosen.count < limit { chosen.append(group[round]) }
        }
        return chosen
    }
}
