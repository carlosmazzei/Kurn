import KurnCore
import SwiftUI

/// The Graph Explorer (K4.3): a neighbourhood drawn on a `Canvas`, with one
/// button per node laid over it for touch and VoiceOver, and a list of the
/// same claims as the alternative; as it is (relationships), on a day
/// (evolution), between two days (compare) or by context (lanes). What it shows comes from
/// `KnowledgeGraphQueryService`; words and links from `KnowledgeGraphPresentation`.
struct KnowledgeGraphView: View {
    let read: KnowledgeBrowserRead
    let service: KnowledgeGraphQueryService
    let entityID: UUID
    /// Opens the reader's meeting picker; nil where the selection is fixed (a meeting's own Knowledge tab).
    var onChooseSources: (() -> Void)?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// Root, selection, filters and view; the service keeps it while the
    /// reader reloads, so a page opened from here comes back to the same graph.
    @State private var exploration: KnowledgeGraphPresentation.Exploration

    init(read: KnowledgeBrowserRead, entityID: UUID, service: KnowledgeGraphQueryService, onChooseSources: (() -> Void)? = nil) {
        self.read = read
        self.service = service
        self.entityID = entityID
        self.onChooseSources = onChooseSources
        _exploration = State(initialValue: service.exploration(from: entityID))
    }

    private var isList: Bool { exploration.showsList ?? voiceOver }
    private var selected: UUID { exploration.selected }

    var body: some View {
        let laidOut = service.laidOut(exploration, from: entityID, in: read)
        Group {
            if let laidOut {
                let days = KnowledgeGraphPresentation.days(exploration, pages: read.pages, entityID: entityID, now: Date())
                let states = KnowledgeGraphPresentation.states(exploration, graph: laidOut.graph, pages: read.pages, days: days)
                let scene = KnowledgeGraphPresentation.scene(laidOut.graph, layout: laidOut.layout, pages: read.pages, states: states,
                                                             folding: exploration.mode == .relationships,
                                                             meetingTitles: read.meetingTitles)
                let laned = exploration.mode == .lanes
                    ? KnowledgeGraphPresentation.laned(scene, pages: read.pages, contexts: read.meetingContexts) : scene
                let suggestions = KnowledgeGraphPresentation.offersSuggestions(exploration)
                    ? KnowledgeGraphPresentation.suggestions(pages: read.pages, touching: Set(laned.nodes.map(\.id)), now: Date()) : .none
                content(KnowledgeGraphPresentation.drawing(laned, using: suggestions), suggestions: suggestions, days: days)
            } else {
                KnowledgeBrowserUnavailable()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { filterMenu }
        }
        .onChange(of: exploration) { _, exploration in service.remember(exploration, from: entityID) }
        .accessibilityIdentifier("knowledge.graph")
    }

    private func content(_ scene: KnowledgeGraphPresentation.Scene, suggestions: KnowledgeGraphPresentation.Suggestions,
                         days: KnowledgeGraphPresentation.Days) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                scopeCard(KnowledgeGraphPresentation.scope(scene, pages: read.pages, meetingTitles: read.meetingTitles))
                modeCard(days: days)
                if let legend = KnowledgeGraphPresentation.legend(exploration.mode) { footnote(legend) }
                Picker(KnowledgeGraphPresentation.copy("view"), selection: Binding(get: { isList }, set: { exploration.showsList = $0 })) {
                    Text(KnowledgeGraphPresentation.copy("view.graph")).tag(false)
                    Text(KnowledgeGraphPresentation.copy("view.list")).tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.top, 4)
                .accessibilityIdentifier("knowledge.graph.view")
                if !isList {
                    KnowledgeGraphCanvas(scene: scene, selected: selected,
                                         expandable: Set(scene.nodes.filter(exploration.canExpand).map(\.id)),
                                         expanded: exploration.expanded,
                                         onSelect: { exploration.selected = $0 }, onExpand: { exploration.expand($0) })
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 520)
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    footnote(KnowledgeGraphPresentation.copy("zoom_hint"))
                }
                summary(scene)
                suggestionsCard(suggestions)
                if isList {
                    ForEach(KnowledgeGraphPresentation.listSections(scene)) { item in
                        nodeCard(item.node, edges: item.edges, derived: scene.derived(touching: item.node.id))
                    }
                } else if let node = scene.node(selected) ?? scene.node(scene.rootID) {
                    nodeCard(node, edges: scene.edges(touching: node.id), derived: scene.derived(touching: node.id))
                }
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 24)
        }
        .knowledgeReadingSurface()
    }

    /// Which entity the graph is centred on and which selected meetings its relationships come from, with the
    /// way to change that selection: the graph never reads beyond it.
    private func scopeCard(_ header: KnowledgeGraphPresentation.ScopeHeader) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: header.title).font(Theme.headline).foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("knowledge.graph.scope")
            footnote(header.detail)
            if let onChooseSources {
                KnowledgeChipButton(title: KnowledgeBrowserCopy.text("choose_sources"), systemImage: "list.bullet",
                                    action: onChooseSources)
                    .padding(.top, 4)
                    .accessibilityIdentifier("knowledge.graph.chooseSources")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .knowledgeCard()
    }

    /// The mode, and the days the evolution and compare modes read.
    private func modeCard(days: KnowledgeGraphPresentation.Days) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(KnowledgeGraphPresentation.copy("mode"), selection: $exploration.mode) {
                ForEach(KnowledgeGraphPresentation.GraphMode.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("knowledge.graph.mode")
            switch exploration.mode {
            case .relationships, .lanes:
                EmptyView()
            case .evolution:
                Divider().overlay(Theme.separator).accessibilityHidden(true)
                DatePicker(KnowledgeGraphPresentation.copy("on"),
                           selection: Binding(get: { days.day }, set: { exploration.day = $0 }), displayedComponents: .date)
                    .accessibilityIdentifier("knowledge.graph.day")
                knownThenToggle
            case .compare:
                Divider().overlay(Theme.separator).accessibilityHidden(true)
                DatePicker(KnowledgeComparePresentation.copy("from"),
                           selection: Binding(get: { days.from }, set: { exploration.from = $0 }), displayedComponents: .date)
                    .accessibilityIdentifier("knowledge.graph.from")
                DatePicker(KnowledgeComparePresentation.copy("to"),
                           selection: Binding(get: { days.to }, set: { exploration.to = $0 }), displayedComponents: .date)
                    .accessibilityIdentifier("knowledge.graph.to")
                knownThenToggle
            }
        }
        .font(Theme.subheadline)
        .knowledgeCard()
    }

    private var knownThenToggle: some View {
        Toggle(KnowledgeComparePresentation.copy("as_known_then"), isOn: $exploration.asKnownThen)
            .accessibilityIdentifier("knowledge.graph.asKnownThen")
    }

    private func footnote(_ text: String) -> some View {
        Text(text).font(Theme.footnote).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func summary(_ scene: KnowledgeGraphPresentation.Scene) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            footnote(scene.summary)
            footnote(String(format: KnowledgeGraphPresentation.copy("footer_counts"), scene.nodes.count, scene.edges.count))
            if scene.isTruncated { footnote(KnowledgeGraphPresentation.copy("truncated")) }
            if scene.nodes.contains(where: \.hasMore) { footnote(KnowledgeGraphPresentation.copy("has_more_footer")) }
            ForEach(Array(scene.cycles.enumerated()), id: \.offset) { _, names in
                footnote(String(format: KnowledgeGraphPresentation.copy("cycle"), names.joined(separator: ", ")))
                    .accessibilityIdentifier("knowledge.graph.cycle")
            }
        }
    }

    private func nodeCard(_ node: KnowledgeGraphPresentation.Node, edges: [KnowledgeGraphPresentation.Edge],
                          derived: [KnowledgeGraphPresentation.Derived]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                KnowledgeIconWell(systemImage: node.isRoot ? "scope" : "circle.hexagongrid")
                Text(verbatim: node.name).font(Theme.headline).foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("knowledge.graph.selected")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { nodeActions(node) }
                VStack(alignment: .leading, spacing: 8) { nodeActions(node) }
            }
            ForEach(edges) { edge in
                Divider().overlay(Theme.separator).accessibilityHidden(true)
                edgeRow(edge)
            }
            ForEach(derived) { relation in
                Divider().overlay(Theme.separator).accessibilityHidden(true)
                derivedRow(relation)
            }
            if node.hasMore {
                Text(KnowledgeGraphPresentation.copy("has_more")).font(Theme.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .knowledgeCard()
    }

    /// Open the page, centre the graph here, and show or hide the node's own relationships in place.
    @ViewBuilder
    private func nodeActions(_ node: KnowledgeGraphPresentation.Node) -> some View {
        NavigationLink(value: KnowledgeBrowserRoute.entity(node.id)) {
            KnowledgeChipLabel(title: KnowledgeGraphPresentation.copy("open_page"), systemImage: "doc.text")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("knowledge.graph.openPage")
        if !node.isRoot {
            KnowledgeChipButton(title: KnowledgeGraphPresentation.copy("recentre"), systemImage: "scope") {
                exploration.recentre(on: node.id)
            }
            .accessibilityIdentifier("knowledge.graph.recentre")
        }
        if exploration.canExpand(node) {
            KnowledgeChipButton(title: KnowledgeGraphPresentation.copy("expand"), systemImage: "plus.circle") {
                exploration.expand(node.id)
            }
            .accessibilityIdentifier("knowledge.graph.expand")
        } else if exploration.expanded.contains(node.id) {
            KnowledgeChipButton(title: KnowledgeGraphPresentation.copy("collapse"), systemImage: "minus.circle") {
                exploration.collapse(node.id)
            }
            .accessibilityIdentifier("knowledge.graph.collapse")
        }
    }

    /// What the stated claims suggest, only while inferred relationships are asked for.
    @ViewBuilder
    private func suggestionsCard(_ suggestions: KnowledgeGraphPresentation.Suggestions) -> some View {
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                KnowledgeSectionLabel(KnowledgeGraphPresentation.copy("suggestions.title"))
                footnote(KnowledgeGraphPresentation.copy("suggestions.footer"))
                if suggestions.isTruncated { footnote(KnowledgeGraphPresentation.copy("suggestions.truncated")) }
                ForEach(suggestions.items) { suggestion in
                    Divider().overlay(Theme.separator).accessibilityHidden(true)
                    suggestionRow(suggestion)
                }
            }
            .knowledgeCard()
            .accessibilityIdentifier("knowledge.graph.suggestions")
        }
    }

    @ViewBuilder
    private func suggestionRow(_ suggestion: KnowledgeGraphPresentation.Suggestion) -> some View {
        let content = VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: suggestion.text).font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
            Text(verbatim: suggestion.detail).font(Theme.caption2Emphasized).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if let route = suggestion.evidence {
            NavigationLink(value: route) {
                HStack(spacing: 12) {
                    content
                    KnowledgeChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("knowledge.graph.suggestion")
        } else {
            content.accessibilityIdentifier("knowledge.graph.suggestion")
        }
    }

    /// A derived relation beside the stated claims, marked inferred in words like its dotted line.
    @ViewBuilder
    private func derivedRow(_ relation: KnowledgeGraphPresentation.Derived) -> some View {
        let content = VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: relation.text).font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
            Text(verbatim: KnowledgeGraphPresentation.derivedNote(relation)).font(Theme.caption2Emphasized)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if let route = relation.evidence {
            NavigationLink(value: route) {
                HStack(spacing: 12) {
                    content
                    KnowledgeChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("knowledge.graph.derived")
        } else {
            content.accessibilityIdentifier("knowledge.graph.derived")
        }
    }

    @ViewBuilder
    private func edgeRow(_ edge: KnowledgeGraphPresentation.Edge) -> some View {
        let notes = KnowledgeGraphPresentation.notes(edge)
        let content = VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: edge.text).font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
            if !notes.isEmpty {
                Text(verbatim: notes.joined(separator: " · ")).font(Theme.caption2Emphasized).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if !edge.corroboration.isEmpty {
            // A folded relationship: one passage per meeting that said it, so every claim stays reachable.
            VStack(alignment: .leading, spacing: 8) {
                content.accessibilityIdentifier("knowledge.graph.claim")
                ForEach(edge.corroboration) { source in
                    if let route = source.evidence {
                        NavigationLink(value: route) {
                            HStack(spacing: 8) {
                                Text(verbatim: source.meeting).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                KnowledgeChevron()
                            }
                            .padding(.leading, 12)
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("knowledge.graph.corroboration")
                    }
                }
            }
        } else if let route = edge.evidence {
            NavigationLink(value: route) {
                HStack(spacing: 12) {
                    content
                    KnowledgeChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("knowledge.graph.claim")
        } else {
            content.accessibilityIdentifier("knowledge.graph.claim")
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker(KnowledgeGraphPresentation.copy("depth"), selection: $exploration.options.depth) {
                Text(KnowledgeGraphPresentation.copy("depth.one")).tag(1)
                Text(KnowledgeGraphPresentation.copy("depth.two")).tag(2)
            }
            Toggle(KnowledgeGraphPresentation.copy("show_tentative"), isOn: $exploration.options.includesTentative)
            Toggle(KnowledgeGraphPresentation.copy("show_negated"), isOn: $exploration.options.includesNegated)
            Toggle(KnowledgeGraphPresentation.copy("show_inferred"), isOn: $exploration.options.includesInferred)
        } label: {
            Label(KnowledgeGraphPresentation.copy("filter"), systemImage: "line.3.horizontal.decrease.circle")
        }
        .accessibilityIdentifier("knowledge.graph.filter")
    }
}
