import KurnCore
import SwiftUI

/// The communities of the reader's pages (K7.5), computed on read — offline, nothing stored, no provider.
/// A community is a way into the graph's neighbourhood, never evidence; the note under the list says so.
struct KnowledgeCommunitiesView: View {
    let overview: KnowledgeCommunityPresentation.Overview

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(header(overview))
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                VStack(spacing: 0) {
                    ForEach(Array(overview.rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            Divider().overlay(Theme.separator).padding(.leading, 58).accessibilityHidden(true)
                        }
                        KnowledgeLinkCard(route: KnowledgeBrowserRoute.community(row.memberHash)) {
                            HStack(spacing: 12) {
                                KnowledgeIconWell(systemImage: "circle.hexagongrid")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: row.title).font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                                    Text(verbatim: subtitle(row))
                                        .font(Theme.caption).foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("knowledge.browser.community")
                    }
                }
                .knowledgeGroup()
                Text(KnowledgeBrowserCopy.text("communities_note"))
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
        }
        .accessibilityIdentifier("knowledge.browser.communities.list")
    }

    /// "N communities over M linked entities", then how many entities are in none, then whether it settled.
    private func header(_ overview: KnowledgeCommunityPresentation.Overview) -> String {
        var text = String(format: KnowledgeBrowserCopy.text("communities_summary"), overview.rows.count, overview.linkedCount)
        if overview.isolatedCount > 0 {
            text += String(format: KnowledgeBrowserCopy.text("communities_isolated"), overview.isolatedCount)
        }
        if !overview.converged { text += "\n" + KnowledgeBrowserCopy.text("communities_unsettled") }
        return text
    }

    private func subtitle(_ row: KnowledgeCommunityPresentation.Overview.Row) -> String {
        knowledgeCountText("knowledge.count.member", row.memberCount) + " · "
            + knowledgeCountText("knowledge.count.claim", row.claimCount)
    }
}

/// One community: its generated overview when still current, its members and the claims stated between them,
/// with a toolbar link into the graph centred on its leading entity (K4: communities are the graph's entry point).
struct KnowledgeCommunityPageView: View {
    let detail: KnowledgeCommunityPresentation.Detail
    let meetingTitles: [UUID: String]

    /// The claims list is an orientation aid; a large community shows the first part only.
    private static let claimLimit = 50

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                overviewSection
                membersSection
                claimsSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 96)
        }
        .background(Theme.readingBackground.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: KnowledgeBrowserRoute.graph(detail.graphEntityID)) {
                    Label(KnowledgeGraphPresentation.copy("title"), systemImage: "point.3.connected.trianglepath.dotted")
                }
                .accessibilityIdentifier("knowledge.browser.community.graph")
            }
        }
    }

    /// The still-current generated overview, exactly as the entity page renders a narrative; absent means absent,
    /// there is no placeholder for a community without one.
    @ViewBuilder
    private var overviewSection: some View {
        if let overview = detail.overview {
            KnowledgeSectionLabel(KnowledgeBrowserCopy.text("community_overview")).padding(.top, 4)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(overview.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(verbatim: paragraph.text).font(Theme.body)
                    let cited = KnowledgeCommunityPresentation.entries(citedBy: paragraph, in: detail)
                    DisclosureGroup(String(format: KnowledgeBrowserCopy.text("narrative_sources"), cited.count)) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(cited, id: \.fact.id) { KnowledgeClaimReadView(entry: $0) }
                        }
                        .padding(.top, 6)
                    }
                    .font(Theme.footnote)
                    .tint(Theme.textSecondary)
                    .accessibilityIdentifier("knowledge.browser.narrative.sources")
                }
                Label(NSLocalizedString("knowledge.entity.provenance", comment: "AI provenance"), systemImage: "sparkles")
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
            }
            .accessibilityIdentifier("knowledge.browser.community.overview")
        }
    }

    @ViewBuilder
    private var membersSection: some View {
        KnowledgeSectionLabel(KnowledgeBrowserCopy.text("community_members")).padding(.top, 4)
        VStack(spacing: 0) {
            ForEach(Array(detail.members.enumerated()), id: \.element.id) { index, member in
                if index > 0 { Divider().overlay(Theme.separator).padding(.leading, 58).accessibilityHidden(true) }
                KnowledgeLinkCard(route: KnowledgeBrowserRoute.entity(member.id)) {
                    HStack(spacing: 12) {
                        KnowledgeIconWell(systemImage: "book")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: member.name).font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                            Text(verbatim: subtitle(member)).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                        }
                        if member.isLeader {
                            KnowledgeChipLabel(title: KnowledgeBrowserCopy.text("community_leader"), systemImage: "star.fill")
                        }
                    }
                }
                .accessibilityIdentifier("knowledge.browser.community.member")
            }
        }
        .knowledgeGroup()
    }

    /// "<kind> · N claims inside"; the kind is absent only when the member appears in no page of its own.
    private func subtitle(_ member: KnowledgeCommunityPresentation.Detail.Member) -> String {
        let inside = knowledgeCountText("knowledge.count.claim_inside", member.claimsInside)
        guard let kind = member.kind else { return inside }
        return NSLocalizedString("knowledge.entity_kind." + kind.rawValue, comment: "Entity kind") + " · " + inside
    }

    @ViewBuilder
    private var claimsSection: some View {
        if !detail.claims.isEmpty {
            KnowledgeSectionLabel(KnowledgeBrowserCopy.text("community_claims")).padding(.top, 4)
            let shown = detail.claims.prefix(Self.claimLimit)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.fact.id) { index, entry in
                    if index > 0 { Divider().overlay(Theme.separator).padding(.leading, 14).accessibilityHidden(true) }
                    KnowledgeClaimReadView(entry: entry)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                }
            }
            .knowledgeGroup()
            let rest = detail.claims.count - shown.count
            if rest > 0 {
                Text(String(format: KnowledgeBrowserCopy.text("community_more_claims"), rest))
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
    }
}
