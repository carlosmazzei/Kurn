import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K0.4 / K7.6: the entity-identity holdout. The offline tests run the runner against a scripted provider —
/// no key, no network — over the `en-identity-mentions` golden fixture; the live run extracts every fixture
/// that carries an `identity` key with the real model and prints `[identity-eval]` lines. It is skipped
/// unless `KURN_IDENTITY_EVAL=1` (the `Knowledge identity evaluation` workflow sets it), so CI never calls a
/// provider. There is no pass/fail threshold: the lines are compared between runs.
struct KnowledgeIdentityEvalTests {
    nonisolated static let environment = ProcessInfo.processInfo.environment
    nonisolated static let isEnabled = environment["KURN_IDENTITY_EVAL"] == "1"

    private typealias Runner = KnowledgeIdentityEvalRunner

    // MARK: Scripted

    /// One claim the scripted model is scripted to "read" from a segment: `match` identifies the segment
    /// by a substring of its text, `quote` is a verbatim span of it for the evidence citation.
    private struct ScriptedClaim {
        let name: String
        var aliases: [String] = []
        let match: String
        let quote: String
    }

    /// `en-identity-mentions`: meeting one mints "Project Kestrel Lagoon" (with its alias declared) and its
    /// look-alike separately; meeting two writes the alias "Kestrel Lagoon" for the same entity.
    private static let script: [ScriptedClaim] = [
        ScriptedClaim(name: "Project Kestrel Lagoon", aliases: ["Kestrel Lagoon"],
                      match: "Project Kestrel Lagoon is approved",
                      quote: "budget for Project Kestrel Lagoon is approved"),
        ScriptedClaim(name: "Project Kestrel Meadow",
                      match: "Project Kestrel Meadow is deferred",
                      quote: "Project Kestrel Meadow is deferred"),
        ScriptedClaim(name: "Kestrel Lagoon",
                      match: "Kestrel Lagoon reported spending",
                      quote: "Kestrel Lagoon reported spending of 120 thousand dollars")
    ]

    /// A well-formed extraction answer for one pass: an entity plus one citing assertion per segment whose
    /// text matches a scripted claim, and the segment's own `sN` anchor as evidence and coverage. A pass
    /// with no matching segment returns an empty read over everything it was shown — the coverage check
    /// needs every prompt segment named in `examinedSegmentIDs`.
    private static func reply(to call: ScriptedLLMProvider.ChatCall) throws -> String {
        let content = try #require(call.messages.first?.content)
        let root = try #require(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
        let segments = try #require(root["segments"] as? [[String: Any]])
        // The known variant offers earlier meetings' entities as `kN`; the scripted model points the
        // alias-written entity at the offered "Project Kestrel Lagoon", as a real pass would.
        let offered = (root["context"] as? [String: Any])?["knownEntities"] as? [[String: Any]] ?? []
        let knownLagoon = offered.first { $0["name"] as? String == "Project Kestrel Lagoon" }?["id"] as? String
        var entities: [[String: Any]] = []
        var assertions: [[String: Any]] = []
        for (index, segment) in segments.enumerated() {
            guard let id = segment["id"] as? String, let text = segment["text"] as? String,
                  let claim = script.first(where: { text.contains($0.match) }) else { continue }
            let ref = "e\(index + 1)"
            var entity: [String: Any] = ["ref": ref, "kind": "project", "name": claim.name, "aliases": claim.aliases]
            if claim.name == "Kestrel Lagoon", let knownLagoon { entity["knownEntity"] = knownLagoon }
            entities.append(entity)
            assertions.append([
                "ref": "a\(index + 1)", "subject": ref, "predicate": "reportsMetric",
                "value": ["type": "number", "value": "1", "unit": "USD"],
                "modality": "reported", "polarity": "positive", "claimKind": "internalStatusReport",
                "authorityStatus": "attributed", "confidence": "medium", "attributedToSegmentID": id,
                "evidence": [["segmentIDs": [id], "quote": claim.quote]]
            ])
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "version": 1, "entities": entities, "assertions": assertions, "events": [],
            "examinedSegmentIDs": segments.compactMap { $0["id"] as? String }
        ])
        return try #require(String(data: data, encoding: .utf8))
    }

    /// The extraction service splits a meeting into passes by segment group, so the reply is keyed on the
    /// prompt's segment text rather than a call index: whichever segment a pass shows decides the claim.
    private static func scriptedProvider() -> ScriptedLLMProvider {
        ScriptedLLMProvider(chat: { call, _ in try Self.reply(to: call) })
    }

    @Test func theRunnerLabelsTheScriptedExtractionAndScoresTheRules() async throws {
        let data = try Data(contentsOf: KnowledgeAskEvalFiles.fixtures
            .appendingPathComponent("knowledge/en-identity-mentions.json"))
        let fixture = try KnowledgeAskEvalFixture(data: data)
        let optional = try Runner.truth(of: data)
        let truth = try #require(optional)
        let runner = Runner(llm: Self.scriptedProvider(), provider: .openAI, model: "scripted")

        for variant in Runner.Variant.allCases {
            let result = try await runner.run(fixture: fixture, truth: truth, variant: variant)
            #expect(result.meetings == 2 && result.outcomes.allSatisfy { $0.failed == nil })
            #expect(result.observed.count == 3)
            // m1's two entities label e1 and e2; m2's alias-written entity labels e1 again.
            let tagged = result.observed.map { result.labels[$0.id] }
            #expect(tagged.filter { $0 == .entity("e1") }.count == 2)
            #expect(tagged.filter { $0 == .entity("e2") }.count == 1)
            // Pairs are cross-meeting same-kind only: (m1 e1, m2 alias-e1) is the one positive and
            // (m1 e2, m2 alias-e1) the one negative — the look-alike never resolves to the alias.
            let exact = try #require(result.report.rows.first { $0.rule == "exactName" && $0.kind == nil })
            #expect(exact.recall < 1)
            let alias = try #require(result.report.rows.first { $0.rule == "exactOrAlias" && $0.kind == nil })
            #expect(alias.recall == 1 && alias.precision == 1)
            // The service rewrites the pass's `k1` into the offered entity's UUID before the runner sees it;
            // the known rule must read that UUID back, so the known variant scores its one true pair.
            let known = try #require(result.report.rows.first { $0.rule == "knownEntity" && $0.kind == nil })
            #expect(known.truePositives == (variant == .known ? 1 : 0))
            let lines = result.lines()
            #expect(lines.first == "[identity-eval] fixture=en-identity-mentions variant=\(variant.rawValue) meetings=2")
            #expect(lines.contains { $0.contains("kind=project") })
        }
    }

    /// A 429 backs off through the runner's schedule (here recorded, not slept) and the meeting still
    /// lands; the lines name the retries and the status.
    @Test func theRunnerRetriesARateLimitedMeetingAndReportsTheBackoff() async throws {
        let data = try Data(contentsOf: KnowledgeAskEvalFiles.fixtures
            .appendingPathComponent("knowledge/en-identity-mentions.json"))
        let fixture = try KnowledgeAskEvalFixture(data: data)
        let truth = try #require(try Runner.truth(of: data))
        final class Waits: @unchecked Sendable { var values: [TimeInterval] = [] }
        let waits = Waits()
        let provider = ScriptedLLMProvider(chat: { call, index in
            if index < 2 { throw AppError.apiError(statusCode: 429, message: "rate limited") }
            return try Self.reply(to: call)
        })
        let runner = Runner(llm: provider, provider: .openAI, model: "scripted",
                            sleep: { waits.values.append($0) })
        let result = try await runner.run(fixture: fixture, truth: truth, variant: .plain)
        #expect(result.outcomes.allSatisfy { $0.failed == nil })
        #expect(result.outcomes[0].retries == [20, 40])
        #expect(waits.values == [20, 40])
        let lines = result.lines()
        #expect(lines.contains { $0.contains("meeting=m1 retry=1 after=20s status=429") })
        #expect(lines.contains { $0.contains("meeting=m1 retry=2 after=40s status=429") })
    }

    /// A shape failure prints the error's case name, not its enum index.
    @Test func theRunnerReportsAnInvalidSchemaFailureByName() async throws {
        let data = try Data(contentsOf: KnowledgeAskEvalFiles.fixtures
            .appendingPathComponent("knowledge/en-identity-mentions.json"))
        let fixture = try KnowledgeAskEvalFixture(data: data)
        let truth = try #require(try Runner.truth(of: data))
        let provider = ScriptedLLMProvider(chat: { call, _ in
            // Every pass over meeting one's segments throws the shape error; meeting two replies.
            if call.messages.first?.content.contains("Project Kestrel Lagoon is approved") == true {
                throw KnowledgeExtractionError.invalidSchema
            }
            return try Self.reply(to: call)
        })
        let runner = Runner(llm: provider, provider: .openAI, model: "scripted",
                            sleep: { _ in })
        let result = try await runner.run(fixture: fixture, truth: truth, variant: .plain)
        #expect(result.outcomes[0].failed == "invalid_schema")
        #expect(result.outcomes[1].failed == nil)
        #expect(result.lines().contains { $0.contains("meeting=m1 failed=invalid_schema") })
    }

    /// A reply that fails host validation on both attempts reports the validator's structural
    /// path and the attempts the failing pass made — schema keys, never reply content.
    @Test func theRunnerReportsTheRejectedPathAndAttempts() async throws {
        let data = try Data(contentsOf: KnowledgeAskEvalFiles.fixtures
            .appendingPathComponent("knowledge/en-identity-mentions.json"))
        let fixture = try KnowledgeAskEvalFixture(data: data)
        let truth = try #require(try Runner.truth(of: data))
        let provider = ScriptedLLMProvider(chat: { call, _ in
            if call.messages.first?.content.contains("Project Kestrel Lagoon is approved") == true {
                return "{}"
            }
            return try Self.reply(to: call)
        })
        let runner = Runner(llm: provider, provider: .openAI, model: "scripted",
                            sleep: { _ in })
        let result = try await runner.run(fixture: fixture, truth: truth, variant: .plain)
        #expect(result.outcomes[0].failed == "invalid_schema")
        #expect(result.outcomes[0].failureDetail == "path=root: missing assertions attempts=2")
        #expect(result.outcomes[1].failed == nil)
        #expect(result.lines().contains {
            $0.contains("meeting=m1 failed=invalid_schema path=root: missing assertions attempts=2")
        })
    }

    /// A reply that under-declares its examined segments fails the meeting `incomplete_coverage`
    /// and reports how many supplied segments were never examined.
    @Test func theRunnerReportsTheMissingCoverageCount() async throws {
        let data = try Data(contentsOf: KnowledgeAskEvalFiles.fixtures
            .appendingPathComponent("knowledge/en-identity-mentions.json"))
        let fixture = try KnowledgeAskEvalFixture(data: data)
        let truth = try #require(try Runner.truth(of: data))
        let provider = ScriptedLLMProvider(chat: { call, _ in
            let content = try #require(call.messages.first?.content)
            if content.contains("Project Kestrel Lagoon is approved") {
                let data = try JSONSerialization.data(withJSONObject: [
                    "version": 1, "entities": [], "assertions": [], "events": [],
                    "examinedSegmentIDs": []
                ])
                return try #require(String(data: data, encoding: .utf8))
            }
            return try Self.reply(to: call)
        })
        let runner = Runner(llm: provider, provider: .openAI, model: "scripted",
                            sleep: { _ in })
        let result = try await runner.run(fixture: fixture, truth: truth, variant: .plain)
        #expect(result.outcomes[0].failed == "incomplete_coverage")
        #expect(result.outcomes[0].failureDetail?.hasPrefix("missing=") == true)
        #expect(result.outcomes[1].failed == nil)
        #expect(result.lines().contains {
            $0.contains("meeting=m1 failed=incomplete_coverage missing=")
        })
    }

    @Test func fixtureDiscoveryAndTruthDecoding() throws {
        let names = try Runner.fixtureNames()
        #expect(names == ["en-identity-mentions"])
        let data = try Data(contentsOf: KnowledgeAskEvalFiles.fixtures
            .appendingPathComponent("knowledge/en-identity-mentions.json"))
        let decoded = try Runner.truth(of: data)
        let truth = try #require(decoded)
        #expect(truth.mentions.count == 5)
        #expect(truth.mentions.contains { $0.form == .alias && $0.surface == "Kestrel Lagoon" })
        #expect(truth.entities["e1"] == KnowledgeIdentityHoldout.Truth(
            kind: .project, name: "Project Kestrel Lagoon", aliases: ["Kestrel Lagoon"]))
        // Variants: blank means both; a name that is not one is refused.
        #expect(try Runner.variants(from: "") == [.plain, .known])
        #expect(try Runner.variants(from: "known") == [.known])
        #expect(throws: KnowledgeIdentityEvalRunner.EvalError.self) { _ = try Runner.variants(from: "bogus") }
    }

    // MARK: Live

    /// Every fixture carrying an `identity` key, each variant. `KURN_IDENTITY_EVAL_VARIANTS` picks variants
    /// (`plain`, `known`; blank = both); the provider, model and keys are the Ask evaluation's
    /// (`KURN_ASK_EVAL_PROVIDER`, `KURN_ASK_EVAL_MODEL`, the providers' key variables); the corpus comes from
    /// `KURN_ASK_EVAL_CORPUS` like the Ask eval — a generated corpus of long meetings when set, else the
    /// golden fixtures that hold ground truth.
    @Test(.enabled(if: isEnabled), .timeLimit(.minutes(120)))
    @MainActor
    func theModelExtractsTheIdentityHoldout() async throws {
        let target = try KnowledgeAskEvalRunner.target(from: Self.environment["KURN_ASK_EVAL_PROVIDER"] ?? "")
        let model = try KnowledgeAskEvalRunner.model(from: Self.environment["KURN_ASK_EVAL_MODEL"] ?? "", for: target)
        guard let key = Self.environment[target.keyVariable].flatMap({ $0.isEmpty ? nil : $0 }) else {
            print("[identity-eval] skipped=no_key provider=\(target.name)")
            return
        }
        let variants = try Runner.variants(from: Self.environment["KURN_IDENTITY_EVAL_VARIANTS"] ?? "")
        let corpus = KnowledgeAskEvalFiles.corpus(Self.environment["KURN_ASK_EVAL_CORPUS"])
        let names = try Runner.fixtureNames(in: corpus)
        guard !names.isEmpty else {
            print("[identity-eval] skipped=no_identity_fixtures")
            return
        }
        let runner = Runner(llm: KnowledgeAskEvalRunner.llm(target, key: key, model: model),
                            provider: target.provider, model: model)
        let debug = Self.environment["KURN_IDENTITY_EVAL_DEBUG"] == "1"
        print("[identity-eval] provider=\(target.name) model=\(model) fixtures=\(names.joined(separator: ","))"
              + " variants=\(variants.map(\.rawValue).joined(separator: ","))")
        for name in names {
            let data = try Data(contentsOf: (corpus ?? KnowledgeAskEvalFiles.fixtures)
                .appendingPathComponent("knowledge/\(name).json"))
            let fixture = try KnowledgeAskEvalFixture(data: data)
            guard let truth = try Runner.truth(of: data) else { continue }
            for (index, variant) in variants.enumerated() {
                if index > 0 {
                    // A `plain` pass can exhaust the vendor's per-minute token budget; give `known` a
                    // fresh window instead of starting it already limited.
                    print("[identity-eval] fixture=\(name) pause=60s reason=variant_rate_limit")
                    try await runner.sleep(60)
                }
                let result = try await runner.run(fixture: fixture, truth: truth, variant: variant)
                result.lines().forEach { print($0) }
                if debug {
                    // The corpus is synthetic, so nothing real can reach the log.
                    for entity in result.observed where result.labels[entity.id]?.entity == nil {
                        print("[identity-eval-debug] fixture=\(name) variant=\(variant.rawValue)"
                              + " meeting=\(entity.meeting) kind=\(entity.kind.rawValue) name=\(entity.name)")
                    }
                }
            }
        }
    }
}
