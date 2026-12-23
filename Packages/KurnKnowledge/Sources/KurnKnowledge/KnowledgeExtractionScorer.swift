import Foundation

/// How much of a fixture's golden facts an extraction found (K0.4), apart from how well the answers over them read.
/// A fact is found when the same kind of claim joins the same names; its date, modality and evidence are not compared.
public enum KnowledgeExtractionScorer {
    public struct Fact: Equatable, Sendable {
        /// Every name of the subject, its aliases included.
        public let subject: Set<String>
        public let predicate: KnowledgePredicate
        /// Every name of the object entity, or the one form of a value (`KnowledgeExtractionScorer.text`).
        public let object: Set<String>
        public let polarity: KnowledgePolarity

        public init(subject: Set<String>, predicate: KnowledgePredicate, object: Set<String>, polarity: KnowledgePolarity) {
            self.subject = Set(subject.map(KnowledgeExtractionScorer.plain))
            self.predicate = predicate
            self.object = Set(object.map(KnowledgeExtractionScorer.plain))
            self.polarity = polarity
        }

        public func matches(_ other: Fact) -> Bool {
            predicate == other.predicate && polarity == other.polarity
                && !subject.isDisjoint(with: other.subject) && !object.isDisjoint(with: other.object)
        }
    }

    public struct Report: Equatable, Sendable {
        public let golden: Int
        public let found: Int
        public let extracted: Int
        /// Extracted facts matching no golden one. In a corpus whose golden set is complete they are inventions or
        /// harmless extras (a topic discussed); the count tells runs apart, it is not a precision.
        public let unmatched: Int
        public let recallByPredicate: [KnowledgePredicate: Double]

        public var recall: Double { golden == 0 ? 1 : Double(found) / Double(golden) }
    }

    public static func score(_ extracted: [Fact], against golden: [Fact]) -> Report {
        let found = golden.map { fact in extracted.contains { $0.matches(fact) } }
        var totals: [KnowledgePredicate: (found: Int, all: Int)] = [:]
        for (fact, isFound) in zip(golden, found) {
            let count = totals[fact.predicate, default: (0, 0)]
            totals[fact.predicate] = (count.found + (isFound ? 1 : 0), count.all + 1)
        }
        return Report(golden: golden.count, found: found.filter { $0 }.count, extracted: extracted.count,
                      unmatched: extracted.filter { fact in !golden.contains { $0.matches(fact) } }.count,
                      recallByPredicate: totals.mapValues { Double($0.found) / Double($0.all) })
    }

    /// One form of a typed value, so "450000" and "450000.0" are the same amount. Units are not compared.
    public static func text(_ value: KnowledgeTypedValue) -> String {
        switch value {
        case .string(let text), .enumeration(let text): text
        case .number(let number, _): number == number.rounded() && abs(number) < 1e15 ? "\(Int64(number))" : "\(number)"
        case .boolean(let flag): flag ? "true" : "false"
        case .date(let date): date.text
        }
    }

    /// The name without the word that says what it is, since "Project Kestrel" and "Kestrel" are one project.
    static func plain(_ name: String) -> String {
        let framing: Set = ["the", "a", "o", "project", "projeto", "team", "time", "de"]
        var words = KnowledgeEntityResolver.normalizedName(name).split(separator: " ").map(String.init)
        while words.count > 1, framing.contains(words[0]) { words.removeFirst() }
        while words.count > 1, ["project", "projeto", "team"].contains(words[words.count - 1]) { words.removeLast() }
        return words.joined(separator: " ")
    }
}
