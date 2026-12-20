import KurnCore
import KurnKnowledge
import SwiftUI

/// The wiki of the whole library (K8.5): every entity from the newest meetings, listed a page at a time from the stored
/// pages, each opened on its own. Reads only; it needs no provider and works offline.
struct KnowledgeWholeLibraryView: View {
    let meetingIDs: Set<UUID>
    let meetingTitles: [UUID: String]
    /// How many of the allowed meetings were left out by the library bound; 0 when none.
    let omittedMeetings: Int
    var onChooseSources: (() -> Void)?
    var onDone: (() -> Void)?

    @Environment(KnowledgeCompilationCoordinator.self) private var coordinator
    @Environment(AppSettings.self) private var settings
    @State private var model = KnowledgeLibraryViewModel()
    @State private var searchQuery = ""
    /// Whether a non-empty query already reloaded the list; clearing back to "" reloads too.
    @State private var searched = false

    private var library: KnowledgeLibraryCoordinator { KnowledgeLibraryCoordinator(compilation: coordinator) }
    private var loadKey: String { "\(settings.knowledgeEnabled):\(meetingIDs.count):\(meetingIDs.hashValue)" }
    private var searchKey: String { "\(loadKey):\(searchQuery)" }

    var body: some View {
        NavigationStack {
            content
                .knowledgeReadingSurface()
                .searchable(text: $searchQuery, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: KnowledgeBrowserCopy.text("search_prompt"))
                .navigationTitle(NSLocalizedString("knowledge.library.title", comment: "Whole library"))
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: UUID.self) { id in
                    KnowledgeLibraryEntityView(entityID: id, meetingIDs: meetingIDs, meetingTitles: meetingTitles)
                }
                .toolbar {
                    if let onChooseSources {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(KnowledgeBrowserCopy.text("choose_sources"), action: onChooseSources)
                                .accessibilityIdentifier("knowledge.library.choose")
                        }
                    }
                    if let onDone {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(NSLocalizedString("common.done", comment: "Done"), action: onDone)
                        }
                    }
                }
        }
        .task(id: loadKey) { await reload() }
        .task(id: searchKey) {
            guard !searchQuery.isEmpty || searched else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            let query = searchQuery
            await model.reload(query: query, isEnabled: { settings.knowledgeEnabled },
                               list: { try await library.entities(meetingIDs: meetingIDs, offset: $0, query: $1) })
            if !query.isEmpty { searched = true }
        }
        .onDisappear { model.invalidate() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("knowledge.library.loading")
        case .unavailable:
            KnowledgeBrowserUnavailable(scopeText: "", onChooseSources: onChooseSources)
        case .loaded:
            if model.entities.isEmpty, !searchQuery.isEmpty {
                ContentUnavailableView {
                    Label(NSLocalizedString("knowledge.library.search_empty", comment: "No match"),
                          systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("knowledge.library.search_empty")
            } else if model.entities.isEmpty {
                ContentUnavailableView {
                    Label(NSLocalizedString("knowledge.library.empty", comment: "No pages"), systemImage: "books.vertical")
                } description: {
                    Text(NSLocalizedString("knowledge.library.empty_detail", comment: "How pages appear"))
                }
                .accessibilityIdentifier("knowledge.library.empty")
            } else {
                list
            }
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: summaryLine)
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("knowledge.library.summary")
                VStack(spacing: 0) {
                    ForEach(Array(model.entities.enumerated()), id: \.element.id) { index, entity in
                        if index > 0 {
                            Divider().overlay(Theme.separator).padding(.leading, 58).accessibilityHidden(true)
                        }
                        KnowledgeLinkCard(route: entity.id) {
                            HStack(spacing: 12) {
                                KnowledgeIconWell(systemImage: "book")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: entity.name).font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                                    Text(verbatim: subtitle(entity)).font(Theme.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                                }
                            }
                        }
                        .accessibilityIdentifier("knowledge.library.entity")
                    }
                }
                .knowledgeGroup()
                if model.hasMore {
                    Button {
                        Task { await loadMore() }
                    } label: {
                        Text(NSLocalizedString("knowledge.library.more", comment: "Show more pages"))
                            .font(Theme.footnoteEmphasized).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Theme.fill, in: Capsule())
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isLoadingMore)
                    .accessibilityIdentifier("knowledge.library.more")
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
    }

    private var summaryLine: String {
        let shown = String(format: NSLocalizedString("knowledge.library.shown", comment: "Pages shown of total"),
                           model.entities.count, model.total)
        let scope = knowledgeCountText("knowledge.count.meeting", meetingIDs.count)
        guard omittedMeetings > 0 else { return shown + " · " + scope }
        return shown + " · " + scope + " · "
            + String(format: NSLocalizedString("knowledge.library.capped", comment: "Newest meetings only"), meetingIDs.count)
    }

    private func subtitle(_ entity: KnowledgePageRows.LibraryEntity) -> String {
        let kind = NSLocalizedString("knowledge.entity_kind." + entity.kind.rawValue, comment: "Entity kind")
        return kind + " · " + knowledgeCountText("knowledge.count.fact", entity.claimCount)
    }

    private func reload() async {
        let ids = meetingIDs
        await model.load(isEnabled: { settings.knowledgeEnabled },
                         publish: { try await library.publishPending(meetingIDs: ids) },
                         list: { try await library.entities(meetingIDs: ids, offset: $0, query: $1) })
    }

    private func loadMore() async {
        let ids = meetingIDs
        let query = searchQuery
        await model.loadMore(isEnabled: { settings.knowledgeEnabled }, query: query,
                             list: { try await library.entities(meetingIDs: ids, offset: $0, query: $1) })
    }
}

/// One entity's page, read from its stored row (or rebuilt from its claims when the row is stale) when it is opened.
struct KnowledgeLibraryEntityView: View {
    let entityID: UUID
    let meetingIDs: Set<UUID>
    let meetingTitles: [UUID: String]

    private enum Phase { case loading, page(KnowledgeWikiPage), unavailable }

    /// The scoped reader opened on the meetings the page was said in (K8.5).
    private struct Explore: Identifiable {
        let page: KnowledgeWikiPage
        let scope: KnowledgeLibraryExplore.EntityScope
        var id: UUID { page.entity.id }
    }

    @Environment(KnowledgeCompilationCoordinator.self) private var coordinator
    @Environment(AppSettings.self) private var settings
    @State private var phase: Phase = .loading
    @State private var explore: Explore?
    private var isUnavailable: Bool { if case .unavailable = phase { return true }; return false }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .page(page):
                KnowledgeEntityPageView(page: page, meetingTitles: meetingTitles, opensRelatedViews: false)
                    .safeAreaInset(edge: .bottom) {
                        if let omitted = page.omittedClaims, omitted > 0 {
                            Text(String(format: NSLocalizedString("knowledge.library.omitted", comment: "Claims a stored page leaves out"),
                                        omitted))
                                .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 20).padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.bar)
                                .accessibilityIdentifier("knowledge.library.omitted")
                        }
                    }
                    .navigationTitle(page.entity.name)
                    .navigationBarTitleDisplayMode(.inline)
            case .unavailable:
                ContentUnavailableView {
                    Label(NSLocalizedString("detail.knowledge.unavailable", comment: "Unavailable"), systemImage: "lock.doc")
                } description: {
                    Text(NSLocalizedString("knowledge.library.page_unavailable", comment: "Page gone"))
                }
            }
        }
        .knowledgeReadingSurface()
        .toolbar {
            if case let .page(page) = phase {
                let scope = KnowledgeLibraryExplore.scope(for: page)
                if !scope.meetingIDs.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            explore = Explore(page: page, scope: scope)
                        } label: {
                            Label(NSLocalizedString("knowledge.library.explore", comment: "Explore relations"),
                                  systemImage: "point.3.connected.trianglepath.dotted")
                        }
                        .accessibilityIdentifier("knowledge.library.explore")
                    }
                }
            }
        }
        .sheet(item: $explore) { item in
            KnowledgeBrowserView(meetingIDs: item.scope.meetingIDs, initialEntityID: item.page.entity.id,
                                 showsDone: true,
                                 scopeLabel: item.scope.omitted > 0
                                     ? String(format: NSLocalizedString("knowledge.library.capped",
                                                                        comment: "Newest meetings only"),
                                              item.scope.meetingIDs.count)
                                     : "")
        }
        .onChange(of: settings.knowledgeEnabled) { _, enabled in
            if !enabled { explore = nil }
        }
        .onChange(of: isUnavailable) { _, unavailable in
            if unavailable { explore = nil }
        }
        .task(id: entityID) {
            guard settings.knowledgeEnabled else { phase = .unavailable; return }
            do {
                let page = try await KnowledgeLibraryCoordinator(compilation: coordinator).page(entityID: entityID, meetingIDs: meetingIDs)
                guard !Task.isCancelled else { return }
                phase = settings.knowledgeEnabled ? page.map(Phase.page) ?? .unavailable : .unavailable
            } catch is CancellationError {
                return
            } catch {
                phase = .unavailable
            }
        }
    }
}
