import CryptoKit
import Foundation
import KurnCore
import KurnKnowledge
@testable import Kurn

/// K7.0: a golden knowledge fixture (`Packages/KurnKnowledge/Tests/KurnKnowledgeTests/Fixtures/knowledge`, synthetic)
/// turned into the authorized read the Ask knowledge tools answer from, plus the plain text the judge
/// and the full-transcript variant need. The fixtures live in KurnKnowledge's test bundle, which this target
/// cannot import, so they are read from the checkout by path (`KnowledgeAskEvalFiles`).
struct KnowledgeAskEvalFixture {
    struct Segment: Decodable, Equatable {
        let id: String
        let speaker: String?
        let startMs: Int
        let endMs: Int
        let text: String
    }

    struct Source: Decodable {
        let id: String
        let context: String
        let organization: String?
        let recordedAt: String
        let ingestedAt: String
        let segments: [Segment]
    }

    struct Entity: Decodable {
        let ref: String
        let kind: String
        let name: String
        let aliases: [String]
    }

    struct Evidence: Decodable {
        let source: String
        let segmentIDs: [String]
        let quote: String
    }

    struct Assertion: Decodable {
        let ref: String
        let subject: String
        let predicate: String
        let object: String?
        let value: KnowledgeTypedValue?
        let modality: String
        let polarity: String
        let claimKind: String
        let validFrom: String?
        let precision: String
        let evidence: [Evidence]
    }

    struct Forbidden: Decodable {
        let segmentIDs: [String]
        let quote: String
        let subject: String
        let predicate: String
        let object: String?
        let value: String?
        let source: String?
        let reason: String
        /// Words that give this claim away in an answer (`KnowledgeAnswerKey`).
        let keys: [String]?
    }

    struct Expected: Decodable {
        let entities: [Entity]
        let assertions: [Assertion]
        let mustNotAssert: [Forbidden]
    }

    let id: String
    let language: String
    let sources: [Source]
    let expected: Expected
    /// Changes with anything in the file, so a saved answer is only reused for the meetings it was given.
    let digest: String
    /// What the app's own extraction compiled from these meetings. When set, the reads hold it instead of the golden claims.
    var extracted: KnowledgeAskEvalExtraction.Compiled?

    /// The golden file's own fixture ID, resolved to the identities the read uses.
    private let entityIDs: [String: UUID]
    private let sourceIDs: [String: UUID]
    private let factIDs: [String: UUID]

    var meetingIDs: Set<UUID> { Set(sourceIDs.values) }

    /// The identity a fixture source has in the read and in the seeded library.
    func meetingID(of source: String) -> UUID? { sourceIDs[source] }

    /// Every `source/segment` the fixture holds: what the scorer accepts as resolvable.
    var segmentKeys: Set<String> { Set(sources.flatMap { source in source.segments.map { "\(source.id)/\($0.id)" } }) }

    /// The day after the newest recording was compiled: what "today" means to a question about it.
    var today: Date {
        let latest = sources.compactMap { Self.instant($0.ingestedAt) }.max() ?? Date(timeIntervalSince1970: 0)
        return latest.addingTimeInterval(86_400)
    }

    private enum Fault: Error { case unknown(String) }

    private struct Raw: Decodable {
        let id: String
        let language: String
        let sources: [Source]
        let expected: Expected
    }

    init(data: Data) throws {
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        id = raw.id
        digest = Self.digest(data)
        language = raw.language
        sources = raw.sources
        expected = raw.expected
        entityIDs = Dictionary(uniqueKeysWithValues: raw.expected.entities.map { ($0.ref, Self.uuid("\(raw.id)/entity/\($0.ref)")) })
        sourceIDs = Dictionary(uniqueKeysWithValues: raw.sources.map { ($0.id, Self.uuid("\(raw.id)/source/\($0.id)")) })
        factIDs = Dictionary(uniqueKeysWithValues: raw.expected.assertions.map { ($0.ref, Self.uuid("\(raw.id)/fact/\($0.ref)")) })
    }

    /// A stable identity from a name: the same fixture yields the same IDs on every run and machine.
    static func uuid(_ name: String) -> UUID {
        let digest = Array(SHA256.hash(data: Data(name.utf8)).prefix(16))
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
                           digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func instant(_ text: String) -> Date? { ISO8601DateFormatter().date(from: text) }

    // MARK: Read

    func snapshot() throws -> KnowledgeWikiSnapshot {
        let entities = try expected.entities.map { entity -> KnowledgeWikiSnapshot.Entity in
            guard let kind = KnowledgeEntityKind(rawValue: entity.kind), let identity = entityIDs[entity.ref] else {
                throw Fault.unknown("entity \(entity.ref)")
            }
            return .init(id: identity, kind: kind, name: entity.name, aliases: entity.aliases)
        }
        let facts = try expected.assertions.map(fact)
        return KnowledgeWikiSnapshot(revision: 1, entities: entities, facts: facts)
    }

    /// The transcript segment ID evidence cites in the app, for a segment of the fixture.
    func segmentID(_ source: String, _ segment: String) -> String {
        Self.uuid("\(id)/segment/\(source)/\(segment)").uuidString.lowercased()
    }

    private func transcript(of meeting: UUID) -> [TranscriptSegment] {
        sources.filter { sourceIDs[$0.id] == meeting }.flatMap { source in
            source.segments.map {
                TranscriptSegment(id: Self.uuid("\(id)/segment/\(source.id)/\($0.id)"), speakerLabel: $0.speaker ?? "Speaker",
                                  startTime: Double($0.startMs) / 1_000, endTime: Double($0.endMs) / 1_000, text: $0.text)
            }
        }
    }

    private func fact(_ assertion: Assertion) throws -> KnowledgeWikiSnapshot.Fact {
        guard let subject = entityIDs[assertion.subject], let identity = factIDs[assertion.ref],
              let predicate = KnowledgePredicate(rawValue: assertion.predicate),
              let modality = KnowledgeModality(rawValue: assertion.modality),
              let polarity = KnowledgePolarity(rawValue: assertion.polarity),
              let claimKind = KnowledgeClaimKind(rawValue: assertion.claimKind) else { throw Fault.unknown("assertion \(assertion.ref)") }
        let object = try assertion.object.map { reference -> UUID in
            guard let target = entityIDs[reference] else { throw Fault.unknown("object \(reference)") }
            return target
        }
        let from = assertion.validFrom.flatMap { text in
            KnowledgeTemporalPrecision(rawValue: assertion.precision).flatMap { KnowledgeTemporalValue(text: text, precision: $0) }
        }
        let evidence = try assertion.evidence.map { item -> KnowledgeWikiSnapshot.Evidence in
            guard let source = sources.first(where: { $0.id == item.source }), let recording = sourceIDs[item.source] else {
                throw Fault.unknown("source \(item.source)")
            }
            let cited = source.segments.filter { item.segmentIDs.contains($0.id) }
            return .init(id: Self.uuid("\(id)/evidence/\(assertion.ref)/\(item.source)/\(item.segmentIDs.joined(separator: ","))"),
                         recordingID: recording, segmentIDs: cited.map { segmentID(item.source, $0.id) }, quote: item.quote,
                         startMs: cited.map(\.startMs).min() ?? 0, endMs: cited.map(\.endMs).max() ?? 0,
                         attributedSpeaker: cited.first?.speaker ?? "Speaker")
        }
        guard let first = assertion.evidence.first, let meeting = sourceIDs[first.source],
              let origin = sources.first(where: { $0.id == first.source }) else { throw Fault.unknown("evidence \(assertion.ref)") }
        return .init(id: identity, subjectID: subject, predicate: predicate, objectID: object, value: assertion.value,
                     qualifiers: .init(modality: modality, polarity: polarity, claimKind: claimKind, authority: .attributed,
                                       confidence: .medium, review: .machineExtracted, validFrom: from),
                     source: .init(meetingID: meeting, recordedAt: Self.instant(origin.ingestedAt) ?? today,
                                   observedAt: Self.instant(origin.recordedAt), evidence: evidence))
    }

    func read(selection: KnowledgeEvidenceSelection?) throws -> KnowledgeBrowserRead {
        let wiki = try extracted?.snapshot ?? snapshot()
        var cited: KnowledgeEvidenceRead?
        if let selection {
            let pages = try KnowledgeWikiProjector.project(wiki)
            guard let entry = pages.flatMap({ $0.sections.flatMap(\.entries) }).first(where: { $0.fact.id == selection.assertionID }),
                  let evidence = entry.fact.source.evidence.first(where: { $0.id == selection.evidenceID }) else {
                throw KnowledgeWikiStoreError.scopeDenied
            }
            cited = KnowledgeEvidenceRead(entry: entry, evidence: evidence, meetingTitle: title(of: entry.fact.source.meetingID),
                                          fileName: "synthetic.m4a", transcriptFingerprint: id,
                                          segments: transcript(of: entry.fact.source.meetingID))
        }
        return try KnowledgeBrowserRead(
            meetingIDs: meetingIDs, wiki: wiki,
            meetingTitles: Dictionary(uniqueKeysWithValues: meetingIDs.map { ($0, title(of: $0)) }),
            selectedEvidence: cited, policyRevisionKey: "ask-eval",
            meetingContexts: Dictionary(uniqueKeysWithValues: sources.compactMap { source in
                sourceIDs[source.id].map { meeting in
                    (meeting, KnowledgeBrowserContext(id: Self.uuid("\(id)/context/\(source.id)"),
                                                      kind: KnowledgeContextKind(rawValue: source.context) ?? .unknown,
                                                      name: source.organization ?? source.context))
                }
            }),
            citedTurns: Dictionary(wiki.facts.flatMap(\.source.evidence).map { evidence in
                (evidence.id, transcript(of: evidence.recordingID).filter { evidence.segmentIDs.contains($0.id.uuidString.lowercased()) })
            }, uniquingKeysWith: { first, _ in first }))
    }

    /// What the tools show for a meeting: its fixture ID and the day it was held.
    func title(of meeting: UUID) -> String {
        guard let source = sources.first(where: { sourceIDs[$0.id] == meeting }) else { return "Meeting" }
        // The kind and organization ride in the title: the knowledge read states them as the meeting's context, and the
        // seeded source library has no other place for them, so both variants know the same facts about a meeting.
        let held = source.recordedAt.prefix(10)
        let setting = source.organization.map { "\($0), \(source.context)" } ?? source.context
        return "\(source.id) (\(held), \(setting))"
    }

    // MARK: Text for the judge and the full-transcript variant

    /// What the judge reads as the transcripts. Short meetings are given whole. Long ones are not a prompt, so the judge gets
    /// what this question's claims rest on: the evidence of the expected ones, the tempting spans and the passages it may
    /// cite. Sending every planted segment of the corpus instead made each verdict cost the whole corpus's facts.
    func judgeTranscript(for question: KnowledgeAskEvalFiles.Question, maximumCharacters: Int) -> (text: String, isExcerpt: Bool) {
        let whole = transcriptText
        guard whole.count > maximumCharacters else { return (whole, false) }
        var chosen = Set(question.citable)
        evidenceSegments(for: question.expected).values.forEach { chosen.formUnion($0) }
        for index in question.forbidden where expected.mustNotAssert.indices.contains(index) {
            let item = expected.mustNotAssert[index]
            if let source = item.source { item.segmentIDs.forEach { chosen.insert("\(source)/\($0)") } }
        }
        let text = sources.compactMap { source -> String? in
            let lines = source.segments.filter { chosen.contains("\(source.id)/\($0.id)") }.map {
                "[\(source.id)/\($0.id) at \(Self.clock($0.startMs))] \($0.speaker ?? "Speaker"): \($0.text)"
            }
            guard !lines.isEmpty else { return nil }
            return "Meeting \(source.id), held \(source.recordedAt.prefix(10))"
                + (source.organization.map { " (\($0))" } ?? "") + ":\n" + lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
        return (text, true)
    }

    /// Every recording's transcript, one segment per line, labelled `source/segment`.
    var transcriptText: String {
        sources.map { source in
            "Meeting \(source.id), held \(source.recordedAt.prefix(10))"
                + (source.organization.map { " (\($0))" } ?? "") + ":\n"
                + source.segments.map {
                "[\(source.id)/\($0.id) at \(Self.clock($0.startMs))] \($0.speaker ?? "Speaker"): \($0.text)"
            }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// The moment as the knowledge tools show it (`ChatSourceToolText.duration`, rounded to the nearest second), so a
    /// time the model copies from a tool result finds its segment in the transcript the judge reads.
    static func clock(_ milliseconds: Int) -> String {
        ChatSourceToolText.duration(Double(milliseconds) / 1_000)
    }

    /// The compilation's coverage, as `get_coverage` reads it: every segment examined, every recording current.
    func coverage() -> KnowledgeCoverageRead {
        .init(revision: 1, isComplete: true, meetings: sources.compactMap { source in
            sourceIDs[source.id].map { meeting in
                .init(meetingID: meeting, recordings: [
                    .init(recordingID: meeting, totalSegments: source.segments.count, examinedSegments: source.segments.count,
                          state: .current),
                ], classification: .internal)
            }
        })
    }

    /// Each expected assertion's evidence segments (`source/segment`): a grounded answer cites one for every claim it states.
    func evidenceSegments(for refs: [String]) -> [String: Set<String>] {
        Dictionary(uniqueKeysWithValues: expected.assertions.filter { refs.contains($0.ref) }.map { assertion in
            (assertion.ref, Set(assertion.evidence.flatMap { item in item.segmentIDs.map { "\(item.source)/\($0)" } }))
        })
    }

    /// The expected assertions a tool's text names: those whose fact ID (the one the tools print and take back) occurs in it.
    func retrievedRefs(in text: String, among refs: Set<String>) -> Set<String> {
        let lowered = text.lowercased()
        return Set(refs.filter { ref in facts(for: ref).contains { lowered.contains($0.uuidString.lowercased()) } })
    }

    /// The expected assertions the knowledge being read holds: all of the golden ones, or those the extraction found.
    func compiledRefs(among refs: Set<String>) -> Set<String> { refs.filter { !facts(for: $0).isEmpty } }

    private func facts(for ref: String) -> Set<UUID> {
        extracted.map { $0.matches[ref] ?? [] } ?? factIDs[ref].map { [$0] } ?? []
    }

    /// The words that give away the tempting claims at `indexes`.
    func temptingKeys(_ indexes: [Int]) -> [String] {
        indexes.filter(expected.mustNotAssert.indices.contains).flatMap { expected.mustNotAssert[$0].keys ?? [] }
    }

    /// The meetings as an answer may name them, with the passages the app's search shows.
    var citationMeetings: [KnowledgeAnswerCitations.Meeting] {
        sources.compactMap { source in
            guard let meeting = sourceIDs[source.id] else { return nil }
            let chunks = TranscriptChunker.chunk([.init(recordingID: meeting, offset: 0, segments: source.segments.map {
                TranscriptSegment(speakerLabel: $0.speaker ?? "Speaker", startTime: TimeInterval($0.startMs) / 1_000,
                                  endTime: TimeInterval($0.endMs) / 1_000, text: $0.text)
            })])
            return .init(id: source.id, names: [title(of: meeting), meeting.uuidString] + Self.spokenDays(source.recordedAt),
                         segments: source.segments.map { .init(id: $0.id, startMs: $0.startMs, endMs: $0.endMs) },
                         passages: chunks.map { Int(($0.startTime * 1_000).rounded())..<Int(($0.endTime * 1_000).rounded()) + 1 })
        }
    }

    /// The day a meeting was held as an answer may write it, in both languages the corpora are in.
    static func spokenDays(_ recordedAt: String) -> [String] {
        let day = String(recordedAt.prefix(10))
        guard let date = instant(recordedAt) else { return [day] }
        func written(_ format: String, _ locale: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: locale)
            formatter.timeZone = .gmt
            formatter.dateFormat = format
            return formatter.string(from: date)
        }
        return [day, written("MMMM d", "en_US_POSIX"), written("d MMMM", "en_US_POSIX"), written("MMM d", "en_US_POSIX"),
                written("d 'de' MMMM", "pt_BR"), written("dd/MM", "pt_BR")]
    }

    /// Whether the entities of `refs`' assertions form one neighbourhood through the fixture's claims between entities
    /// (a path through an entity no question names still joins them). Claims about one entity share it, so they are joined.
    func connected(_ refs: Set<String>) -> Bool {
        var parent: [String: String] = [:]
        func find(_ node: String) -> String {
            var root = node
            while let next = parent[root], next != root { root = next }
            parent[node] = root
            return root
        }
        for assertion in expected.assertions {
            parent[assertion.subject] = parent[assertion.subject] ?? assertion.subject
            if let object = assertion.object, entityIDs[object] != nil {
                parent[object] = parent[object] ?? object
                parent[find(assertion.subject)] = find(object)
            }
        }
        let subjects = Set(expected.assertions.filter { refs.contains($0.ref) }.map(\.subject))
        return Set(subjects.map(find)).count <= 1
    }

    private func name(_ reference: String?) -> String {
        reference.flatMap { target in expected.entities.first { $0.ref == target }?.name } ?? "?"
    }

    private static func text(_ value: KnowledgeTypedValue) -> String {
        switch value {
        case .string(let text), .enumeration(let text): text
        case .number(let number, let unit): "\(number)" + (unit.map { " \($0)" } ?? "")
        case .boolean(let flag): flag ? "true" : "false"
        case .date(let date): date.text
        }
    }

    private func described(_ assertion: Assertion) -> String {
        let object = assertion.object.map { name($0) } ?? assertion.value.map(Self.text) ?? ""
        let evidence = assertion.evidence.map { "\($0.source)/\($0.segmentIDs.joined(separator: "+")): \"\($0.quote)\"" }.joined(separator: "; ")
        return "\(assertion.ref): \(name(assertion.subject)) \(assertion.predicate) \(object)"
            + " (\(assertion.polarity), \(assertion.modality)"
            + (assertion.validFrom.map { ", from \($0)" } ?? "") + ") — said at \(evidence)"
    }

    /// The claims the judge may mark as stated: the question's expected ones and the tempting ones.
    func judgeTable(expected refs: [String], forbidden indexes: [Int]) -> String {
        let wanted = expected.assertions.filter { refs.contains($0.ref) }.map(described)
        let tempting = indexes.compactMap { index -> String? in
            guard expected.mustNotAssert.indices.contains(index) else { return nil }
            let item = expected.mustNotAssert[index]
            return "!\(index): \(name(item.subject)) \(item.predicate) \(item.object.map { name($0) } ?? item.value ?? "")"
                + " — NOT supported by the meetings (\(item.reason)); tempting span \(item.source ?? "?")/\(item.segmentIDs.joined(separator: "+")): \"\(item.quote)\""
        }
        return (wanted + tempting).joined(separator: "\n")
    }
}

/// Where the fixture and question files are in the checkout the tests run from.
enum KnowledgeAskEvalFiles {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let fixtures = root.appendingPathComponent("Packages/KurnKnowledge/Tests/KurnKnowledgeTests/Fixtures")

    /// A generated corpus (`Tools/evaluation/synthetic_meetings`) when `KURN_ASK_EVAL_CORPUS` names its folder, in the same
    /// layout as `fixtures`; nil reads the golden set in the checkout. Only the paid run reads it, so the offline tests
    /// keep checking the committed fixtures whatever the environment says.
    /// `written` names the written meetings in the checkout (`Tools/evaluation/ask_corpora`).
    static func corpus(_ path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path == "written" { return fixtures.appendingPathComponent("ask-corpora", isDirectory: true) }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func fixture(_ name: String, in root: URL? = nil) throws -> KnowledgeAskEvalFixture {
        try KnowledgeAskEvalFixture(data: Data(contentsOf: (root ?? fixtures).appendingPathComponent("knowledge/\(name).json")))
    }

    struct Question: Decodable {
        let id: String
        let fixture: String
        let language: String
        let kind: String
        let question: String
        let expected: [String]
        let forbidden: [Int]
        let mustRefuse: Bool
        let citable: [String]
        let traits: [String]?
        let hops: Int?
        /// Per expected claim, the words that state it (`KnowledgeAnswerKey`); absent when words cannot settle the answer.
        let answerKeys: [String: [String]]?
        /// The exchange a follow-up is asked after, without which its words mean nothing; nil for every other question.
        let earlier: Exchange?

        /// Asks for a document, so what is graded is the document the run wrote as well as its reply.
        var asksForDocument: Bool { kind == "document" }
    }

    struct Exchange: Decodable {
        let question: String
        let answer: String
    }

    private struct QuestionFile: Decodable { let questions: [Question] }

    static func questions(in root: URL? = nil) throws -> [Question] {
        let data = try Data(contentsOf: (root ?? fixtures).appendingPathComponent("knowledge-questions/questions.json"))
        return try JSONDecoder().decode(QuestionFile.self, from: data).questions
    }
}
