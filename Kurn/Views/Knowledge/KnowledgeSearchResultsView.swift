import KurnCore
import KurnKnowledge
import SwiftUI

struct KnowledgeSearchResultsView: View {
    let query: String
    let state: KnowledgeSearchState
    let scopeCount: Int

    var body: some View {
        switch state {
        case .idle, .loading:
            ProgressView(NSLocalizedString("detail.knowledge.loading", comment: "Loading"))
                .accessibilityIdentifier("knowledge.search.loading")
        case .limited:
            ContentUnavailableView(KnowledgeBrowserCopy.text("search_limit_title"), systemImage: "magnifyingglass",
                description: Text(KnowledgeBrowserCopy.text("search_limit_detail")))
        case .unavailable:
            KnowledgeBrowserUnavailable()
        case let .loaded(hits):
            if hits.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Spacing.group) {
                        SectionLabel(String(format: KnowledgeBrowserCopy.text("scope"), scopeCount))
                        ForEach([KnowledgeSearchDocument.Kind.page, .alias, .assertion], id: \.self) { kind in
                            // The same statement from several meetings is one result (G5); its page lists every claim.
                            let group = KnowledgeSearchIndex.folding(hits.filter { $0.kind == kind })
                            if !group.isEmpty {
                                SectionLabel(sectionTitle(kind)).padding(.top, Theme.Spacing.s)
                                VStack(spacing: 0) {
                                    ForEach(Array(group.enumerated()), id: \.element.document.id) { index, hit in
                                        if index > 0 { RowSeparator(inset: .icon) }
                                        resultRow(hit)
                                    }
                                }
                                .kurnGroup()
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.m).padding(.bottom, Theme.Spacing.xxl)
                }
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier("knowledge.search.results")
            }
        }
    }

    private func sectionTitle(_ kind: KnowledgeSearchDocument.Kind) -> String {
        switch kind {
        case .page: KnowledgeBrowserCopy.text("pages")
        case .alias: NSLocalizedString("knowledge.search.aliases", comment: "Alias matches")
        case .assertion: NSLocalizedString("knowledge.entity.facts", comment: "Fact matches")
        }
    }

    private func resultRow(_ hit: KnowledgeSearchHit) -> some View {
        let document = hit.document
        return LinkRow(route: route(document)) {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                IconWell(systemImage: document.assertionID == nil ? "book" : "text.quote")
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(verbatim: document.title).font(Theme.headline).foregroundStyle(Theme.textPrimary)
                    Text(KnowledgeBrowserCopy.text("search_" + document.kind.rawValue))
                        .font(Theme.caption2Emphasized).foregroundStyle(Theme.textSecondary)
                    Text(verbatim: document.snippet(query: query))
                        .font(Theme.subheadline).foregroundStyle(Theme.textSecondary).lineLimit(3)
                    if let note = KnowledgeGraphPresentation.corroborationNote(hit) {
                        Text(verbatim: note).font(Theme.caption2Emphasized).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        .accessibilityIdentifier("knowledge.search.result.\(document.kind.rawValue)")
    }

    private func route(_ document: KnowledgeSearchDocument) -> KnowledgeBrowserRoute {
        if let assertion = document.assertionID, let evidence = document.evidenceID {
            return .evidence(assertionID: assertion, evidenceID: evidence)
        }
        return .entity(document.entityID)
    }
}
