import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge

/// Compact, canonical text for the knowledge tools (K5.1), in the form of `ChatSourceToolText`:
/// one line per item, IDs the model passes back, vocabulary raw values rather than localized
/// words, and every name and quote collapsed to one clipped line. Each result ends with a `page:`
/// line and a `revision:` line (ADR-007), never a JSON envelope.
enum ChatKnowledgeToolText {
    typealias Rendered = ChatSourceToolText.Rendered

    static func output(header: String, lines: [Rendered], offset: Int, limit: Int,
                       read: KnowledgeBrowserRead) -> AgentToolOutput {
        output(header: header, lines: lines, offset: offset, limit: limit, scope: (read.revision, read.meetingIDs.count),
               meetingsWithKnowledge: read.meetingsWithKnowledge)
    }

    /// `scope` is the revision the read was taken at and how many meetings it covered.
    static func output(header: String, lines: [Rendered], offset: Int, limit: Int,
                       scope: (revision: Int, meetings: Int), meetingsWithKnowledge: Int? = nil,
                       footer footerOverride: String? = nil) -> AgentToolOutput {
        let page = Array(lines.dropFirst(offset).prefix(limit))
        var count = page.count
        var footer = "revision: \(scope.revision); meetings: \(scope.meetings)"
        if let compiled = meetingsWithKnowledge { footer += "; with knowledge: \(compiled)" }
        if let footerOverride { footer = footerOverride }
        func content() -> String {
            let pageLine = ChatSourceToolText.pageLine(offset: offset, count: count, total: lines.count)
            return ([header] + page.prefix(count).map(\.text) + [pageLine, footer]).joined(separator: "\n")
        }
        while count > 1, content().utf8.count > ChatSourceTools.maxOutputBytes { count -= 1 }
        let shown = page.prefix(count)
        let metrics: [AgentDiagnostic.Metric: Int] = [
            .omittedScalars: shown.reduce(0) { $0 + $1.omittedScalars },
            .returnedItems: count, .deferredItems: max(0, lines.count - offset - count),
            .hasMore: offset + count < lines.count ? 1 : 0
        ]
        return AgentToolOutput(content: content(), summary: "Read \(count) knowledge items", metrics: metrics)
    }

    /// What an `as_of` read kept and left out, so a missing claim is never mistaken for one never said.
    static func asOfNote(day: String, _ restriction: KnowledgeObservedTime.Restriction) -> String {
        "as of \(day) (by meeting date): \(restriction.shown) claims shown; left out: \(restriction.hiddenLater) said later, "
            + "\(restriction.hiddenUnplaced) with no known meeting date; generated narratives omitted"
    }

    static func hit(_ document: KnowledgeSearchDocument, query: String) -> Rendered {
        let title = ChatSourceToolText.renderedField(document.title, limit: 200)
        let snippet = ChatSourceToolText.renderedField(document.snippet(query: query), limit: 300)
        var line = "- \(document.kind.rawValue) | entity \(document.entityID.uuidString) | \(title.text) | \(snippet.text)"
        if let assertion = document.assertionID { line += " | assertion \(assertion.uuidString)" }
        if let evidence = document.evidenceID { line += " | evidence \(evidence.uuidString)" }
        return Rendered(text: line, omittedScalars: title.omittedScalars + snippet.omittedScalars)
    }

    /// A result whose statement other meetings also made (G5) names each other claim and passage, so they stay citable.
    static func hit(_ hit: KnowledgeSearchHit, query: String) -> Rendered {
        let line = self.hit(hit.document, query: query)
        guard !hit.also.isEmpty else { return line }
        let meetings = hit.meetingIDs.count
        let also = hit.also.map { document in
            (document.assertionID.map { "assertion \($0.uuidString)" } ?? "")
                + (document.evidenceID.map { " evidence \($0.uuidString)" } ?? "")
        }
        return Rendered(text: line.text + " | stated in \(meetings) meeting\(meetings == 1 ? "" : "s"), also " + also.joined(separator: "; "),
                        omittedScalars: line.omittedScalars)
    }

    static func entityHeader(_ page: KnowledgeWikiPage) -> String {
        var line = "entity \(page.entity.id.uuidString) | \(ChatSourceToolText.field(page.entity.name, limit: 200))"
            + " | kind: \(page.entity.kind.rawValue)"
        if !page.entity.aliases.isEmpty {
            line += " | aliases: " + page.entity.aliases.prefix(10).map { ChatSourceToolText.field($0, limit: 100) }.joined(separator: ", ")
        }
        return line + "\nclaims (assertion | claim | qualifiers | meeting | first evidence):"
    }

    static func paragraph(_ paragraph: KnowledgeWikiNarrative.Paragraph, index: Int) -> Rendered {
        let text = ChatSourceToolText.renderedField(paragraph.text, limit: 2_000)
        let cites = paragraph.assertionIDs.map(\.uuidString).joined(separator: ", ")
        return Rendered(text: "- \(index) | \(text.text) | \(cites)", omittedScalars: text.omittedScalars)
    }

    static func claim(_ entry: KnowledgeWikiPage.Entry) -> Rendered {
        let text = ChatSourceToolText.renderedField(claimText(entry), limit: 400)
        var line = "- \(entry.fact.id.uuidString) | \(text.text) | \(qualifiers(entry.fact.qualifiers))"
            + " | meeting \(entry.fact.source.meetingID.uuidString)"
        if let said = entry.fact.source.observedAt { line += " | said \(ChatSourceToolText.date(said))" }
        var omitted = text.omittedScalars
        if let evidence = entry.fact.source.evidence.first {
            let quote = ChatSourceToolText.renderedField(evidence.quote, limit: 300)
            let speaker = ChatSourceToolText.field(evidence.attributedSpeaker, limit: 100)
            line += " | evidence \(evidence.id.uuidString) \(timestamp(evidence.startMs)) \(speaker): \"\(quote.text)\""
            omitted += quote.omittedScalars
        }
        return Rendered(text: line, omittedScalars: omitted)
    }

    static func timeline(_ entry: KnowledgeTimeline.Entry) -> Rendered {
        let text = ChatSourceToolText.renderedField(claimText(entry.item), limit: 400)
        var line = "- \(entry.stated?.text ?? "undated") | \(text.text) | \(qualifiers(entry.item.fact.qualifiers))"
            + " | assertion \(entry.factID.uuidString) | recorded \(ChatSourceToolText.date(entry.recordedAt))"
        if let said = entry.observedAt { line += " | said \(ChatSourceToolText.date(said))" }
        if entry.isTentative { line += " | tentative" }
        if !entry.lifecycleAnomalies.isEmpty {
            line += " | anomalies: " + entry.lifecycleAnomalies.map(\.rawValue).joined(separator: ", ")
        }
        return Rendered(text: line, omittedScalars: text.omittedScalars)
    }

    static func evidence(_ read: KnowledgeEvidenceRead) -> Rendered {
        let title = ChatSourceToolText.renderedField(read.meetingTitle, limit: 200)
        let quote = ChatSourceToolText.renderedField(read.evidence.quote, limit: 2000)
        let speaker = ChatSourceToolText.field(read.evidence.attributedSpeaker, limit: 100)
        let claim = ChatSourceToolText.renderedField(claimText(read.entry), limit: 400)
        let line = "meeting \(read.entry.fact.source.meetingID.uuidString) | \(title.text)"
            + " | assertion \(read.entry.fact.id.uuidString) | \(claim.text) | \(qualifiers(read.entry.fact.qualifiers))"
            + "\n\(timestamp(read.evidence.startMs))–\(timestamp(read.evidence.endMs)) \(speaker): \"\(quote.text)\""
        let whole = wholeTurns(read)
        return Rendered(text: ([line] + whole.map(\.text)).joined(separator: "\n"),
                        omittedScalars: title.omittedScalars + claim.omittedScalars + quote.omittedScalars
                            + whole.reduce(0) { $0 + $1.omittedScalars })
    }

    /// The cited segments as they were said, when the quote is only part of them: a claim quotes the words it rests on
    /// ("fifty-seven thousand"), and a model that sees no more reports that nobody said why.
    private static func wholeTurns(_ read: KnowledgeEvidenceRead) -> [Rendered] {
        let cited = Set(read.evidence.segmentIDs)
        let segments = read.segments.filter { cited.contains($0.id.uuidString.lowercased()) }
        let said = segments.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
        guard !segments.isEmpty, said != read.evidence.quote.trimmingCharacters(in: .whitespacesAndNewlines) else { return [] }
        return [Rendered(text: "said in full:")] + segments.map { segment in
            let speaker = ChatSourceToolText.field(segment.speakerLabel, limit: 100)
            let text = ChatSourceToolText.renderedField(segment.text, limit: 2000)
            return Rendered(text: "\(ChatSourceToolText.timestamp(segment.startTime)) \(speaker): \(text.text)",
                            omittedScalars: text.omittedScalars)
        }
    }

    /// Subject, predicate and object (or value) in the claim's stated direction, `NOT` first when
    /// the claim was explicitly negated.
    static func claimText(_ entry: KnowledgeWikiPage.Entry) -> String {
        let object = entry.object?.name ?? entry.fact.value.map(valueText) ?? ""
        let claim = [entry.subject.name, entry.fact.predicate.rawValue, object].filter { !$0.isEmpty }.joined(separator: " ")
        return entry.fact.qualifiers.polarity == .negative ? "NOT " + claim : claim
    }

    static func valueText(_ value: KnowledgeTypedValue) -> String {
        switch value {
        case let .string(text): text
        case let .number(number, unit): MeetingKnowledgeClaimPresentation.numberText(number, locale: Locale(identifier: "en_US_POSIX"))
            + (unit.map { " " + $0 } ?? "")
        case let .boolean(flag): flag ? "true" : "false"
        case let .date(date): date.text
        case let .enumeration(text): text
        }
    }

    static func qualifiers(_ qualifiers: KnowledgeWikiSnapshot.Qualifiers) -> String {
        var parts = ["modality: \(qualifiers.modality.rawValue)", "kind: \(qualifiers.claimKind.rawValue)",
                     "review: \(qualifiers.review.rawValue)"]
        if let from = qualifiers.validFrom { parts.append("valid from: \(from.text)") }
        if let to = qualifiers.validTo { parts.append("valid to: \(to.text)") }
        return parts.joined(separator: "; ")
    }

    /// Recording-relative, in the transcript's `[m:ss]` form.
    static func timestamp(_ milliseconds: Int) -> String {
        ChatSourceToolText.timestamp(Double(milliseconds) / 1000)
    }
}
