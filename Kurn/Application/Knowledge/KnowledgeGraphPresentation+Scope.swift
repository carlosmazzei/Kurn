import Foundation
import KurnCore
import KurnKnowledge

/// What a Graph Explorer covers, said above the drawing (K4.3): the entity it is centred on and which of the
/// reader's selected meetings the relationships shown come from. The graph never reads beyond that selection,
/// so a reader who sees "2 of 3 meetings" knows it is not the whole library.
extension KnowledgeGraphPresentation {
    struct ScopeHeader: Equatable {
        /// "Around Example Billing Portal".
        let title: String
        /// "From 2 of 3 meetings: Kickoff, Weekly sync".
        let detail: String
        /// The meeting titles the shown relationships come from, sorted; all of them, for VoiceOver.
        let meetings: [String]
    }

    /// The most meeting titles named in the detail line before "N more".
    static let namedMeetings = 3

    static func scope(_ scene: Scene, pages: [KnowledgeWikiPage], meetingTitles: [UUID: String]) -> ScopeHeader {
        let centre = scene.node(scene.rootID)?.name ?? copy("unnamed")
        let meetingOfFact = Dictionary(pages.flatMap { $0.sections.flatMap(\.entries) }.map { ($0.fact.id, $0.fact.source.meetingID) },
                                       uniquingKeysWith: { first, _ in first })
        let shownFacts = scene.edges.flatMap { $0.factIDs.isEmpty ? [$0.factID] : $0.factIDs }
        let shownMeetings = Set(shownFacts.compactMap { meetingOfFact[$0] }).filter { meetingTitles[$0] != nil }
        let titles = shownMeetings.compactMap { meetingTitles[$0] }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let selected = count("knowledge.count.meeting", meetingTitles.count)
        let detail: String
        if titles.isEmpty {
            detail = String(format: copy("scope.none"), selected)
        } else {
            var named = Array(titles.prefix(namedMeetings))
            if titles.count > namedMeetings { named.append(String(format: copy("scope.more"), titles.count - namedMeetings)) }
            detail = String(format: copy("scope.meetings"), titles.count, selected, named.joined(separator: ", "))
        }
        return ScopeHeader(title: String(format: copy("scope.centre"), centre), detail: detail, meetings: titles)
    }

    /// "1 meeting" / "3 meetings", with the project's `.one`/`.other` key pairs.
    static func count(_ stem: String, _ value: Int) -> String {
        String(format: NSLocalizedString("\(stem).\(value == 1 ? "one" : "other")", comment: "Item count"), value)
    }
}
