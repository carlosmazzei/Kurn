import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge

/// Where the chat reads canonical knowledge from (K5.1, CLAUDE.md "Knowledge Engine decisions",
/// ADR-007): the same authorized, evidence-checked read the Knowledge reader shows, never a second
/// store. Production reads through `KnowledgeCompilationCoordinator`.
struct ChatKnowledgeSource: Sendable {
    /// A fresh read of exactly these meetings, with one cited passage when asked for.
    let read: @Sendable (Set<UUID>, KnowledgeEvidenceSelection?) async throws -> KnowledgeBrowserRead
    /// The same read narrowed to one entity's claims (K8.2), for `get_entity`; its page equals the full read's.
    let readEntity: @Sendable (Set<UUID>, UUID) async throws -> KnowledgeBrowserRead
    /// The same read with the transcript turns every claim cites, for the facts the search shows.
    let readQuoted: @Sendable (Set<UUID>) async throws -> KnowledgeBrowserRead
    /// The host's live authorization: feature flag, source controls, policies, classifications.
    let authorization: @MainActor @Sendable (Set<UUID>) -> KnowledgeSourceAuthorization
    /// Whether the person agreed to send knowledge to this remote provider to answer: its
    /// on-request grant in the cloud-consent ledger. A policy alone never stands in for consent.
    let remoteConsent: @MainActor @Sendable (AIProvider) -> Bool
    /// A fresh, content-free coverage read of exactly these meetings (`get_coverage`).
    let coverage: @Sendable (Set<UUID>) async throws -> KnowledgeCoverageRead
    /// The stored-page reads a library past `ChatKnowledgeGate.meetingLimit` meetings answers from (K8.4); nil when the
    /// source offers none.
    let library: ChatKnowledgeLibrary?

    @MainActor
    init(coordinator: KnowledgeCompilationCoordinator) {
        library = ChatKnowledgeLibrary(coordinator: KnowledgeLibraryCoordinator(compilation: coordinator))
        read = { meetings, selection in try await coordinator.readKnowledgeBrowser(meetingIDs: meetings, selection: selection) }
        readEntity = { meetings, entity in try await coordinator.readKnowledgeBrowser(meetingIDs: meetings, entityID: entity) }
        readQuoted = { try await coordinator.readKnowledgeBrowser(meetingIDs: $0, quotingTurns: true) }
        authorization = { coordinator.browserReadAuthorization(meetingIDs: $0) }
        remoteConsent = { coordinator.allowsRemoteAnswers(with: $0) }
        coverage = { try await coordinator.readKnowledgeCoverage(meetingIDs: $0) }
    }

    init(read: @escaping @Sendable (Set<UUID>, KnowledgeEvidenceSelection?) async throws -> KnowledgeBrowserRead,
         authorization: @escaping @MainActor @Sendable (Set<UUID>) -> KnowledgeSourceAuthorization,
         remoteConsent: @escaping @MainActor @Sendable (AIProvider) -> Bool,
         coverage: @escaping @Sendable (Set<UUID>) async throws -> KnowledgeCoverageRead = { _ in
             throw KnowledgeWikiStoreError.scopeDenied
         },
         readEntity: (@Sendable (Set<UUID>, UUID) async throws -> KnowledgeBrowserRead)? = nil,
         readQuoted: (@Sendable (Set<UUID>) async throws -> KnowledgeBrowserRead)? = nil,
         library: ChatKnowledgeLibrary? = nil) {
        self.library = library
        self.read = read
        self.readQuoted = readQuoted ?? { try await read($0, nil) }
        self.readEntity = readEntity ?? { meetings, _ in try await read(meetings, nil) }
        self.authorization = authorization
        self.remoteConsent = remoteConsent
        self.coverage = coverage
    }
}

/// How a run reaches compiled knowledge: with the transcript search (`ChatKnowledgeFacts`), through its own tools when no
/// transcript may be read, or through a large library's stored pages (K8.4).
enum ChatKnowledgeAccess: Sendable {
    case none, search, tools, library

    /// Whether knowledge has tools of its own, which the policy and the brief describe.
    var usesTools: Bool { self == .tools || self == .library }
}

/// Whether a chat run may read knowledge at all. Sending knowledge to the model that answers is
/// `answerSynthesis`: the same default-deny policy evaluation as every other knowledge operation
/// (ADR-008), checked before the tools are offered and again on every call after a fresh read.
enum ChatKnowledgeGate {
    /// The reader's own bound on one scoped read.
    static let meetingLimit = KnowledgeSourceSet.maximumMeetings

    /// The meetings the run may read knowledge from, or nil when it may not read any: the feature
    /// is off, no meeting is allowed by the controls, more than `meetingLimit` are selected, or the
    /// policy and the person's consent do not authorize answering with this provider.
    @MainActor
    static func meetings(_ ids: Set<UUID>, source: ChatKnowledgeSource, provider: AIProvider,
                         classifications: [KnowledgeClassification] = [], limit: Int = meetingLimit) -> Set<UUID>? {
        let auth = source.authorization(ids)
        let allowed = auth.meetingIDs.intersection(ids)
        guard auth.featureEnabled, !allowed.isEmpty, allowed.count <= limit,
              decision(auth, provider: provider, consent: source.remoteConsent(provider), classifications: classifications).isAllowed else {
            return nil
        }
        return allowed
    }

    static func decision(_ auth: KnowledgeSourceAuthorization, provider: AIProvider, consent: Bool,
                         classifications: [KnowledgeClassification]) -> KnowledgePolicyDecision {
        let destination: KnowledgeDestination = provider.kind == .appleOnDevice ? .onDevice : .remote(providerID: provider.id)
        let request = KnowledgeProcessingRequest(operation: .answerSynthesis, destination: destination,
            sourceClassifications: auth.sourceClassifications + classifications, userConsentedToRemote: consent)
        return KnowledgePolicyEvaluator.evaluate(request, under: auth.policies, featureEnabled: auth.featureEnabled)
    }
}

/// The tools of one run run in parallel, so the per-entity cache sits behind a lock.
final class SearchIndexCache: @unchecked Sendable {
    private let lock = NSLock()
    private var cache = KnowledgeSearchEntityCache()

    func index(pages: [KnowledgeWikiPage], meetingIDs: Set<UUID>) throws -> KnowledgeSearchIndex {
        lock.lock()
        defer { lock.unlock() }
        return try cache.index(pages: pages, meetingIDs: meetingIDs).index
    }
}

/// Read-only knowledge tools (K5.1): search, an entity's page, a timeline, one cited passage and
/// the structure tools of `ChatKnowledgeTools+Structure`, plus `get_coverage`
/// (`ChatKnowledgeTools+Coverage`).
/// Each call re-authorizes, reads afresh and re-checks the policy against the read's own source
/// classifications before anything reaches the model. Results are compact text
/// (`ChatKnowledgeToolText`) ending with a `page:` line and a `revision:` line.
enum ChatKnowledgeTools {
    static let names = ["search_knowledge", "get_entity", "get_timeline", "get_evidence", "resolve_entity", "get_graph",
                        "compare_state", "list_open_actions", "list_contexts", "get_context", "get_coverage",
                        "trace_influence", "get_wiki_page", "get_context_pack", "search_communities", "get_community"]
    /// The ranked window search pages, the index's own maximum.
    static let searchWindow = 100

    /// `now` is the moment open actions are judged at.
    static func make(source: ChatKnowledgeSource, meetings: Set<UUID>, provider: AIProvider,
                     now: @escaping @Sendable () -> Date = { Date() }) -> [AgentTool] {
        // One run's searches share the documents of entities whose claims did not change between calls (K8.2).
        let searchCache = SearchIndexCache()
        return names.map { name in
            AgentTool(spec: spec(name), scheduling: .parallelRead) { arguments in
                do {
                    let params = try Parameters(arguments, name: name)
                    if name == "get_coverage" {
                        return try await coverage(params, source: source, meetings: meetings, provider: provider)
                    }
                    let entity: UUID? = try narrowedEntity(name, params: params)
                    let read = try await authorizedRead(source: source, meetings: meetings, provider: provider,
                                                        selection: params.selection, entity: entity)
                    return try execute(name, params: params, read: read, now: now(), searchCache: searchCache)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    let message = (error as? Invalid)?.errorDescription ?? "Knowledge is unavailable for these sources."
                    return AgentToolOutput(content: "Knowledge tool error: \(message)",
                                           summary: "Knowledge unavailable or invalid arguments", isError: true)
                }
            }
        }
    }

    /// Authorization before the read and again with the read's own classifications after it, so a
    /// context reclassified since the run started is never sent.
    static func authorize(_ meetings: Set<UUID>, source: ChatKnowledgeSource, provider: AIProvider,
                          classifications: [KnowledgeClassification] = []) async throws {
        guard await ChatKnowledgeGate.meetings(meetings, source: source, provider: provider,
                                               classifications: classifications) == meetings else {
            throw Invalid("Knowledge is not authorized for these sources.")
        }
    }

    /// The tools that answer wholly from one entity's page take the entity-narrowed read (K8.2): `get_entity`,
    /// `compare_state` and `trace_influence` (whose argument is required). `get_timeline`, `list_open_actions`
    /// and `get_context_pack` keep the full read even when `entityID` is given: the timeline's lifecycle
    /// anomalies are judged against the other entities' claims, the action list scans other entities'
    /// pages for the ones linked to the entity, and the pack shows the claims between its neighbours,
    /// which its own page does not carry.
    private static func narrowedEntity(_ name: String, params: Parameters) throws -> UUID? {
        switch name {
        case "get_entity", "compare_state", "trace_influence":
            return try params.uuid("entityID")
        default:
            return nil
        }
    }

    /// The entity-narrowed read when one entity is asked for (K8.2); any failure of it falls back to the full read, which
    /// answers as before (an unknown entity is then "Unknown entityID", not a generic error).
    private static func fetch(source: ChatKnowledgeSource, meetings: Set<UUID>, selection: KnowledgeEvidenceSelection?,
                             entity: UUID?, quoted: Bool) async throws -> KnowledgeBrowserRead {
        if quoted { return try await source.readQuoted(meetings) }
        if let entity {
            do { return try await source.readEntity(meetings, entity) } catch is CancellationError { throw CancellationError() } catch {}
        }
        return try await source.read(meetings, selection)
    }

    static func authorizedRead(source: ChatKnowledgeSource, meetings: Set<UUID>, provider: AIProvider,
                                       selection: KnowledgeEvidenceSelection? = nil, entity: UUID? = nil,
                                       quoted: Bool = false) async throws -> KnowledgeBrowserRead {
        try await authorize(meetings, source: source, provider: provider)
        let read = try await fetch(source: source, meetings: meetings, selection: selection, entity: entity, quoted: quoted)
        try Task.checkCancellation()
        guard read.meetingIDs == meetings else { throw Invalid("Knowledge is not authorized for these sources.") }
        try await authorize(meetings, source: source, provider: provider, classifications: read.sourceClassifications)
        return read
    }

    /// The pages restricted to an `as_of` day and the line saying what that left out; nil without `as_of`.
    private static func asOfScope(_ params: Parameters, pages: [KnowledgeWikiPage])
        throws -> (restriction: KnowledgeObservedTime.Restriction, note: String)? {
        guard let asOf = try params.asOf() else { return nil }
        let restriction = KnowledgeObservedTime.restricting(pages, saidBefore: asOf.before)
        return (restriction, "\n" + ChatKnowledgeToolText.asOfNote(day: asOf.day, restriction))
    }

    private static func execute(_ name: String, params: Parameters, read: KnowledgeBrowserRead, now: Date,
                                searchCache: SearchIndexCache) throws -> AgentToolOutput {
        switch name {
        case "search_knowledge":
            let query = try params.string("query", limit: KnowledgeSearchIndex.queryLimit)
            // Pages a ranked top-`searchWindow` window, like the transcript search; a full window
            // says so instead of passing its size off as the number of matches.
            let scoped = try asOfScope(params, pages: read.pages)
            let focus = try params.optionalUUID("focusEntityID")
            if let focus, !read.pages.contains(where: { $0.entity.id == focus }) { throw Invalid("Unknown focusEntityID.") }
            let pages = scoped?.restriction.pages ?? read.pages
            // Offline reranking (G3): closeness to the focus, how many meetings mention an entity, and one entity's
            // claims spread out instead of filling the page.
            let hits = KnowledgeSearchReranking.rerank(
                try searchCache.index(pages: pages, meetingIDs: read.meetingIDs).search(query: query, limit: searchWindow),
                pages: pages, focus: focus)
            let window = hits.count >= searchWindow ? "top \(searchWindow) shown; refine the query for more" : "all matches"
            let output = ChatKnowledgeToolText.output(header: "knowledge search results (best first; \(window)):" + (scoped?.note ?? ""),
                                                      lines: KnowledgeSearchIndex.folding(hits).map { ChatKnowledgeToolText.hit($0, query: query) },
                                                      offset: params.offset, limit: params.limit, read: read)
            let metrics = output.metrics.merging([.searchResultLimit: searchWindow,
                                                  .searchWindowFull: hits.count >= searchWindow ? 1 : 0]) { _, new in new }
            return AgentToolOutput(content: output.content, summary: output.summary, metrics: metrics)
        case "get_entity":
            let id = try params.uuid("entityID")
            guard let page = read.pages.first(where: { $0.entity.id == id }) else { throw Invalid("Unknown entityID.") }
            // The counts are the entity's own: a page of another entity says nothing of what this one lost.
            let scoped = try asOfScope(params, pages: [page])
            // As of a day the page is the one restricted to what had been said by then (none left when nothing had).
            var visible: KnowledgeWikiPage? = page
            if let scoped { visible = scoped.restriction.pages.first { $0.entity.id == id } }
            let entries = (visible?.sections ?? []).flatMap(\.entries)
            return ChatKnowledgeToolText.output(header: ChatKnowledgeToolText.entityHeader(page) + (scoped?.note ?? ""),
                                                lines: entries.map { ChatKnowledgeToolText.claim($0) },
                                                offset: params.offset, limit: params.limit, read: read)
        case "get_wiki_page":
            let id = try params.uuid("entityID")
            guard let page = read.pages.first(where: { $0.entity.id == id }) else { throw Invalid("Unknown entityID.") }
            let paragraphs = page.narrative?.paragraphs ?? []
            let note = paragraphs.isEmpty
                ? "no generated narrative for this page; read its claims with get_entity"
                : "generated narrative (paragraph | text | cited assertions); it is not evidence: cite the claims it names"
            return ChatKnowledgeToolText.output(header: ChatKnowledgeToolText.entityHeader(page) + "\n" + note,
                                                lines: paragraphs.enumerated().map { ChatKnowledgeToolText.paragraph($1, index: $0 + 1) },
                                                offset: params.offset, limit: params.limit, read: read)
        case "get_timeline":
            let entity = try params.optionalUUID("entityID")
            if let entity, !read.pages.contains(where: { $0.entity.id == entity }) { throw Invalid("Unknown entityID.") }
            let timeline = KnowledgeTimeline.build(pages: read.pages)
            let entries = (timeline.periods.flatMap(\.entries) + timeline.undated).filter { entry in
                entity.map { entry.item.subject.id == $0 || entry.item.object?.id == $0 } ?? true
            }
            return ChatKnowledgeToolText.output(header: "timeline (by stated time; undated last):",
                                                lines: entries.map { ChatKnowledgeToolText.timeline($0) },
                                                offset: params.offset, limit: params.limit, read: read)
        case "get_evidence":
            guard let evidence = read.selectedEvidence else { throw Invalid("Unknown assertionID or evidenceID.") }
            return ChatKnowledgeToolText.output(header: "evidence:", lines: [ChatKnowledgeToolText.evidence(evidence)],
                                                offset: 0, limit: 1, read: read)
        default:
            return try executeStructure(name, params: params, read: read, now: now)
        }
    }

    private static func spec(_ name: String) -> AgentToolSpec {
        var properties: [String: JSONValue] = [
            "offset": .object(["type": .string("integer"), "minimum": .number(0)]),
            "limit": .object(["type": .string("integer"), "minimum": .number(1),
                              "maximum": .number(Double(name == "get_context_pack" ? contextPackLimit : 20))])
        ]
        var required: [JSONValue] = []
        let uuid: JSONValue = .object(["type": .string("string"), "format": .string("uuid")])
        let description: String
        switch name {
        case "search_knowledge":
            properties["query"] = .object(["type": .string("string"), "minLength": .number(1),
                                           "maxLength": .number(Double(KnowledgeSearchIndex.queryLimit)),
                                           "description": .string(ChatSourceTools.queryDescription)])
            properties["as_of"] = asOfProperty
            properties["focusEntityID"] = .object([
                "type": .string("string"), "format": .string("uuid"),
                "description": .string("Optional entity the question is about (the one a context pack or page was read for): "
                    + "results near it in the graph come first."),
            ])
            required = [.string("query")]
            description = "Search the canonical knowledge (entities, aliases, evidence-backed claims) of the selected meetings. "
                + "Results are ranked offline: closeness to focusEntityID when given, entities mentioned in more meetings first "
                + "among equals, and one entity's claims spread out so others are not crowded off the page."
        case "get_entity":
            properties["entityID"] = uuid
            properties["as_of"] = asOfProperty
            required = [.string("entityID")]
            description = "Read one entity's page: its attributed claims with modality, polarity, stated dates and evidence IDs."
        case "get_wiki_page":
            properties["entityID"] = uuid
            required = [.string("entityID")]
            description = "Read one entity's generated narrative, when its page has one: plain-text paragraphs, each with the "
                + "assertion IDs it summarizes. The narrative is not evidence; check and cite those claims (get_entity, get_evidence)."
        case "get_timeline":
            properties["entityID"] = uuid
            description = "Read claims ordered by their stated (valid) time, optionally only those about one entity."
        case "get_evidence":
            properties = ["assertionID": uuid, "evidenceID": uuid]
            required = [.string("assertionID"), .string("evidenceID")]
            description = "Read the transcript passage one claim cites: meeting, speaker, time and verbatim quote, and what was said in "
                + "full when the quote is only part of it. The quotes other tools show are such parts: a reason or a condition "
                + "said beside one appears only here or in the transcript."
        case "get_coverage":
            properties["meetingID"] = uuid
            description = "Read how much of each selected recording the latest knowledge compilation examined, "
                + "optionally for one meeting: segment counts and a state, never content. Use it before saying "
                + "something was not discussed: an uncompiled or partly examined recording may still hold it."
        default:
            let schema = structureSchema(name)
            properties.merge(schema.properties) { _, new in new }
            required = schema.required.map { .string($0) }
            description = schema.description
        }
        return AgentToolSpec(name: name, description: description + """
             Results are plain text and end with a "page:" line (pass its next offset to continue) and a \
            "revision:" line. Claims are what was said, by whom and how (reported, proposed, negated); \
            never present a proposed or negated claim as a fact. Cite the meeting and [m:ss] of the evidence.
            """,
            inputSchema: .object(["type": .string("object"), "properties": .object(properties),
                                  "required": .array(required), "additionalProperties": .bool(false)]))
    }

    /// `as_of` (K7.1): a calendar day; only claims said in meetings held by its end (UTC) are read.
    private static let asOfProperty: JSONValue = .object([
        "type": .string("string"),
        "description": .string("Calendar day yyyy-MM-dd. Read only claims said in meetings held by the end of that day (UTC), "
            + "as they were then: later claims, claims whose meeting date is unknown and generated narratives are left out and "
            + "counted. It is when a claim was said, not when it is stated to hold or when it was compiled. Names, aliases and "
            + "merged identities are today's: the day limits the claims, not the names used to find them.")
    ])

    struct Invalid: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    struct Parameters {
        let values: [String: JSONValue]
        let offset: Int
        let limit: Int
        let selection: KnowledgeEvidenceSelection?

        init(_ arguments: JSONValue, name: String) throws {
            guard case .object(let values) = arguments else { throw Invalid("Expected an object.") }
            let permitted: Set<String> = switch name {
            case "search_knowledge": ["query", "as_of", "focusEntityID", "offset", "limit"]
            case "get_entity": ["entityID", "as_of", "offset", "limit"]
            case "get_timeline", "get_wiki_page": ["entityID", "offset", "limit"]
            case "get_evidence": ["assertionID", "evidenceID"]
            case "get_coverage": ["meetingID", "offset", "limit"]
            default: ChatKnowledgeTools.structureArguments[name] ?? []
            }
            guard Set(values.keys).isSubset(of: permitted) else {
                throw Invalid(ChatSourceToolText.unknownArguments(values, allowed: permitted))
            }
            self.values = values
            offset = try Self.integer(values["offset"], fallback: 0, range: 0...100_000)
            // The context pack answers several sections in one call, so its page is larger than the others'.
            let isPack = name == "get_context_pack"
            limit = try Self.integer(values["limit"], fallback: isPack ? ChatKnowledgeTools.contextPackDefaultLimit : 10,
                                     range: 1...(isPack ? ChatKnowledgeTools.contextPackLimit : 20))
            if name == "get_evidence" {
                let assertion = try Self.uuid(values["assertionID"], key: "assertionID")
                let evidence = try Self.uuid(values["evidenceID"], key: "evidenceID")
                selection = KnowledgeEvidenceSelection(assertionID: assertion, evidenceID: evidence)
            } else {
                selection = nil
            }
        }

        func string(_ key: String, limit: Int) throws -> String {
            guard case .string(let value) = values[key], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  value.count <= limit else { throw Invalid("Invalid \(key).") }
            return value
        }

        func uuid(_ key: String) throws -> UUID { try Self.uuid(values[key], key: key) }

        /// The optional `as_of` day and the exclusive instant it ends at: midnight starting the next UTC day.
        func asOf() throws -> (day: String, before: Date)? {
            guard let value = values["as_of"] else { return nil }
            guard case .string(let text) = value, let day = KnowledgeTemporalValue(text: text, precision: .day),
                  let before = KnowledgeObservedTime.dayEnd(day) else { throw Invalid("Invalid as_of; expected yyyy-MM-dd.") }
            return (day.text, before)
        }

        func optionalUUID(_ key: String) throws -> UUID? {
            values[key] == nil ? nil : try uuid(key)
        }

        static func uuid(_ value: JSONValue?, key: String) throws -> UUID {
            guard case .string(let text) = value, let id = UUID(uuidString: text) else { throw Invalid("Invalid \(key).") }
            return id
        }

        static func integer(_ value: JSONValue?, fallback: Int, range: ClosedRange<Int>) throws -> Int {
            guard let value else { return fallback }
            guard case .number(let number) = value, number.isFinite, number.rounded() == number,
                  number >= Double(range.lowerBound), number <= Double(range.upperBound) else {
                throw Invalid("Invalid offset or limit.")
            }
            return Int(number)
        }
    }
}
