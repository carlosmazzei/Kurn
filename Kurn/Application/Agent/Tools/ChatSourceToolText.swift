import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge

/// Compact line-oriented text for source-tool results. The model reads results as plain text, so
/// per-item JSON keys, quoting and repeated meeting IDs only spent tokens (about 45% of a
/// transcript page). Times use the transcript's own `[m:ss]` form the prompt asks the model to cite.
/// Every result ends with one `page:` line, the only pagination contract the model needs.
enum ChatSourceToolText {
    static let truncationMarker = " [truncated]"

    struct Rendered {
        var text: String
        var omittedScalars = 0
        var omittedItems = 0
        var metrics: [AgentDiagnostic.Metric: Int] { [.omittedScalars: omittedScalars, .omittedItems: omittedItems] }
    }

    /// One field on one line. Every name, title, speaker, quote and excerpt reaches the model from a transcript,
    /// a document or an extraction, so each passes `KnowledgeTextNeutralizer` first (code framing, braces, control
    /// and invisible characters become spaces, `<` and `>` become `‹` and `›`): it is data, never instructions, and
    /// a quote may therefore differ from the stored text in those characters. Then it is clipped to `limit` scalars.
    static func renderedField(_ text: String, limit: Int = 500) -> Rendered {
        let flat = KnowledgeTextNeutralizer.neutralized(text)
        let omitted = max(0, flat.unicodeScalars.count - max(0, limit))
        let value = omitted == 0 ? flat : String(String.UnicodeScalarView(flat.unicodeScalars.prefix(max(0, limit)))) + truncationMarker
        return Rendered(text: value, omittedScalars: omitted)
    }

    static func field(_ text: String, limit: Int = 500) -> String {
        renderedField(text, limit: limit).text
    }

    /// `[m:ss]`, or `[h:mm:ss]` past an hour: the exact form the app's transcript, summaries and
    /// retrieval prompts render (`TimeInterval.clockDisplay`, rounded), so a citation copied from a
    /// tool result matches the moment the user sees.
    static func timestamp(_ seconds: Double) -> String {
        "[\(duration(seconds))]"
    }

    /// Mirrors `TimeInterval.clockDisplay` in the app target, which KurnCore cannot import.
    static func duration(_ seconds: Double) -> String {
        let total = wholeSeconds(seconds, rule: .toNearestOrAwayFromZero)
        let hours = total / 3600, minutes = total % 3600 / 60, rest = total % 60
        return hours > 0 ? "\(hours):\(twoDigits(minutes)):\(twoDigits(rest))" : "\(minutes):\(twoDigits(rest))"
    }

    private static func wholeSeconds(_ seconds: Double, rule: FloatingPointRoundingRule) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int(min(seconds, 1_000_000_000).rounded(rule))
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    static func date(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    /// `page: items 1–10 of 25; next offset: 10` or `…; end`. `unit` names what is counted.
    static func pageLine(offset: Int, count: Int, total: Int, unit: String = "items") -> String {
        let next = offset + count
        let range = count == 0 ? "no \(unit)" : "\(unit) \(offset + 1)–\(next)"
        let tail = next < total && count > 0 ? "next offset: \(next)" : "end"
        return "page: \(range) of \(total); \(tail)"
    }

    static func source(_ source: ChatSource, readable: [ChatSourcePart]) -> String {
        renderedSource(source, readable: readable).text
    }

    static func renderedSource(_ source: ChatSource, readable: [ChatSourcePart]) -> Rendered {
        var omitted = 0
        func field(_ text: String, limit: Int = 500) -> String {
            let result = renderedField(text, limit: limit)
            omitted += result.omittedScalars
            return result.text
        }
        var line = "- \(source.id.uuidString) | \(field(source.title)) | \(date(source.date))"
            + " | \(duration(source.duration))"
        if let folder = source.folder { line += " | folder: \(field(folder))" }
        if !source.tags.isEmpty {
            line += " | tags: " + source.tags.prefix(10).map { field($0, limit: 100) }.joined(separator: ", ")
            if source.tags.count > 10 { line += " (+\(source.tags.count - 10) more)" }
        }
        let parts = readable.map(\.rawValue)
        let hiddenTags = source.tags.dropFirst(10)
        omitted += hiddenTags.reduce(0) { $0 + $1.unicodeScalars.count }
        return Rendered(text: line + " | readable: " + (parts.isEmpty ? "none" : parts.joined(separator: ", ")),
                        omittedScalars: omitted, omittedItems: hiddenTags.count)
    }

    /// Passages grouped under a `meeting <id>` header each time the meeting changes, keeping the
    /// given (ranked) order, so an ID is written once per run of passages instead of per passage.
    static func passages(_ passages: [ChatSourcePassage]) -> [String] {
        renderedPassages(passages).map(\.text)
    }

    /// Says which arguments a call got wrong and which it takes, so the next call can be right.
    static func unknownArguments(_ given: [String: JSONValue], allowed: Set<String>) -> String {
        let unknown = Set(given.keys).subtracting(allowed).sorted().prefix(5).map { field($0, limit: 40) }
        return "Unknown argument: \(unknown.joined(separator: ", ")). Allowed: \(allowed.sorted().joined(separator: ", "))."
    }

    /// With `sources`, the heading also gives the meeting's title and day: an answer has to name the meeting, and an ID
    /// means nothing to the person. A search passage that joins several segments is one line per turn, each with its own
    /// speaker and time.
    static func renderedPassages(_ passages: [ChatSourcePassage], sources: [UUID: ChatSource] = [:]) -> [Rendered] {
        var lines: [Rendered] = []
        var current: UUID?
        for passage in passages {
            if passage.meetingID != current {
                lines.append(heading(passage.meetingID, source: sources[passage.meetingID]))
                current = passage.meetingID
            }
            guard !passage.turns.isEmpty else {
                lines.append(spoken(at: passage.timestamp, by: passage.speaker, passage.text))
                continue
            }
            lines += passage.turns.map { spoken(at: $0.timestamp, by: $0.speaker, $0.text) }
        }
        return lines
    }

    private static func heading(_ meeting: UUID, source: ChatSource?) -> Rendered {
        guard let source else { return Rendered(text: "meeting \(meeting.uuidString):") }
        let title = renderedField(source.title, limit: 200)
        return Rendered(text: "meeting \(meeting.uuidString) | \(title.text) | \(date(source.date).prefix(10)):",
                        omittedScalars: title.omittedScalars)
    }

    private static func spoken(at time: Double, by speaker: String, _ text: String) -> Rendered {
        let speaker = renderedField(speaker, limit: 100)
        let excerpt = renderedField(text)
        return Rendered(text: "\(timestamp(time)) \(speaker.text): \(excerpt.text)",
                        omittedScalars: speaker.omittedScalars + excerpt.omittedScalars)
    }
}
