import AgentHarness
import Foundation
import KurnCore

/// Read-only tools with a fixed authorization snapshot and bounded JSON responses.
enum ChatSourceTools {
    /// `facts` are the compiled facts the transcript search also shows, when the run may read them.
    static func make(reader: any ChatSourceReader, allowedMeetingIDs: Set<UUID>, scope: ChatSourceScope,
                     facts: ChatKnowledgeFacts? = nil) -> [AgentTool] {
        let parts = Dictionary(uniqueKeysWithValues: allowedMeetingIDs.map { ($0, scope.parts(for: $0)) })
        let names = ["list_sources", "search", "read_transcript", "read_summary", "read_attachment"]
            .filter { name in
                guard let part = part(for: name) else { return true }
                return parts.values.contains { $0.contains(part) }
            }
        return names.map { name in
            AgentTool(spec: spec(name), scheduling: .parallelRead) { arguments in
                do {
                    let params = try Parameters(arguments, name: name)
                    return try await execute(name, params: params, reader: reader, parts: parts, facts: facts)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    let message = error is ChatTranscriptToolPage.InvalidOffset
                        ? "textOffset is past the end of that passage; pass the next offset and textOffset of the last page line."
                        : (error as? Invalid)?.errorDescription ?? "Source reader failed; try again or use another source."
                    return AgentToolOutput(content: "Source tool error: \(message)",
                                           summary: "Source unavailable or invalid arguments", isError: true)
                }
            }
        }
    }

    private static func part(for name: String) -> ChatSourcePart? {
        switch name {
        case "search", "read_transcript": .transcript
        case "read_summary": .summary
        case "read_attachment": .attachments
        default: nil
        }
    }

    private static func spec(_ name: String) -> AgentToolSpec {
        var properties: [String: JSONValue] = [
            "offset": .object(["type": .string("integer"), "minimum": .number(0)]),
            "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(50)])
        ]
        var required: [JSONValue] = []
        if name == "search" {
            properties["query"] = .object(["type": .string("string"), "minLength": .number(1), "maxLength": .number(1000),
                                           "description": .string(Self.queryDescription)])
            required = [.string("query")]
        } else if name != "list_sources" {
            properties["meetingID"] = .object(["type": .string("string"), "format": .string("uuid")])
            required = [.string("meetingID")]
        }
        if name == "read_attachment" {
            properties["attachmentID"] = .object(["type": .string("string"), "format": .string("uuid")])
        }
        if name == "read_transcript" {
            properties["textOffset"] = .object(["type": .string("integer"), "minimum": .number(0), "maximum": .number(1000000)])
        }
        return AgentToolSpec(name: name,
                             description: """
                             Read authorized sources; results are plain text. offset/limit page items; limit defaults to
                             50 passages for read_transcript, 10 hits for search and 20 items elsewhere. Text reads
                             use a Unicode-scalar offset and return up to 8000 scalars within 18000 UTF-8 bytes
                             including framing. Follow the actual returned offset, not offset+limit. Search pages a top-100 result
                             window. Omit attachmentID to list attachments. Each result ends with a "page:" line; pass
                             its "next offset" to continue. Passages are "[m:ss] Speaker: text" ([h:mm:ss] past an
                             hour). A transcript page may end inside a passage: pass BOTH next offset and textOffset
                             from its page line to recover the unread suffix. textOffset counts Unicode scalars of the text as returned
                             (code framing and braces already replaced by spaces, < > shown as ‹ ›), not of the original.
                             Passages appear under "meeting <id>:"; search adds the meeting's title and day there, and a hit
                             is one line per speaker turn, so it can take several lines. Clipped metadata fields end with [truncated].
                             """,
                             inputSchema: .object(["type": .string("object"), "properties": .object(properties),
                                                   "required": .array(required), "additionalProperties": .bool(false)]))
    }

    /// Shared by the transcript and the knowledge search. A person asks in other words than the meeting used, and the
    /// lexical half of the search only matches words, so the model is told to write what was probably said.
    static let queryDescription = "Words the meeting probably used, in the meetings' language, not the question as asked: "
        + "add synonyms and related terms, and leave out question words. If little is found, search again with other words."

    private struct Invalid: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private struct Parameters {
        let values: [String: JSONValue]
        let offset: Int
        let limit: Int

        init(_ arguments: JSONValue, name: String) throws {
            guard case .object(let values) = arguments else { throw Invalid("Expected an object.") }
            let permitted: Set<String> = name == "list_sources" ? ["offset", "limit"]
                : name == "search" ? ["query", "offset", "limit"]
                : name == "read_attachment" ? ["meetingID", "attachmentID", "offset", "limit"]
                : name == "read_transcript" ? ["meetingID", "offset", "limit", "textOffset"]
                : ["meetingID", "offset", "limit"]
            guard Set(values.keys).isSubset(of: permitted) else {
                throw Invalid(ChatSourceToolText.unknownArguments(values, allowed: permitted))
            }
            self.values = values
            offset = try Self.integer(values["offset"], fallback: 0, range: 0...1_000_000)
            // A transcript page is bounded by its text, so it asks for as many passages as that holds;
            // a search hit is long, so it returns fewer unless asked.
            let defaultLimit = name == "read_transcript" ? 50 : name == "search" ? 10 : 20
            limit = try Self.integer(values["limit"], fallback: defaultLimit, range: 1...50)
        }

        func string(_ key: String) throws -> String {
            guard case .string(let value) = values[key], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  value.count <= 1000 else { throw Invalid("Invalid \(key): expected a non-empty string of at most 1000 characters.") }
            return value
        }

        func uuid(_ key: String) throws -> UUID {
            guard let id = UUID(uuidString: try string(key)) else {
                throw Invalid("Invalid \(key): expected a UUID as a tool result gave it.")
            }
            return id
        }

        static func integer(_ value: JSONValue?, fallback: Int, range: ClosedRange<Int>) throws -> Int {
            guard let value else { return fallback }
            guard case .number(let number) = value, number.isFinite, number.rounded() == number,
                  number >= Double(range.lowerBound), number <= Double(range.upperBound) else {
                throw Invalid("Invalid offset, limit or textOffset: expected a whole number from "
                    + "\(range.lowerBound) to \(range.upperBound).")
            }
            return Int(number)
        }
    }

    private static func execute(_ name: String, params: Parameters, reader: any ChatSourceReader,
                                parts: [UUID: Set<ChatSourcePart>], facts: ChatKnowledgeFacts?) async throws -> AgentToolOutput {
        let sources = try await reader.listSources().filter { parts[$0.id] != nil }.sorted { $0.id.uuidString < $1.id.uuidString }
        if name == "list_sources" {
            let lines = sources.map { source in
                ChatSourceToolText.renderedSource(source, readable: readable(source, parts: parts[source.id] ?? []))
            }
            let header = "sources (id | title | date | duration | folder | tags | readable parts):"
            return lineOutput(header: header, items: page(lines, params: params), total: lines.count,
                              offset: params.offset) { $0 }
        }
        let existing = Set(sources.map(\.id))
        if name == "search" {
            let query = try params.string("query")
            let searchable = existing.filter { parts[$0]?.contains(.transcript) == true }
            let hits = searchable.isEmpty ? [] : try await reader.search(query: query, meetingIDs: searchable, limit: 100)
            let ranked = Array(hits.filter { searchable.contains($0.meetingID) }.prefix(100))
            let named = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
            // Facts belong to the query, not to a page of passages, so only the first page carries them.
            let compiled = params.offset > 0 ? nil : try await facts?.found(query: query)
            let result = lineOutput(header: "search results (best first):", items: page(ranked, params: params), total: ranked.count,
                                    offset: params.offset, appendix: { compiled?.lines(shown: $0, spoken: searchable) ?? [] }) {
                ChatSourceToolText.renderedPassages($0, sources: named)
            }
            let metrics = result.metrics.merging([.searchResultLimit: 100, .searchWindowFull: ranked.count >= 100 ? 1 : 0]) { _, new in new }
            return AgentToolOutput(content: result.content, summary: result.summary, metrics: metrics)
        }
        let id = try params.uuid("meetingID")
        guard existing.contains(id) else { throw Invalid("Unknown or out-of-scope meetingID; list_sources gives the ones you may read.") }
        guard let requiredPart = part(for: name), parts[id]?.contains(requiredPart) == true else {
            throw Invalid("This source part is not allowed for this meeting; list_sources shows its readable parts.")
        }
        switch name {
        case "read_transcript":
            let result = try await reader.readTranscript(meetingID: id, offset: params.offset, limit: params.limit)
            let passages = Array(result.passages.prefix(params.limit).filter { $0.meetingID == id })
            let textOffset = try Parameters.integer(params.values["textOffset"], fallback: 0, range: 0...1_000_000)
            return try ChatTranscriptToolPage.output(ChatTranscriptPage(passages: passages, total: result.total),
                                                      offset: params.offset, textOffset: textOffset)
        case "read_summary":
            return try textPage(await reader.readSummary(meetingID: id), params: params)
        default:
            let attachments = try await reader.listAttachments(meetingID: id)
            guard params.values["attachmentID"] != nil else {
                let lines = attachments.map {
                    var rendered = ChatSourceToolText.renderedField($0.name)
                    rendered.text = "- \($0.id.uuidString) | " + rendered.text
                    return rendered
                }
                return lineOutput(header: "attachments (id | name):", items: page(lines, params: params),
                                  total: lines.count, offset: params.offset) { $0 }
            }
            let attachmentID = try params.uuid("attachmentID")
            guard attachments.contains(where: { $0.id == attachmentID }) else { throw Invalid("Unknown attachmentID; omit it to list the attachments.") }
            return try textPage(await reader.readAttachment(meetingID: id, attachmentID: attachmentID), params: params)
        }
    }

    /// Parts the model can actually read for a source: allowed by scope and present.
    private static func readable(_ source: ChatSource, parts: Set<ChatSourcePart>) -> [ChatSourcePart] {
        ChatSourcePart.allCases.filter { part in
            guard parts.contains(part) else { return false }
            switch part {
            case .transcript: return true
            case .summary: return source.hasSummary
            case .attachments: return source.hasAttachments
            case .knowledge: return false
            }
        }
    }

    private static func page<Item>(_ items: [Item], params: Parameters) -> [Item] {
        Array(items.dropFirst(params.offset).prefix(params.limit))
    }

    static let maxOutputBytes = 18_000

    /// Renders as many items as fit `maxOutputBytes` (at least one), then the `page:` line.
    /// `appendix` follows that line and is written for the items that stayed.
    private static func lineOutput<Item>(header: String, items: [Item], total: Int, offset: Int, unit: String = "items",
                                         appendix: ([ChatSourceToolText.Rendered]) -> [ChatSourceToolText.Rendered] = { _ in [] },
                                         render: ([Item]) -> [ChatSourceToolText.Rendered]) -> AgentToolOutput {
        var count = items.count
        var body = render(items), extra = appendix(body)
        func content() -> String {
            let footer = ChatSourceToolText.pageLine(offset: offset, count: count, total: total, unit: unit)
            return ([header] + body.map(\.text) + [footer] + extra.map(\.text)).joined(separator: "\n")
        }
        while count > 1, content().utf8.count > maxOutputBytes {
            count -= 1
            body = render(Array(items.prefix(count)))
            extra = appendix(body)
        }
        let text = content()
        let metrics: [AgentDiagnostic.Metric: Int] = [
            .omittedScalars: (body + extra).reduce(0) { $0 + $1.omittedScalars },
            .omittedItems: body.reduce(0) { $0 + $1.omittedItems },
            .returnedItems: count, .deferredItems: max(0, total - offset - count), .hasMore: offset + count < total ? 1 : 0
        ]
        return AgentToolOutput(content: text, summary: "Read \(count) items", metrics: metrics)
    }

    private static func textPage(_ text: String?, params: Parameters) throws -> AgentToolOutput {
        guard let text else { throw Invalid("No text available for this source; list_sources shows the readable parts.") }
        let page = try AgentTextPage(text, offset: params.offset, maxBytes: maxOutputBytes - 200)
        let pageLine = ChatSourceToolText.pageLine(offset: params.offset, count: page.returnedScalars, total: page.totalScalars,
                                                   unit: "characters")
        return AgentToolOutput(content: page.text + "\n" + pageLine, summary: "Read \(page.returnedScalars) characters",
                               metrics: page.metrics)
    }
}
