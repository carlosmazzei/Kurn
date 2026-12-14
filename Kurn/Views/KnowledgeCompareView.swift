import KurnCore
import KurnKnowledge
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
    @State private var mode = KnowledgeComparePresentation.Axis.days
    /// The stated day asked about in `recordings` mode, which compares what was recorded by `earlier` and by `later`.
    @State private var statedDay: Date

    init(page: KnowledgeWikiPage, pages: [KnowledgeWikiPage], meetingTitles: [UUID: String] = [:], now: Date = Date()) {
        self.page = page
        self.pages = pages
        meetings = KnowledgeComparePresentation.meetingChoices(pages: pages, titles: meetingTitles)
        _earlier = State(initialValue: KnowledgeComparePresentation.defaultEarlierDate(page: page, now: now))
        _later = State(initialValue: now)
        _statedDay = State(initialValue: now)
    }

    var body: some View {
        let comparison = mode == .days
            ? KnowledgeComparePresentation.compare(entityID: page.entity.id, from: earlier, to: later,
                                                   basis: basis, pages: pages)
            : KnowledgeComparePresentation.compareRecordings(entityID: page.entity.id, on: statedDay, knownBy: earlier,
                                                             and: later, pages: pages)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker(KnowledgeComparePresentation.copy("mode"), selection: $mode) {
                    ForEach(KnowledgeComparePresentation.Axis.allCases, id: \.self) { mode in
                        Text(KnowledgeComparePresentation.copy("mode." + mode.rawValue)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("knowledge.compare.mode")
                VStack(alignment: .leading, spacing: 10) {
                    if mode == .recordings {
                        DatePicker(KnowledgeComparePresentation.copy("stated_day"), selection: $statedDay, displayedComponents: .date)
                            .accessibilityIdentifier("knowledge.compare.stated_day")
                        Divider().overlay(Theme.separator).accessibilityHidden(true)
                    }
                    dayRow(mode == .days ? "from" : "recorded_from", selection: $earlier)
                    Divider().overlay(Theme.separator).accessibilityHidden(true)
                    dayRow(mode == .days ? "to" : "recorded_to", selection: $later)
                    if mode == .days {
                        Divider().overlay(Theme.separator).accessibilityHidden(true)
                        Picker(KnowledgeComparePresentation.copy("basis"), selection: $basis) {
                            ForEach(KnowledgeComparePresentation.Basis.allCases, id: \.self) { basis in
                                Text(KnowledgeComparePresentation.copy("basis." + basis.rawValue)).tag(basis)
                            }
                        }
                        .accessibilityIdentifier("knowledge.compare.basis")
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .font(Theme.subheadline)
                .knowledgeGroup()
                Text(KnowledgeComparePresentation.copy(mode == .days ? "basis." + basis.rawValue + ".footer" : "mode.recordings.footer"))
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let comparison {
                    let sections = KnowledgeComparePresentation.sections(comparison, pages: pages)
                    if sections.isEmpty {
                        Text(KnowledgeComparePresentation.copy(mode == .days ? "empty" : "empty_recordings"))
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
                        Button(KnowledgeComparePresentation.menuTitle(meeting)) {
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
