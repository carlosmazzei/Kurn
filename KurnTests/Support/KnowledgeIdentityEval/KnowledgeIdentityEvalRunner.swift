import Foundation
import KurnCore
import KurnKnowledge
@testable import Kurn

/// K0.4 / K7.6: runs the app's real `KnowledgeExtractionService` over each fixture meeting in `recordedAt`
/// order, labels every extracted entity against the fixture's `identity.mentions` ground truth, and scores
/// the resolver over the cross-meeting pairs (`KnowledgeIdentityHoldout.report`). The `known` variant offers
/// each pass the entities earlier meetings produced, selected the way the app's coordinator selects them
/// (`KnowledgeKnownEntities.select`), so the run measures the same path a library would take.
/// Nothing here prints a prompt, an extraction or a key; the `[identity-eval]` lines are counts only.
struct KnowledgeIdentityEvalRunner {

    /// Whether a pass is offered what earlier meetings produced.
    enum Variant: String, CaseIterable {
        case plain, known
    }

    enum EvalError: Error, Equatable {
        /// A workflow input that is not a known variant or usable value: refused before any paid call.
        case invalidInput(String)
    }

    /// The ground truth a fixture's `identity` key carries, decoded beside `KnowledgeAskEvalFixture`
    /// (which predates the key and ignores it). Fixtures without `identity` hold no ground truth.
    struct Truth {
        let mentions: [KnowledgeIdentityHoldout.Mention]
        let entities: [String: KnowledgeIdentityHoldout.Truth]
    }

    private struct RawTruth: Decodable {
        struct Entity: Decodable {
            let ref: String
            let kind: KnowledgeEntityKind
            let name: String
            let aliases: [String]
        }
        struct Expected: Decodable { let entities: [Entity] }
        struct Identity: Decodable { let mentions: [KnowledgeIdentityHoldout.Mention] }
        let expected: Expected
        let identity: Identity?
    }

    /// The truth of one fixture file, or nil when it carries no `identity` key.
    static func truth(of data: Data) throws -> Truth? {
        let raw = try JSONDecoder().decode(RawTruth.self, from: data)
        guard let mentions = raw.identity?.mentions, !mentions.isEmpty else { return nil }
        return Truth(mentions: mentions, entities: Dictionary(uniqueKeysWithValues: raw.expected.entities.map {
            ($0.ref, KnowledgeIdentityHoldout.Truth(kind: $0.kind, name: $0.name, aliases: $0.aliases))
        }))
    }

    /// The fixture files under `root`'s `knowledge/` that carry identity ground truth, sorted by name.
    static func fixtureNames(in root: URL? = nil) throws -> [String] {
        let directory = (root ?? KnowledgeAskEvalFiles.fixtures).appendingPathComponent("knowledge")
        return try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".json") }
            .sorted()
            .filter { name in
                (try? truth(of: Data(contentsOf: directory.appendingPathComponent(name)))) != nil
            }
            .map { String($0.dropLast(".json".count)) }
    }

    /// The variants named in a workflow input; blank means both. A name that is not one is refused, never skipped.
    static func variants(from input: String) throws -> [Variant] {
        let names = input.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !names.isEmpty else { return Variant.allCases }
        return try names.map { name in
            guard let variant = Variant(rawValue: name) else { throw EvalError.invalidInput("variants") }
            return variant
        }
    }

    /// One meeting's extraction: what it produced and what it cost, or why it failed (a content-free code).
    /// `retries` is the waits a rate-limited extraction rode out, in seconds and in order; `failureDetail`
    /// adds the validator's structural path and attempt count (`path=… attempts=N`) or the coverage miss
    /// (`missing=N`) — schema names only, never reply content.
    struct MeetingOutcome {
        let source: String
        let observed: [KnowledgeIdentityHoldout.Observed]
        let inputTokens: Int
        let outputTokens: Int
        let discardedFacts: Int
        let passes: Int
        let retries: [Int]
        let failed: String?
        var failureDetail: String?
    }

    /// A whole run: the report plus the counts the `[identity-eval]` lines print.
    struct FixtureResult {
        let fixtureID: String
        let variant: Variant
        let meetings: Int
        let outcomes: [MeetingOutcome]
        let observed: [KnowledgeIdentityHoldout.Observed]
        let labels: [UUID: KnowledgeIdentityHoldout.Label]
        let report: KnowledgeIdentityHoldout.Report
        /// Mentions whose entity some labelled observation in the mention's meeting covers.
        let coveredMentions: Int

        /// Every line of the run's report: the report rows, the extraction stats, one line per failed
        /// meeting, and the precision-gated threshold per entity kind present in the pairs.
        func lines() -> [String] {
            let tag = "fixture=\(fixtureID) variant=\(variant.rawValue)"
            let failed = outcomes.filter { $0.failed != nil }
            let input = outcomes.reduce(0) { $0 + $1.inputTokens }
            let output = outcomes.reduce(0) { $0 + $1.outputTokens }
            var result = ["[identity-eval] \(tag) meetings=\(meetings)"]
            result += report.lines(prefix: "[identity-eval] \(tag)")
            // Unlabelled `topic`s are the filler the model mints from generic text, separate from
            // real misses — counted apart so `unknown=` stops hiding real coverage.
            let unknownTopics = observed.filter { $0.kind == .topic && labels[$0.id] == .unknown }.count
            result.append("[identity-eval] \(tag) extraction passes=\(outcomes.reduce(0) { $0 + $1.passes })"
                          + " failed_meetings=\(failed.count) mentions_covered=\(coveredMentions)"
                          + " input_tokens=\(input) output_tokens=\(output)"
                          + " discarded_facts=\(outcomes.reduce(0) { $0 + $1.discardedFacts })"
                          + " unknown_topics=\(unknownTopics)")
            for outcome in outcomes where !outcome.retries.isEmpty {
                for (index, wait) in outcome.retries.enumerated() {
                    result.append("[identity-eval] \(tag) meeting=\(outcome.source)"
                                  + " retry=\(index + 1) after=\(wait)s status=429")
                }
            }
            for outcome in failed {
                result.append("[identity-eval] \(tag) meeting=\(outcome.source) failed=\(outcome.failed ?? "unknown")"
                              + (outcome.failureDetail.map { " \($0)" } ?? ""))
            }
            for kind in Set(outcomes.flatMap(\.observed).map(\.kind)).sorted(by: { $0.rawValue < $1.rawValue }) {
                let threshold = report.threshold(atPrecision: 0.98, kind: kind)
                result.append("[identity-eval] \(tag) kind=\(kind.rawValue)"
                              + (threshold.map { " threshold=\(String(format: "%.2f", $0.threshold)) recall=\(String(format: "%.3f", $0.recall))" }
                                     ?? " threshold=none"))
            }
            return result
        }
    }

    let llm: any LLMProvider
    let provider: AIProvider
    let model: String?
    /// How the runner waits out a rate limit; the tests substitute a recorder so they never sleep.
    let sleep: @Sendable (TimeInterval) async throws -> Void

    init(llm: any LLMProvider, provider: AIProvider, model: String?,
         sleep: @escaping @Sendable (TimeInterval) async throws -> Void = {
            try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
         }) {
        self.llm = llm
        self.provider = provider
        self.model = model
        self.sleep = sleep
    }

    /// The authorization the run extracts under: the feature on, remote allowed for this provider with the
    /// person's consent — the same shape `KnowledgeExtractionKnownEntitiesTests.allowed()` uses.
    static func allowed(for provider: AIProvider) -> KnowledgeExtractionAuthorization {
        KnowledgeExtractionAuthorization(
            featureEnabled: true,
            policies: [KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [provider.id],
                                                 maxRemoteClassification: .confidential)],
            sourceClassifications: [.internal], userConsentedToRemote: true)
    }

    /// Whether a thrown error is worth one retry: a transport failure, not a policy or shape refusal.
    static func transport(_ error: any Error) -> Bool {
        if error is URLError { return true }
        guard let appError = error as? AppError else { return false }
        if case .networkError = appError { return true }
        return false
    }

    /// Whether a thrown error is the vendor's rate limit. `AppError` surfaces the status through
    /// `apiError(statusCode:)`; the transport already honored `Retry-After` for its own attempts, so
    /// the runner waits the fixed schedule below. The corpus passes blow past the per-minute token
    /// budget, which is why a single retry cannot ride this out.
    static func rateLimited(_ error: any Error) -> Bool {
        guard case .apiError(let status, _) = error as? AppError else { return false }
        return status == 429
    }

    /// The backoff a 429 rides out, in seconds, up to five retries.
    static let rateLimitWaits = [20, 40, 80, 160, 320]

    /// The `failed=` token for a meeting: an extraction or service error names its case (the enum code in
    /// `publicLogCode` would print an index), a provider API failure adds its status and the vendor's
    /// error message (truncated — the transport decodes `error.message` into `apiError`), anything
    /// else keeps the content-free code.
    static func failureCode(_ error: any Error) -> String {
        if let extraction = error as? KnowledgeExtractionError { return extraction.rawValue }
        if let service = error as? KnowledgeExtractionServiceError { return service.rawValue }
        if case .apiError(let status, let message) = error as? AppError {
            let detail = message.isEmpty ? "" : " message=\(message.prefix(120))"
            return "provider_api status=\(status)\(detail)"
        }
        return error.publicLogCode
    }

    /// The structural rejections the service reported for one meeting, in order — the codes and paths
    /// a failed `failed=` line prints, kept out of the outcome when the meeting succeeds.
    final class Rejections: @unchecked Sendable {
        private let lock = NSLock()
        private var recorded: [(code: String, detail: String)] = []
        func record(_ code: String, _ detail: String) { lock.withLock { recorded.append((code, detail)) } }
        var entries: [(code: String, detail: String)] { lock.withLock { recorded } }
    }

    /// One source's extraction: what the service produced, how the pass's anchors map back to fixture
    /// segment IDs, and the known entities the pass was offered.
    private struct Extracted {
        let result: KnowledgeExtractionService.Result
        let mapping: [String: String]
        let offered: [KnowledgeEntityResolutionValue]
        /// The waits a rate-limited meeting rode out before succeeding, in seconds.
        var retries: [Int] = []
    }

    /// The extraction of one source's segments: a 429 backs off through `rateLimitWaits`, another
    /// transport failure gets one retry, anything else fails the meeting.
    private func extract(source: KnowledgeAskEvalFixture.Source, fixture: KnowledgeAskEvalFixture,
                         variant: Variant, earlier: [KnowledgeEntityResolutionValue], rejections: Rejections) async throws
        -> Extracted {
        let segments = source.segments.map {
            TranscriptSegment(speakerLabel: $0.speaker ?? "Speaker", startTime: Double($0.startMs) / 1_000,
                              endTime: Double($0.endMs) / 1_000, text: $0.text)
        }
        let revision = try KnowledgeTranscriptRevision(segments: segments, language: fixture.language)
        // The prompt and the extraction's citations name the revision's anchors; map each back to the
        // fixture's own segment ID through the shared index, with the per-pass "sN" alias as a fallback.
        var mapping = Dictionary(uniqueKeysWithValues: zip(revision.snapshot.sourceSegments, source.segments)
            .map { ($0.id, $1.id) })
        for (index, segment) in source.segments.enumerated() { mapping["s\(index + 1)"] = segment.id }
        let context = KnowledgeExtractionContext(
            recordedAt: source.recordedAt, timeZone: "UTC",
            kind: KnowledgeContextKind(rawValue: source.context) ?? .internalMeeting)
        let limit = provider.kind == .appleOnDevice
            ? KnowledgeKnownEntities.maximumOnDeviceEntities : KnowledgeKnownEntities.maximumEntities
        let offered = variant == .known
            ? KnowledgeKnownEntities.select(earlier, mentionedIn: source.segments.map(\.text), limit: limit)
            : []
        let service = KnowledgeExtractionService(knownEntities: offered)
        func run() async throws -> Extracted {
            Extracted(result: try await service.extract(
                segments: segments, language: fixture.language, context: context, llm: llm,
                budget: provider.kind == .appleOnDevice ? .onDevice : .conservative,
                authorization: { Self.allowed(for: provider) }, model: model,
                onRejection: { rejections.record($0, $1) }),
                      mapping: mapping, offered: offered)
        }
        var retries: [Int] = []
        var transportRetried = false
        while true {
            do {
                var extracted = try await run()
                extracted.retries = retries
                return extracted
            } catch {
                if Self.rateLimited(error), retries.count < Self.rateLimitWaits.count {
                    let wait = Self.rateLimitWaits[retries.count]
                    retries.append(wait)
                    try await sleep(TimeInterval(wait))
                    continue
                }
                if Self.transport(error), !transportRetried {
                    transportRetried = true
                    continue
                }
                throw error
            }
        }
    }

    /// What one pass's entities are as `Observed`: cited segments are the fixture IDs of every segment the
    /// entity's assertions cite (as subject or object); `knownEntity` resolves the pass's `kN` reference.
    static func observed(in pass: KnowledgeExtraction, meeting: String, mapping: [String: String],
                         known: [KnowledgeEntityResolutionValue]) -> [KnowledgeIdentityHoldout.Observed] {
        pass.entities.map { entity in
            let cited = pass.assertions
                .filter { $0.subject == entity.ref || $0.object == entity.ref }
                .flatMap { $0.evidence.flatMap(\.segmentIDs) }
            // The service has already replaced the pass's `kN` reference with the offered entity's UUID
            // (`KnowledgeExtractionService.dealiased`); a bare `kN` is accepted too for a scripted reply.
            let knownID = entity.knownEntity.flatMap { reference -> UUID? in
                if let id = UUID(uuidString: reference) { return known.contains { $0.id == id } ? id : nil }
                guard reference.hasPrefix("k"), let index = Int(reference.dropFirst()),
                      (1...max(known.count, 1)).contains(index), index <= known.count else { return nil }
                return known[index - 1].id
            }
            return KnowledgeIdentityHoldout.Observed(
                id: UUID(), meeting: meeting, kind: entity.kind, name: entity.name, aliases: entity.aliases,
                citedSegmentIDs: Set(cited.compactMap { mapping[$0] }), knownEntity: knownID)
        }
    }

    /// One fixture under one variant: every source extracted in `recordedAt` order, a failed meeting
    /// excluded from the counts (it extracted nothing), then labelled, paired and scored under
    /// `KnowledgeEntityResolutionProfile.experimental`.
    func run(fixture: KnowledgeAskEvalFixture, truth: Truth, variant: Variant) async throws -> FixtureResult {
        let sources = fixture.sources.sorted { $0.recordedAt < $1.recordedAt }
        var outcomes: [MeetingOutcome] = []
        var observed: [KnowledgeIdentityHoldout.Observed] = []
        var earlier: [KnowledgeEntityResolutionValue] = []
        for source in sources {
            let rejections = Rejections()
            do {
                let extracted = try await extract(source: source, fixture: fixture,
                                                  variant: variant, earlier: earlier, rejections: rejections)
                let (result, mapping, offered) = (extracted.result, extracted.mapping, extracted.offered)
                let retries = extracted.retries
                let produced = result.passes.flatMap {
                    Self.observed(in: $0, meeting: source.id, mapping: mapping, known: offered)
                }
                observed += produced
                earlier += produced.map {
                    KnowledgeEntityResolutionValue(id: $0.id, kind: $0.kind, name: $0.name, aliases: $0.aliases)
                }
                let usage = result.usage
                outcomes.append(MeetingOutcome(
                    source: source.id, observed: produced,
                    inputTokens: usage?.promptTokens ?? 0, outputTokens: usage?.completionTokens ?? 0,
                    discardedFacts: result.discardedFacts, passes: result.passes.count,
                    retries: retries, failed: nil))
            } catch {
                let entries = rejections.entries
                var detail = entries.last.map {
                    $0.code == "incomplete_coverage" ? $0.detail : "path=\($0.detail)"
                }
                if error is KnowledgeExtractionError, !entries.isEmpty {
                    detail = (detail ?? "") + " attempts=\(entries.count)"
                }
                outcomes.append(MeetingOutcome(source: source.id, observed: [], inputTokens: 0, outputTokens: 0,
                                               discardedFacts: 0, passes: 0, retries: [],
                                               failed: Self.failureCode(error), failureDetail: detail))
            }
        }
        let labels = KnowledgeIdentityHoldout.label(observed, mentions: truth.mentions, entities: truth.entities)
        let pairs = KnowledgeIdentityHoldout.pairs(observed, labels: labels)
        let report = try KnowledgeIdentityHoldout.report(observed: observed, labels: labels, pairs: pairs,
                                                         profile: .experimental)
        // A mention is covered when an observation in its meeting labelled to its entity.
        let labelled = Dictionary(uniqueKeysWithValues: observed.compactMap { entity in
            labels[entity.id]?.entity.map { (entity.id, $0) }
        })
        let covered = truth.mentions.filter { mention in
            observed.contains { $0.meeting == mention.source && labelled[$0.id] == mention.entity }
        }.count
        return FixtureResult(fixtureID: fixture.id, variant: variant, meetings: sources.count,
                             outcomes: outcomes, observed: observed, labels: labels, report: report,
                             coveredMentions: covered)
    }
}
