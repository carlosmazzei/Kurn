import Foundation
import KurnCore
import KurnKnowledge
@testable import Kurn

/// K0.4: the fixture's meetings compiled by the app's own `KnowledgeExtractionService`, so Ask can be measured over what the
/// app would really hold instead of over perfect claims. Meetings are extracted in recording order, each offered the
/// entities of the earlier ones, and linked by the automatic rules the app applies by default (`KnowledgeAutomaticLinking`);
/// what the app leaves to a person's review stays unlinked here too.
@MainActor
enum KnowledgeAskEvalExtraction {
    /// One meeting's extraction as it is saved, citing the fixture's own segment IDs.
    struct Saved: Codable {
        let passes: [KnowledgeExtraction]
        /// The pass's segment anchors and what they are in the fixture.
        let segments: [String: String]
        let inputTokens: Int
        let outputTokens: Int
    }

    struct Compiled {
        let snapshot: KnowledgeWikiSnapshot
        /// Per golden assertion, the extracted facts that say the same.
        let matches: [String: Set<UUID>]
        let report: KnowledgeExtractionScorer.Report
        let failedMeetings: [String]
        let inputTokens: Int
        let outputTokens: Int

        func lines(fixture: String) -> [String] {
            func number(_ value: Double) -> String { String(format: "%.2f", value) }
            return ["[ask-eval] extraction fixture=\(fixture) golden=\(report.golden) found=\(report.found) recall=\(number(report.recall))"
                + " extracted=\(report.extracted) unmatched=\(report.unmatched) failed_meetings=\(failedMeetings.count)"
                + " input_tokens=\(inputTokens) output_tokens=\(outputTokens)"]
                + report.recallByPredicate.sorted { $0.key.rawValue < $1.key.rawValue }.map {
                    "[ask-eval] extraction fixture=\(fixture) predicate=\($0.key.rawValue) recall=\(number($0.value))"
                }
        }
    }

    static func compile(_ fixture: KnowledgeAskEvalFixture, llm: any LLMProvider, provider: AIProvider, model: String,
                        records: KnowledgeAskEvalRecords) async throws -> Compiled {
        let extractor = KnowledgeIdentityEvalRunner(llm: llm, provider: provider, model: model)
        var entities: [KnowledgeWikiSnapshot.Entity] = [], facts: [KnowledgeWikiSnapshot.Fact] = []
        var failed: [String] = [], input = 0, output = 0
        for source in fixture.sources.sorted(by: { $0.recordedAt < $1.recordedAt }) {
            let earlier = entities.filter { $0.targetID == nil }.map(resolution)
            let offered = earlier.map { "\($0.kind.rawValue):\($0.name)" }.sorted().joined(separator: "|")
            let key = KnowledgeAskEvalRecords.key("extraction", [provider.id, model, fixture.digest, source.id, offered])
            let saved: Saved
            do {
                saved = try await records.extraction(key) {
                    let made = try await extractor.extract(source: source, fixture: fixture, variant: .known, earlier: earlier,
                                                           rejections: .init())
                    return Saved(passes: made.result.passes, segments: made.mapping,
                                 inputTokens: made.result.usage?.promptTokens ?? 0,
                                 outputTokens: made.result.usage?.completionTokens ?? 0)
                }
            } catch let error as KnowledgeAskEvalRunner.EvalError {
                throw error
            } catch let error as CancellationError {
                throw error
            } catch {
                // The app would show the meeting as failed and answer from the others; so does the evaluation, and says so.
                print("[ask-eval] extraction fixture=\(fixture.id) meeting=\(source.id) failed=\(error.publicLogCode)")
                failed.append(source.id)
                continue
            }
            input += saved.inputTokens
            output += saved.outputTokens
            let made = Self.rows(saved, source: source, fixture: fixture)
            entities = Self.linked(new: made.entities, existing: entities)
            facts += made.facts
        }
        return compiled(fixture, snapshot: .init(revision: 1, entities: entities, facts: facts), failed: failed,
                        input: input, output: output)
    }

    static func resolution(_ entity: KnowledgeWikiSnapshot.Entity) -> KnowledgeEntityResolutionValue {
        .init(id: entity.id, kind: entity.kind, name: entity.name, aliases: entity.aliases)
    }

    /// `existing` plus `new`, each new entity the automatic rules match redirected to the one it matches.
    static func linked(new: [KnowledgeWikiSnapshot.Entity], existing: [KnowledgeWikiSnapshot.Entity]) -> [KnowledgeWikiSnapshot.Entity] {
        let links = KnowledgeAutomaticLinking.links(new: new.map(resolution),
                                                    existing: existing.filter { $0.targetID == nil }.map(resolution))
        let targets = Dictionary(links.map { ($0.sourceID, $0.targetID) }, uniquingKeysWith: { first, _ in first })
        return existing + new.map { .init(id: $0.id, kind: $0.kind, name: $0.name, aliases: $0.aliases, targetID: targets[$0.id]) }
    }

    /// One meeting's passes as entities and facts. References are local to a pass, so each pass names its own.
    static func rows(_ saved: Saved, source: KnowledgeAskEvalFixture.Source, fixture: KnowledgeAskEvalFixture)
        -> (entities: [KnowledgeWikiSnapshot.Entity], facts: [KnowledgeWikiSnapshot.Fact]) {
        guard let meeting = fixture.meetingID(of: source.id), let held = KnowledgeAskEvalFixture.instant(source.recordedAt),
              let ingested = KnowledgeAskEvalFixture.instant(source.ingestedAt) else { return ([], []) }
        let segments = Dictionary(uniqueKeysWithValues: source.segments.map { ($0.id, $0) })
        var entities: [KnowledgeWikiSnapshot.Entity] = [], facts: [KnowledgeWikiSnapshot.Fact] = []
        for (number, pass) in saved.passes.enumerated() {
            func identity(_ ref: String) -> UUID { KnowledgeAskEvalFixture.uuid("\(fixture.id)/extracted/\(source.id)/\(number)/\(ref)") }
            entities += pass.entities.map { .init(id: identity($0.ref), kind: $0.kind, name: $0.name, aliases: $0.aliases) }
            for claim in pass.assertions {
                let evidence = claim.evidence.enumerated().compactMap { position, cited -> KnowledgeWikiSnapshot.Evidence? in
                    let spoken = cited.segmentIDs.compactMap { saved.segments[$0].flatMap { segments[$0] } }
                    guard let first = spoken.first, let last = spoken.last else { return nil }
                    return .init(id: identity("\(claim.ref)/evidence/\(position)"), recordingID: meeting,
                                 segmentIDs: spoken.map { fixture.segmentID(source.id, $0.id) },
                                 quote: cited.quote, startMs: first.startMs, endMs: last.endMs,
                                 attributedSpeaker: first.speaker ?? "Speaker")
                }
                guard !evidence.isEmpty else { continue }
                facts.append(.init(
                    id: identity(claim.ref), subjectID: identity(claim.subject), predicate: claim.predicate,
                    objectID: claim.object.map(identity), value: claim.value,
                    qualifiers: .init(modality: claim.modality, polarity: claim.polarity, claimKind: claim.claimKind,
                                      authority: claim.authorityStatus, confidence: claim.confidence, review: .machineExtracted,
                                      validFrom: claim.validFrom?.parsed, validTo: claim.validTo?.parsed),
                    source: .init(meetingID: meeting, recordedAt: ingested, observedAt: held, evidence: evidence)))
            }
        }
        return (entities, facts)
    }

    static func compiled(_ fixture: KnowledgeAskEvalFixture, snapshot: KnowledgeWikiSnapshot, failed: [String] = [],
                         input: Int = 0, output: Int = 0) -> Compiled {
        typealias Fact = KnowledgeExtractionScorer.Fact
        let names = Dictionary(uniqueKeysWithValues: snapshot.entities.map { ($0.id, Set([$0.name] + $0.aliases)) })
        let found = snapshot.facts.map { fact in
            (id: fact.id, fact: Fact(subject: names[fact.subjectID] ?? [], predicate: fact.predicate,
                                     object: fact.objectID.flatMap { names[$0] } ?? fact.value.map { [KnowledgeExtractionScorer.text($0)] } ?? [],
                                     polarity: fact.qualifiers.polarity))
        }
        let golden = fixture.goldenFacts
        let matches = golden.mapValues { wanted in Set(found.filter { $0.fact.matches(wanted) }.map(\.id)) }
        return Compiled(snapshot: snapshot, matches: matches,
                        report: KnowledgeExtractionScorer.score(found.map(\.fact), against: golden.sorted { $0.key < $1.key }.map(\.value)),
                        failedMeetings: failed, inputTokens: input, outputTokens: output)
    }
}

extension KnowledgeAskEvalFixture {
    /// The golden assertions as the extraction scorer compares them, by reference.
    var goldenFacts: [String: KnowledgeExtractionScorer.Fact] {
        let names = Dictionary(uniqueKeysWithValues: expected.entities.map { ($0.ref, Set([$0.name] + $0.aliases)) })
        return Dictionary(uniqueKeysWithValues: expected.assertions.compactMap { assertion in
            guard let predicate = KnowledgePredicate(rawValue: assertion.predicate),
                  let polarity = KnowledgePolarity(rawValue: assertion.polarity) else { return nil }
            let object = assertion.object.flatMap { names[$0] } ?? assertion.value.map { [KnowledgeExtractionScorer.text($0)] } ?? []
            return (assertion.ref, .init(subject: names[assertion.subject] ?? [], predicate: predicate, object: object, polarity: polarity))
        })
    }
}
