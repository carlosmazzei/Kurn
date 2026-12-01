import KurnCore
import SwiftUI

/// An entity's state at the end of two days, side by side (K3.4). Built from
/// the same authorized read as the page it opens from; the comparison itself is
/// `KnowledgeComparePresentation` and KurnCore's `KnowledgeStateComparison`.
struct KnowledgeCompareView: View {
    let page: KnowledgeWikiPage
    let pages: [KnowledgeWikiPage]
    let meetings: [KnowledgeComparePresentation.MeetingChoice]
    @State private var earlier: Date
    @State private var later = Date()
    @State private var basis = KnowledgeComparePresentation.Basis.recordedNow

    init(page: KnowledgeWikiPage, pages: [KnowledgeWikiPage], meetingTitles: [UUID: String] = [:], now: Date = Date()) {
        self.page = page
        self.pages = pages
        meetings = KnowledgeComparePresentation.meetingChoices(pages: pages, titles: meetingTitles)
        _earlier = State(initialValue: KnowledgeComparePresentation.defaultEarlierDate(page: page, now: now))
        _later = State(initialValue: now)
    }

    var body: some View {
        let comparison = KnowledgeComparePresentation.compare(entityID: page.entity.id, from: earlier, to: later,
                                                              basis: basis, pages: pages)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    dayRow("from", selection: $earlier)
                    Divider().overlay(Theme.separator).accessibilityHidden(true)
                    dayRow("to", selection: $later)
                    Divider().overlay(Theme.separator).accessibilityHidden(true)
                    Picker(KnowledgeComparePresentation.copy("basis"), selection: $basis) {
                        ForEach(KnowledgeComparePresentation.Basis.allCases, id: \.self) { basis in
                            Text(KnowledgeComparePresentation.copy("basis." + basis.rawValue)).tag(basis)
                        }
                    }
                    .accessibilityIdentifier("knowledge.compare.basis")
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .font(Theme.subheadline)
                .knowledgeGroup()
                Text(KnowledgeComparePresentation.copy("basis." + basis.rawValue + ".footer"))
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let comparison {
                    let sections = KnowledgeComparePresentation.sections(comparison, pages: pages)
                    if sections.isEmpty {
                        Text(KnowledgeComparePresentation.copy("empty"))
                            .font(Theme.subheadline).foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity).padding(.top, 16)
                            .accessibilityIdentifier("knowledge.compare.empty")
                    }
                    ForEach(sections, id: \.kind) { section in
                        KnowledgeSectionLabel(section.title).padding(.top, 4)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(section.rows.enumerated()), id: \.offset) { index, row in
                                if index > 0 { Divider().overlay(Theme.separator).padding(.leading, 14).accessibilityHidden(true) }
                                KnowledgeChangeRow(row: row, identifier: "knowledge.compare.change")
                                    .padding(.horizontal, 14).padding(.vertical, 10)
                            }
                        }
                        .knowledgeGroup()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 24)
        }
        .knowledgeReadingSurface()
        .accessibilityIdentifier("knowledge.compare")
    }

    /// A day picker with, when meetings are known, a menu that sets it to the day one of them was held.
    private func dayRow(_ key: String, selection: Binding<Date>) -> some View {
        HStack {
            DatePicker(KnowledgeComparePresentation.copy(key), selection: selection, displayedComponents: .date)
                .accessibilityIdentifier("knowledge.compare." + key)
            if !meetings.isEmpty {
                Menu {
                    ForEach(meetings) { meeting in
                        Button(meeting.title.isEmpty ? meeting.date.formatted(date: .abbreviated, time: .omitted) : meeting.title) {
                            selection.wrappedValue = meeting.date
                        }
                    }
                } label: {
                    Image(systemName: "calendar.badge.clock")
                }
                .accessibilityLabel(KnowledgeComparePresentation.copy("use_meeting"))
                .accessibilityIdentifier("knowledge.compare." + key + ".meeting")
            }
        }
    }
}
