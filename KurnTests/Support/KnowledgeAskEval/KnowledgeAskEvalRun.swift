import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K7.0: one whole evaluation, from the workflow's inputs (environment variables) to the report lines and the records.
/// `KURN_ASK_EVAL_LIMIT` caps the questions, one of each kind and language in turn; `_VARIANTS` picks variants; `_PROVIDER`
/// and `_JUDGE_PROVIDER` the vendors (OpenAI when blank; the judge follows the answering provider), `_MODEL` and
/// `_JUDGE_MODEL` the models (Anthropic and Google need an explicit one); `_CORPUS` the meetings (`written`, a generated
/// folder, or blank for the golden fixtures); `_GRADING=judge` sends every answer to the judge even when its key settles it;
/// `_OUTPUT` the records file to write, `_REPLAY` comma-separated ones to reuse, and `_REPLAY_ONLY=1` forbids any paid call.
@MainActor
struct KnowledgeAskEvalRun {
    typealias Runner = KnowledgeAskEvalRunner
    typealias Observation = KnowledgeAskEvalRunner.Observation

    let runner: Runner
    let summaryClient: any LLMProvider
    let variants: [Runner.Variant]
    let questions: [KnowledgeAskEvalFiles.Question]
    let corpus: URL?
    /// How many answers per variant to print in full; nil prints none.
    let debugCount: Int?
    let heading: String

    /// Nil when a key is missing, after saying whose. Every input is checked here, before the first paid call.
    init?(environment: [String: String]) throws {
        func input(_ name: String) -> String { environment["KURN_ASK_EVAL_\(name)"] ?? "" }
        let target = try Runner.target(from: input("PROVIDER"))
        let judgeTarget = try input("JUDGE_PROVIDER").trimmingCharacters(in: .whitespaces).isEmpty
            ? target : Runner.target(from: input("JUDGE_PROVIDER"))
        let model = try Runner.model(from: input("MODEL"), for: target)
        let judgeModel = try Runner.model(from: input("JUDGE_MODEL"), for: judgeTarget)
        guard ["", "auto", "judge"].contains(input("GRADING")) else { throw Runner.EvalError.invalidInput("grading") }
        let isReplayOnly = input("REPLAY_ONLY") == "1"
        // A replay sends nothing, so it needs no key; the value only fills the client's parameter.
        func key(_ target: LiveProviderSmokeTests.Target) -> String? {
            isReplayOnly ? "replay-only" : environment[target.keyVariable].flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let answerKey = key(target), let judgeKey = key(judgeTarget) else {
            let missing = [target, judgeTarget].filter { key($0) == nil }.map(\.name)
            print("[ask-eval] skipped=no_key providers=\(Set(missing).sorted().joined(separator: ","))")
            return nil
        }
        debugCount = try Runner.limit(from: input("DEBUG"), field: "debug_answers")
        let replays = input("REPLAY").split(separator: ",").map { URL(fileURLWithPath: String($0)) }
        guard !isReplayOnly || !replays.isEmpty else { throw Runner.EvalError.invalidInput("replay") }
        runner = Runner(
            model: LiveProviderSmokeTests.client(target, key: answerKey, model: model),
            judge: LiveProviderSmokeTests.client(judgeTarget, key: judgeKey, model: judgeModel),
            target: .init(provider: target.provider, modelIdentifier: model),
            judgeTarget: .init(provider: judgeTarget.provider, modelIdentifier: judgeModel),
            keepsDebugRecord: debugCount != nil,
            records: try KnowledgeAskEvalRecords(replaying: replays,
                                                 writingTo: input("OUTPUT").isEmpty ? nil : URL(fileURLWithPath: input("OUTPUT")),
                                                 isReplayOnly: isReplayOnly),
            usesAnswerKeys: input("GRADING") != "judge")
        summaryClient = Runner.llm(target, key: answerKey, model: model)
        variants = try Runner.variants(from: input("VARIANTS"))
        corpus = KnowledgeAskEvalFiles.corpus(input("CORPUS"))
        questions = Runner.balanced(try KnowledgeAskEvalFiles.questions(in: corpus), limit: try Runner.limit(from: input("LIMIT")))
        heading = "[ask-eval] provider=\(target.name) judge_provider=\(judgeTarget.name) model=\(model) judge=\(judgeModel)"
            + " questions=\(questions.count) variants=\(variants.map(\.rawValue).joined(separator: ","))"
    }

    init(runner: Runner, summaryClient: any LLMProvider, variants: [Runner.Variant], questions: [KnowledgeAskEvalFiles.Question],
         corpus: URL? = nil, debugCount: Int? = nil) {
        self.runner = runner
        self.summaryClient = summaryClient
        self.variants = variants
        self.questions = questions
        self.corpus = corpus
        self.debugCount = debugCount
        heading = "[ask-eval] questions=\(questions.count)"
    }

    @discardableResult
    func run() async throws -> [Runner.Variant: [Observation]] {
        // Every fixture the questions use, read once, and a configuration the knowledge tools cannot serve refused before any paid call.
        var fixtures: [String: KnowledgeAskEvalFixture] = [:]
        for name in Set(questions.map(\.fixture)).sorted() { fixtures[name] = try KnowledgeAskEvalFiles.fixture(name, in: corpus) }
        if let reason = Runner.refusal(variants: variants, fixtures: Array(fixtures.values)) {
            print("[ask-eval] refused=\(reason)")
            // A refusal is not a finished evaluation: fail the run, before anything is spent.
            Issue.record("Ask evaluation refused before any paid call: \(reason)")
            return [:]
        }
        print(Runner.corpusLine(Array(fixtures.values)))
        print(heading)
        var scored: [Runner.Variant: [Observation]] = [:]
        // One library per fixture, shared by the variants that run the app's harness over it.
        var libraries: [String: KnowledgeAskEvalLibrary] = [:]
        for name in fixtures.keys.sorted() where variants.contains(where: \.usesAppHarness) {
            if let fixture = fixtures[name] { libraries[name] = try KnowledgeAskEvalLibrary(fixture) }
        }
        for variant in variants {
            var read = fixtures
            if variant == .extracted { read = await extracted(fixtures) }
            var observations: [Observation] = []
            for (index, question) in questions.enumerated() {
                guard let fixture = read[question.fixture] else {
                    print("[ask-eval] variant=\(variant.rawValue) question=\(question.id) skipped=not_extracted")
                    continue
                }
                let isDebugged = debugCount.map { index < $0 } ?? false
                if let observation = await ask(question, variant: variant, fixture: fixture, library: libraries[question.fixture],
                                               isDebugged: isDebugged) {
                    observations.append(observation)
                }
            }
            scored[variant] = observations
            report(variant, observations)
        }
        compare(scored)
        print("[ask-eval] records replayed=\(runner.records.replayed) paid=\(runner.records.paid)")
        return scored
    }

    /// The fixtures with what the app's extraction compiled from them; one that cannot be compiled is left out.
    private func extracted(_ fixtures: [String: KnowledgeAskEvalFixture]) async -> [String: KnowledgeAskEvalFixture] {
        var result: [String: KnowledgeAskEvalFixture] = [:]
        for (name, fixture) in fixtures.sorted(by: { $0.key < $1.key }) {
            do {
                let compiled = try await KnowledgeAskEvalExtraction.compile(
                    fixture, llm: summaryClient, provider: runner.target.provider, model: runner.target.modelIdentifier,
                    records: runner.records)
                compiled.lines(fixture: name).forEach { print($0) }
                var read = fixture
                read.extracted = compiled
                result[name] = read
            } catch {
                print("[ask-eval] extraction fixture=\(name) failed=\(Self.code(error))")
            }
        }
        return result
    }

    /// What a failed line says. The app's own log code stops at `provider_api`, which told nothing about a run whose every
    /// call was refused: the status and a cause from a fixed list are added, never the provider's text.
    static func code(_ error: any Error) -> String {
        if case KnowledgeAskEvalRunner.EvalError.notRecorded = error { return "not_recorded" }
        guard case AppError.apiError(let status, let message) = error else { return error.publicLogCode }
        let text = message.lowercased()
        let causes = [("credit balance", "no_credit"), ("usage limit", "usage_limit"), ("quota", "quota"), ("api key", "api_key"),
                      ("api-key", "api_key"), ("model", "model"), ("rate limit", "rate_limit"), ("overloaded", "overloaded")]
        let cause = causes.first { text.contains($0.0) }?.1 ?? "other"
        return "\(error.publicLogCode) status=\(status) cause=\(cause)"
    }

    /// Asks and scores one question; nil when it could not be scored, after a line that says why.
    private func ask(_ question: KnowledgeAskEvalFiles.Question, variant: Runner.Variant, fixture: KnowledgeAskEvalFixture,
                     library: KnowledgeAskEvalLibrary?, isDebugged: Bool) async -> Observation? {
        let name = "variant=\(variant.rawValue) question=\(question.id)"
        if variant == .fullTranscript, !Runner.transcriptFits(fixture) {
            // Nothing is sent: the transcript is no prompt, and that is itself the result for this variant.
            print("[ask-eval] \(name) skipped=transcript_too_long")
            return nil
        }
        do {
            // Preparation is not a question's cost: written once per fixture and shared by the variants that read it.
            if variant.readsSummaries {
                try await library?.ensureSummaries(llm: summaryClient, provider: runner.target.provider, model: runner.target.modelIdentifier,
                                                   digest: fixture.digest, records: runner.records)
            }
            let observation = try await runner.run(question, variant: variant, fixture: fixture, library: library)
            print(Runner.line(observation))
            if isDebugged { Runner.debugLines(observation).forEach { print($0) } }
            return observation
        } catch Runner.EvalError.unreadableVerdict(let answer, let judge) {
            // The paid calls happened: keep their tokens in the line the cost estimate is read from.
            if isDebugged { print("[ask-eval-debug] \(name) | no readable verdict, answer not kept") }
            print("[ask-eval] \(name) failed=judge_unreadable"
                  + " input_tokens=\(answer?.inputTokens ?? 0) output_tokens=\(answer?.outputTokens ?? 0)"
                  + " judge_input_tokens=\(judge.inputTokens) judge_output_tokens=\(judge.outputTokens)")
        } catch {
            print("[ask-eval] \(name) failed=\(Self.code(error))")
        }
        return nil
    }

    private func report(_ variant: Runner.Variant, _ observations: [Observation]) {
        print(Runner.summaryLine(variant, label: "all", attempted: questions.count, observations))
        // Every kind asked, so a kind whose only question failed still shows up as attempted with nothing scored.
        for kind in Set(questions.map(\.kind)).sorted() {
            print(Runner.summaryLine(variant, label: kind, attempted: questions.filter { $0.kind == kind }.count,
                                     observations.filter { $0.kind == kind }))
        }
        if variant.readsOnlyKnowledge { Runner.classificationLines(variant, observations).forEach { print($0) } }
    }

    /// A failure leaves a question out of one variant's average: compare variants on what every one of them scored. A variant
    /// that scored nothing (its transcript never fitted a prompt) would empty that group: it is left out, and named.
    private func compare(_ scored: [Runner.Variant: [Observation]]) {
        let compared = variants.filter { !scored[$0, default: []].isEmpty }
        if compared.count != variants.count {
            print("[ask-eval] common_group_excludes=\(variants.filter { !compared.contains($0) }.map(\.rawValue).joined(separator: ","))")
        }
        let common = compared.map { Set(scored[$0, default: []].map(\.questionID)) }.reduce(Set(questions.map(\.id))) { $0.intersection($1) }
        for variant in compared {
            print(Runner.summaryLine(variant, label: "common", attempted: common.count,
                                     scored[variant, default: []].filter { common.contains($0.questionID) }))
        }
    }
}
