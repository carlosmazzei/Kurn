import Foundation

/// Which passages an Ask answer cites, read from its text (K7.0). The evaluation used to ask its judge, which sees only the
/// segments that hold a fact: a time copied from a search result names the start of a longer passage, matched none of them
/// and counted against a correct citation. Reading it here is exact, repeatable and free.
public enum KnowledgeAnswerCitations {
    public struct Segment: Equatable, Sendable {
        public let id: String
        public let startMs: Int
        public let endMs: Int

        public init(id: String, startMs: Int, endMs: Int) {
            self.id = id
            self.startMs = startMs
            self.endMs = endMs
        }
    }

    /// One meeting as an answer may name it, with the passages the search tools show (each a run of segments).
    public struct Meeting: Equatable, Sendable {
        public let id: String
        /// Everything that names it in an answer besides its ID: its title, the day it was held.
        public let names: [String]
        public let segments: [Segment]
        public let passages: [Range<Int>]

        public init(id: String, names: [String], segments: [Segment], passages: [Range<Int>] = []) {
            self.id = id
            self.names = names
            self.segments = segments
            self.passages = passages
        }
    }

    /// The cited `meeting/segment` IDs. A moment that is inside a segment, or that starts a segment or a passage, cites it;
    /// for a passage, the segments of it in `citable`. A moment is looked up in the meeting named closest before it, then in
    /// the other meetings the answer names. One that matches nothing is `meeting/unseen`, never dropped.
    public static func cited(in answer: String, meetings: [Meeting], citable: Set<String>) -> Set<String> {
        var result: Set<String> = []
        for match in answer.matches(of: #/\b(m[0-9]+)/(s[0-9]+)\b/#) {
            result.insert("\(match.1)/\(match.2)")
        }
        let named = mentions(in: answer, meetings: meetings)
        for moment in moments(in: answer) {
            let before = named.last { $0.position <= moment.position }
            let nearest = before ?? named.first ?? (meetings.count == 1 ? (position: answer.startIndex, index: 0) : nil)
            guard let nearest else {
                result.insert("unnamed/unseen")
                continue
            }
            let order = [nearest.index] + Set(named.map(\.index)).subtracting([nearest.index]).sorted()
            let hits = order.map { index in (index, segments(at: moment.seconds, in: meetings[index])) }
            if let supported = hits.lazy.map({ index, ids in Set(ids.map { "\(meetings[index].id)/\($0)" }).intersection(citable) })
                .first(where: { !$0.isEmpty }) {
                result.formUnion(supported)
            } else {
                result.insert("\(meetings[nearest.index].id)/\(hits[0].1.first ?? "unseen")")
            }
        }
        return result
    }

    /// The segments a cited second may mean: those it falls in or that start there, then those of a passage starting there.
    /// Times are shown rounded to a second, so a start is matched within one.
    static func segments(at seconds: Int, in meeting: Meeting) -> [String] {
        func starts(_ milliseconds: Int) -> Bool { abs(Double(milliseconds) / 1_000 - Double(seconds)) <= 1 }
        let direct = meeting.segments.filter { starts($0.startMs) || ($0.startMs..<max($0.endMs, $0.startMs + 1)).contains(seconds * 1_000) }
        let passages = meeting.passages.filter { starts($0.lowerBound) }
        let within = meeting.segments.filter { segment in passages.contains { $0.contains(segment.startMs) } }
        return (direct + within.filter { !direct.contains($0) }).map(\.id)
    }

    private static func mentions(in answer: String, meetings: [Meeting]) -> [(position: String.Index, index: Int)] {
        var found: [(position: String.Index, index: Int)] = []
        for (index, meeting) in meetings.enumerated() {
            for name in [meeting.id] + meeting.names where !name.isEmpty {
                var from = answer.startIndex
                while let range = answer.range(of: name, options: [.caseInsensitive], range: from..<answer.endIndex) {
                    from = range.upperBound
                    if KnowledgeAnswerKey.isWhole(range, in: answer) { found.append((range.lowerBound, index)) }
                }
            }
        }
        return found.sorted { $0.position == $1.position ? $0.index < $1.index : $0.position < $1.position }
    }

    /// `m:ss` and `h:mm:ss` moments. The end of a range ("12:30–12:45") cites nothing of its own, and a clock inside an ISO
    /// date is not a moment.
    private static func moments(in answer: String) -> [(position: String.Index, seconds: Int)] {
        answer.matches(of: #/(?:([0-9]{1,2}):)?([0-9]{1,3}):([0-5][0-9])/#).compactMap { match in
            let range = match.range
            if range.lowerBound > answer.startIndex {
                let previous = answer[answer.index(before: range.lowerBound)]
                if previous.isNumber || ":T-–—".contains(previous) { return nil }
            }
            if range.upperBound < answer.endIndex, answer[range.upperBound].isNumber || answer[range.upperBound] == ":" { return nil }
            let hours = match.1.flatMap { Int($0) } ?? 0
            guard let minutes = Int(match.2), let seconds = Int(match.3) else { return nil }
            return (range.lowerBound, hours * 3_600 + minutes * 60 + seconds)
        }
    }
}

/// Settles an answer without a judge when finding the words is enough: every expected claim's amount, date or name is there
/// and none of the tempting ones is. Anything else goes to the judge, so a key never fails an answer.
public enum KnowledgeAnswerKey {
    /// `expected` holds the accepted forms of each claim; `tempting` those of the claims the answer must not state.
    public static func settles(_ answer: String, expected: [String: [String]], tempting: [String]) -> Bool {
        guard !expected.isEmpty else { return false }
        let text = folded(answer)
        return expected.values.allSatisfy { forms in forms.contains { contains($0, in: text) } }
            && !tempting.contains { contains($0, in: text) }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func contains(_ form: String, in text: String) -> Bool {
        let form = folded(form)
        guard !form.isEmpty else { return false }
        var from = text.startIndex
        while let range = text.range(of: form, range: from..<text.endIndex) {
            if isWhole(range, in: text) { return true }
            from = text.index(after: range.lowerBound)
        }
        return false
    }

    /// Not a piece of a longer word or number: "50 thousand" is not in "450 thousand", nor "m1" in "m12".
    static func isWhole(_ range: Range<String.Index>, in text: String) -> Bool {
        if range.lowerBound > text.startIndex {
            let previous = text[text.index(before: range.lowerBound)]
            if previous.isLetter || previous.isNumber { return false }
        }
        guard range.upperBound < text.endIndex else { return true }
        let next = text[range.upperBound]
        return !next.isLetter && !next.isNumber
    }
}
