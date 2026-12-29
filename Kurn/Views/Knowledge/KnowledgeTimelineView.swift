import KurnCore
import KurnKnowledge
import SwiftUI

/// The scoped timeline (K3.3): claims placed by the date they state, with the
/// meeting each was said in beside it and undated claims kept apart. Built from
/// the same authorized read as the rest of the reader; no store access here.
struct KnowledgeTimelineView: View {
    let read: KnowledgeBrowserRead
    @State private var filter = KnowledgeTimeline.Filter()
    @State private var asOfMeeting: UUID?
    /// One block per context the claims were said in, instead of one list (K3.3).
    @State private var groupsByContext = false

    private var meetings: [KnowledgeComparePresentation.MeetingChoice] {
        KnowledgeComparePresentation.meetingChoices(pages: read.pages, titles: read.meetingTitles)
    }

    private var restricted: (pages: [KnowledgeWikiPage], note: String?) {
        let asOf = meetings.first { $0.id == asOfMeeting }.flatMap { KnowledgeTimelinePresentation.asOf(meeting: $0) }
        return KnowledgeTimelinePresentation.restrict(pages: read.pages, asOf: asOf)
    }

    private var timeline: KnowledgeTimeline { KnowledgeTimeline.build(pages: restricted.pages, filter: filter) }

    var body: some View {
        let timeline = timeline
        Group {
            if timeline.isEmpty {
                ContentUnavailableView {
                    Label(KnowledgeTimelinePresentation.text("empty"), systemImage: "calendar")
                } description: {
                    if !filter.isDefault { Text(KnowledgeTimelinePresentation.text("empty_filtered")) } else if asOfMeeting != nil {
                        Text(KnowledgeTimelinePresentation.text("empty_as_of"))
                    }
                } actions: {
                    if !filter.isDefault {
                        ActionChip(title: KnowledgeTimelinePresentation.text("reset"), systemImage: "arrow.uturn.backward") {
                            filter = KnowledgeTimeline.Filter()
                        }
                        .accessibilityIdentifier("knowledge.timeline.reset")
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        if let note = restricted.note {
                            Text(note)
                                .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("knowledge.timeline.asOf.note")
                        }
                        Text(KnowledgeTimelinePresentation.text("footer"))
                            .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if groupsByContext {
                            ForEach(KnowledgeTimelinePresentation.grouped(timeline, contexts: read.meetingContexts)) { group in
                                contextHeader(group.lane)
                                months(group.months, undated: group.undated)
                            }
                        } else {
                            months(timeline.periods.map { .init(month: $0.month, entries: $0.entries) }, undated: timeline.undated)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.l).padding(.bottom, Theme.Spacing.xxl)
                }
                .accessibilityIdentifier("knowledge.timeline")
            }
        }
        .kurnPageBackground()
        .toolbar {
            if !meetings.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { asOfMenu }
            }
            ToolbarItem(placement: .topBarTrailing) { filterMenu }
        }
    }

    private func months(_ months: [KnowledgeTimelinePresentation.ContextMonth], undated: [KnowledgeTimeline.Entry]) -> some View {
        Group {
            ForEach(months, id: \.month.text) { period in
                SectionLabel(KnowledgeTimelinePresentation.monthTitle(period.month)).padding(.top, Theme.Spacing.s)
                entries(period.entries)
            }
            if !undated.isEmpty {
                SectionLabel(KnowledgeTimelinePresentation.text("undated")).padding(.top, Theme.Spacing.s)
                    .accessibilityIdentifier("knowledge.timeline.undated")
                entries(undated)
                Text(KnowledgeTimelinePresentation.text("undated_footer"))
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A context's name, with its kind beneath when the name is its own: the group is named in words, never by
    /// position alone.
    private func contextHeader(_ lane: KnowledgeGraphPresentation.Lane) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(verbatim: lane.title).font(Theme.headline).foregroundStyle(Theme.textPrimary)
            if let detail = lane.detail {
                Text(verbatim: detail).font(Theme.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.top, Theme.Spacing.l)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("knowledge.timeline.context")
    }

    /// The "as said by" menu: one meeting's day ends the window; what a later meeting said is hidden,
    /// and a claim with no known meeting date is left out too.
    private var asOfMenu: some View {
        Menu {
            Button {
                asOfMeeting = nil
            } label: {
                if asOfMeeting == nil {
                    Label(KnowledgeTimelinePresentation.text("as_of.all"), systemImage: "checkmark")
                } else {
                    Text(KnowledgeTimelinePresentation.text("as_of.all"))
                }
            }
            ForEach(meetings) { meeting in
                Button {
                    asOfMeeting = meeting.id
                } label: {
                    if asOfMeeting == meeting.id {
                        Label(KnowledgeComparePresentation.menuTitle(meeting), systemImage: "checkmark")
                    } else {
                        Text(KnowledgeComparePresentation.menuTitle(meeting))
                    }
                }
                .accessibilityIdentifier("knowledge.timeline.asOf.meeting")
            }
        } label: {
            Label(KnowledgeTimelinePresentation.text("as_of"), systemImage: "calendar.badge.clock")
        }
        .accessibilityIdentifier("knowledge.timeline.asOf")
    }

    private var filterMenu: some View {
        Menu {
            Section {
                ForEach(KnowledgeTimeline.EntryKind.allCases, id: \.self) { kind in
                    Toggle(KnowledgeTimelinePresentation.kindName(kind), isOn: Binding(
                        get: { filter.shows(kind) }, set: { filter = filter.showing(kind, $0) }))
                }
            }
            Section {
                Toggle(KnowledgeTimelinePresentation.text("include_tentative"), isOn: $filter.includesTentative)
                Toggle(KnowledgeTimelinePresentation.text("include_negated"), isOn: $filter.includesNegated)
            }
            if KnowledgeTimelinePresentation.grouped(timeline, contexts: read.meetingContexts).count > 1 {
                Section {
                    Toggle(KnowledgeTimelinePresentation.text("group_by_context"), isOn: $groupsByContext)
                }
            }
            if !filter.isDefault {
                Button(KnowledgeTimelinePresentation.text("reset")) { filter = KnowledgeTimeline.Filter() }
            }
        } label: {
            Label(KnowledgeTimelinePresentation.text("filter"),
                  systemImage: filter.isDefault ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityIdentifier("knowledge.timeline.filter")
    }

    private func entries(_ entries: [KnowledgeTimeline.Entry]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ForEach(Array(entries.enumerated()), id: \.element.factID) { index, entry in
                if index > 0 { RowSeparator() }
                row(entry)
            }
        }
        .kurnCard()
    }

    @ViewBuilder
    private func row(_ entry: KnowledgeTimeline.Entry) -> some View {
        let row = KnowledgeTimelinePresentation.row(entry, meetingTitles: read.meetingTitles)
        let proposed = entry.item.fact.qualifiers.modality == .proposed || entry.item.fact.qualifiers.modality == .hypothetical
        let content = HStack(alignment: .top, spacing: Theme.Spacing.m) {
            // An ink dot — hollow for a proposed fact — on the timeline's line.
            VStack(spacing: 0) {
                Circle()
                    .strokeBorder(Theme.ink, lineWidth: proposed ? 1.5 : 0)
                    .background(proposed ? Color.clear : Theme.ink, in: Circle())
                    .frame(width: 9, height: 9)
                    // static-policy:allow design-spacing - level with the first line of text
                    .padding(.top, 5)
                Rectangle().fill(Theme.decorationTertiary).frame(width: 1).frame(maxHeight: .infinity)
            }
            .frame(width: 9)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(verbatim: row.claim).font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
                Text(verbatim: [entry.item.subject.name, row.stated].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.caption).foregroundStyle(Theme.textPrimary)
                Text(verbatim: row.source).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                if !row.badges.isEmpty {
                    Text(verbatim: row.badges.joined(separator: " · ")).font(Theme.caption2Emphasized).foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if let route = row.evidence {
            NavigationLink(value: route) {
                HStack(spacing: Theme.Spacing.m) {
                    content
                    DisclosureChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("knowledge.timeline.entry")
        } else {
            content.accessibilityIdentifier("knowledge.timeline.entry")
        }
    }
}
