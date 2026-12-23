import Foundation
import KurnCore

/// Measures whether a question's words find the passages that answer it, with the app's own passages (`TranscriptChunker`)
/// and ranking (`HybridSearchRanking`) and no model. An Ask answer that never saw the evidence cannot be right, so this
/// tells a retrieval miss from a model's mistake for free, on Linux. It is the lexical half of the hybrid search: the
/// embeddings need Apple's framework, so a paraphrase scores lower here than on a device.
struct AskRetrievalBenchmark {
    struct Segment: Decodable { let id: String; let speaker: String?; let startMs: Int; let endMs: Int; let text: String }
    struct Source: Decodable { let id: String; let segments: [Segment] }
    struct Evidence: Decodable { let source: String; let segmentIDs: [String] }
    struct Assertion: Decodable { let ref: String; let evidence: [Evidence] }
    struct Expected: Decodable { let assertions: [Assertion] }
    struct Corpus: Decodable { let id: String; let language: String; let sources: [Source]; let expected: Expected? }
    struct Question: Decodable {
        let id: String, fixture: String, language: String, kind: String, question: String
        let expected: [String]?
        let traits: [String]?
        /// Groups of `source/segment`, any one of which shows that part of the answer (QMSum, which has no golden claims).
        let evidence: [[String]]?
        /// The one meeting the question is about; nil searches them all.
        let meeting: String?
    }
    struct QuestionFile: Decodable { let questions: [Question] }

    /// One question's outcome: the 1-based rank of the first passage holding each part of the evidence, nil when none does.
    struct Result: Equatable { let question: String; let group: String; let isParaphrase: Bool; let ranks: [Int?] }

    let corpora: [String: Corpus]
    let questions: [Question]

    init(folder: URL) throws {
        let decoder = JSONDecoder()
        let asked = try decoder.decode(QuestionFile.self, from: Data(contentsOf: folder.appendingPathComponent("knowledge-questions/questions.json")))
        // A follow-up's own words are not what a search would be given, and a document rests on facts from all over.
        questions = asked.questions.filter { !["followup", "document"].contains($0.kind) }
        corpora = try Dictionary(uniqueKeysWithValues: Set(questions.map(\.fixture)).map { name in
            (name, try decoder.decode(Corpus.self, from: Data(contentsOf: folder.appendingPathComponent("knowledge/\(name).json"))))
        })
    }

    private struct Passage { let source: String; let text: String; let segments: Set<String> }

    private static func passages(_ corpus: Corpus) -> [Passage] {
        corpus.sources.flatMap { source -> [Passage] in
            let segments = source.segments.map {
                TranscriptSegment(speakerLabel: $0.speaker ?? "Speaker", startTime: Double($0.startMs) / 1_000,
                                  endTime: Double($0.endMs) / 1_000, text: $0.text)
            }
            return TranscriptChunker.chunk([.init(recordingID: UUID(), offset: 0, segments: segments)]).map { chunk in
                let held = source.segments.filter {
                    Double($0.startMs) / 1_000 >= chunk.startTime && Double($0.endMs) / 1_000 <= chunk.endTime
                }
                return Passage(source: source.id, text: chunk.text, segments: Set(held.map { "\(source.id)/\($0.id)" }))
            }
        }
    }

    private static func evidence(of question: Question, in corpus: Corpus) -> [Set<String>] {
        if let groups = question.evidence { return groups.map(Set.init) }
        let wanted = Set(question.expected ?? [])
        let cited = (corpus.expected?.assertions ?? []).filter { wanted.contains($0.ref) }.map { assertion in
            Set(assertion.evidence.flatMap { item in item.segmentIDs.map { "\(item.source)/\($0)" } })
        }
        // Two claims resting on one passage are one thing to find.
        return Array(Set(cited)).sorted { ($0.min() ?? "") < ($1.min() ?? "") }
    }

    /// `asOneLibrary` searches every corpus at once, as the library-wide Ask does. A short series has so few passages that
    /// ten results hold a good part of it by chance; one pool is the harder and more honest measure.
    func run(asOneLibrary: Bool = false) -> [Result] {
        let cut = corpora.mapValues(Self.passages)
        let library = asOneLibrary ? cut.sorted { $0.key < $1.key }.flatMap { name, passages in
            passages.map { Passage(source: "\(name)|\($0.source)", text: $0.text, segments: Set($0.segments.map { "\(name)|\($0)" })) }
        } : []
        return questions.compactMap { question in
            guard let corpus = corpora[question.fixture], let all = cut[question.fixture] else { return nil }
            var evidence = Self.evidence(of: question, in: corpus)
            if asOneLibrary { evidence = evidence.map { Set($0.map { "\(question.fixture)|\($0)" }) } }
            guard !evidence.isEmpty else { return nil }
            let pool = asOneLibrary ? library : question.meeting.map { meeting in all.filter { $0.source == meeting } } ?? all
            let ranked = HybridSearchRanking.bm25Order(query: question.question, texts: pool.map(\.text)).map { pool[$0] }
            return Result(question: question.id, group: "\(corpus.id) \(question.kind)",
                          isParaphrase: question.traits?.contains("paraphrase") ?? false,
                          ranks: evidence.map { part in
                              ranked.firstIndex { !$0.segments.isDisjoint(with: part) }.map { $0 + 1 }
                          })
        }
    }

    struct Metrics: Equatable {
        let questions: Int
        /// Some of the evidence is in the first ten passages, what one search shows.
        let hitAt10: Double
        /// All of it is.
        let allAt10: Double
        /// The mean of one over the best rank.
        let reciprocalRank: Double

        init(_ results: [Result], limit: Int = 10) {
            questions = results.count
            func mean(_ value: (Result) -> Double) -> Double {
                results.isEmpty ? 0 : results.map(value).reduce(0, +) / Double(results.count)
            }
            hitAt10 = mean { $0.ranks.contains { ($0 ?? .max) <= limit } ? 1 : 0 }
            allAt10 = mean { $0.ranks.allSatisfy { ($0 ?? .max) <= limit } ? 1 : 0 }
            reciprocalRank = mean { $0.ranks.compactMap { $0 }.min().map { 1 / Double($0) } ?? 0 }
        }

        func line(_ label: String) -> String {
            func text(_ value: Double) -> String { String(format: "%.3f", value) }
            return "[ask-retrieval] \(label) questions=\(questions) hit@10=\(text(hitAt10)) all@10=\(text(allAt10)) mrr=\(text(reciprocalRank))"
        }
    }

    /// One line per corpus and kind, then the corpus's paraphrases and its total.
    static func lines(_ results: [Result]) -> [String] {
        let corpora = Dictionary(grouping: results) { String($0.group.split(separator: " ")[0]) }
        return corpora.sorted { $0.key < $1.key }.flatMap { name, rows -> [String] in
            let kinds = Dictionary(grouping: rows) { String($0.group.split(separator: " ")[1]) }.sorted { $0.key < $1.key }
            let paraphrased = rows.filter(\.isParaphrase)
            return kinds.map { Metrics($0.value).line("corpus=\(name) kind=\($0.key)") }
                + (paraphrased.isEmpty ? [] : [Metrics(paraphrased).line("corpus=\(name) wording=paraphrase"),
                                               Metrics(rows.filter { !$0.isParaphrase }).line("corpus=\(name) wording=direct")])
                + [Metrics(rows).line("corpus=\(name) kind=all")]
        }
    }
}
