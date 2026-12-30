import Combine
import CoreData
import KurnCore
import KurnKnowledge
import SwiftUI
import UniformTypeIdentifiers

/// An explicitly scoped reader/search stack, shared by meeting entry and the
/// library's Knowledge sheet. Navigation carries IDs, never cached search text.
struct KnowledgeBrowserView: View {
    let meetingIDs: Set<UUID>
    let showsDone: Bool
    let returnsToLibrary: Bool
    let onChooseSources: (() -> Void)?
    /// What the scope chip names, e.g. "This week"; empty hides the qualifier.
    var scopeLabel: String = ""
    var onOpenSettings: (() -> Void)?
    @Environment(KnowledgeCompilationCoordinator.self) private var coordinator
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var model = KnowledgeBrowserViewModel()
    @State private var searchModel = KnowledgeSearchViewModel()
    @State private var searchQuery = ""
    @State private var searchRevision = 0
    @FocusState private var searchFocused: Bool
    @State private var path: [KnowledgeBrowserRoute] = []
    @State private var refresh = 0
    @State private var playRequest = 0
    @State private var showingReview = false
    @State private var graphService = KnowledgeGraphQueryService()
    @State private var entityAsk: KnowledgeEntityAskRequest?
    @State private var exportDocument: KnowledgeExportDocument?
    @State private var exportFailed = false
    @Environment(ChatConversationHost.self) private var conversations: ChatConversationHost?

    init(meetingIDs: Set<UUID>, initialEntityID: UUID? = nil, initialEvidenceSelection: KnowledgeEvidenceSelection? = nil,
         showsDone: Bool = true, scopeLabel: String = "", onChooseSources: (() -> Void)? = nil,
         onOpenSettings: (() -> Void)? = nil, returnsToLibrary: Bool = false) {
        self.meetingIDs = meetingIDs
        self.showsDone = showsDone
        self.returnsToLibrary = returnsToLibrary
        self.scopeLabel = scopeLabel
        self.onChooseSources = onChooseSources
        self.onOpenSettings = onOpenSettings
        _path = State(initialValue: initialEvidenceSelection.map { [.evidence(assertionID: $0.assertionID, evidenceID: $0.evidenceID)] }
            ?? initialEntityID.map { [.entity($0)] } ?? [])
    }

    private var selection: KnowledgeEvidenceSelection? { path.last?.evidenceSelection }

    /// The scope chip's "This week · N meetings" text for states that have
    /// no loaded read to count from — unavailable and failed routes.
    private var scopeChipText: String {
        let count = knowledgeCountText("knowledge.count.meeting", meetingIDs.count)
        return scopeLabel.isEmpty ? count : scopeLabel + " · " + count
    }
    private var requestKey: String {
        meetingIDs.map(\.uuidString).sorted().joined(separator: ",") + ":\(path):\(refresh)"
    }
    private var searchKey: String { "\(requestKey):\(settings.semanticSearchEnabled):\(searchRevision)" }
    private func exportKnowledge() {
        Task {
            do {
                let data = try await coordinator.exportKnowledge(meetingIDs: meetingIDs)
                if settings.knowledgeExportEnabled { exportDocument = KnowledgeExportDocument(data: data) }
            } catch {
                exportFailed = true
            }
        }
    }

    private var state: KnowledgeBrowserLoadState {
        settings.knowledgeEnabled ? model.presentation(meetingIDs: meetingIDs, selection: selection) : .unavailable
    }

    var body: some View {
        // Keep read/audio lifecycle outside NavigationStack's destination
        // lifecycle: pushing a page must not cancel the reader's owner.
        ZStack {
            NavigationStack(path: $path) {
                destination(nil)
                    // Keep the search controller installed while canonical
                    // content reloads; conditional registration can tear down
                    // its owner while a query task is still in flight.
                    .searchable(text: $searchQuery, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text(KnowledgeBrowserCopy.text("search_prompt")))
                    .searchFocused($searchFocused)
                    .onSubmit(of: .search) { searchFocused = false }
                    .navigationDestination(for: KnowledgeBrowserRoute.self) { destination($0) }
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Menu {
                                Button { invalidateAndRefresh() } label: {
                                    Label(KnowledgeBrowserCopy.text("refresh"), systemImage: "arrow.clockwise")
                                }
                                .accessibilityIdentifier("knowledge.browser.refresh")
                                if settings.knowledgeExportEnabled {
                                    Button { exportKnowledge() } label: {
                                        Label(KnowledgeBrowserCopy.text("export"), systemImage: "square.and.arrow.up")
                                    }
                                    .accessibilityIdentifier("knowledge.browser.export")
                                }
                                if let onOpenSettings {
                                    Button(action: onOpenSettings) {
                                        Label(KnowledgeBrowserCopy.text("settings"), systemImage: "gearshape")
                                    }
                                }
                            } label: {
                                Label(KnowledgeBrowserCopy.text("actions"), systemImage: "ellipsis")
                            }
                            .accessibilityLabel(KnowledgeBrowserCopy.text("actions"))
                            .accessibilityIdentifier("knowledge.actions")
                        }
                        if showsDone {
                            LibraryDestinationExit(returnsToLibrary: returnsToLibrary) { dismiss() }
                        }
                    }
            }
        }
        .sheet(isPresented: $showingReview) { KnowledgeReviewInboxView(meetingIDs: meetingIDs) }
        // A save to a chosen location, never the generic share sheet (private-corporate boundary).
        .fileExporter(isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                      document: exportDocument, contentType: .json, defaultFilename: "Knowledge") { result in
            if case .failure = result { exportFailed = true }
        }
        .kurnDialog(
            isPresented: $exportFailed,
            iconSystemName: "exclamationmark.triangle.fill",
            iconTint: Theme.destructive,
            title: KnowledgeBrowserCopy.text("export_failed"),
            message: "",
            primaryTitle: NSLocalizedString("common.ok", comment: "OK"),
            primaryAction: {}
        )
        // Turning export off withdraws a bundle still waiting for its save location.
        .onChange(of: settings.knowledgeExportEnabled) { _, enabled in if !enabled { exportDocument = nil } }
        .sheet(item: $entityAsk) { request in
            NavigationStack {
                MeetingChatView(meeting: nil, conversation: request.conversation, initialScope: request.scope,
                                initialDraft: String(format: KnowledgeBrowserCopy.text("ask_draft"), request.name))
                    .navigationTitle(request.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(NSLocalizedString("common.done", comment: "Done")) { entityAsk = nil }
                        }
                    }
            }
        }
        .task(id: requestKey) {
            if refresh > 0 {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            }
            await model.load(meetingIDs: meetingIDs, selection: selection, isEnabled: { settings.knowledgeEnabled }, reader: read)
        }
        .task(id: searchKey) {
            guard path.isEmpty else { searchModel.invalidate(); return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            await searchModel.search(query: searchQuery, meetingIDs: meetingIDs, useSemantic: settings.semanticSearchEnabled,
                isEnabled: { settings.knowledgeEnabled }, reader: { try await coordinator.readKnowledgeBrowser(meetingIDs: meetingIDs) })
        }
        .task(id: playRequest) {
            guard playRequest > 0 else { return }
            await model.playEvidence(isEnabled: { settings.knowledgeEnabled }, reader: read)
        }
        .onChange(of: searchQuery) { _, _ in
            // Bump after invalidation, rather than racing an input-keyed task
            // against onChange and leaving its completed results cleared.
            searchModel.invalidate()
            searchRevision += 1
        }
        .onChange(of: settings.semanticSearchEnabled) { _, _ in invalidateAndRefresh() }
        .onChange(of: path) { _, _ in searchFocused = false; invalidateAndRefresh() }
        .onChange(of: settings.knowledgeEnabled) { _, _ in invalidateAndRefresh() }
        .onChange(of: settings.knowledgeControls) { _, _ in showingReview = false; invalidateAndRefresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave).receive(on: RunLoop.main)) { _ in
            invalidateAndRefresh()
        }
        .onChange(of: phase) { _, phase in
            if phase == .active { invalidateAndRefresh() } else { model.invalidate(); searchModel.invalidate(); graphService.clear() }
        }
        .onDisappear { model.invalidate(); searchModel.invalidate(); graphService.clear() }
    }

    private func read() async throws -> KnowledgeBrowserRead {
        try await coordinator.readKnowledgeBrowser(meetingIDs: meetingIDs, selection: selection)
    }

    private func invalidateAndRefresh() {
        model.invalidate()
        searchModel.invalidate()
        refresh += 1
    }

    @ViewBuilder
    private func destination(_ route: KnowledgeBrowserRoute?) -> some View {
        Group {
            switch state {
            case .idle, .loading:
                ProgressView(NSLocalizedString("detail.knowledge.loading", comment: "Loading"))
                    .accessibilityIdentifier("knowledge.browser.loading")
            case .unavailable:
                KnowledgeBrowserUnavailable(scopeText: scopeChipText, onChooseSources: onChooseSources)
            case let .loaded(read):
                loadedDestination(route, read: read)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .navigationTitle(title(route))
        .navigationBarTitleDisplayMode(route == nil || routeIsEntityPage(route!) ? .large : .inline)
    }

    @ViewBuilder
    private func loadedDestination(_ route: KnowledgeBrowserRoute?, read: KnowledgeBrowserRead) -> some View {
        switch route {
        case nil:
            Group {
                if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    KnowledgeHomeView(read: read, scopeLabel: scopeLabel, showsCommunities: hasCommunities(read),
                                      onChooseSources: onChooseSources, onOpenReview: { showingReview = true })
                } else {
                    KnowledgeSearchResultsView(query: searchQuery,
                        state: searchModel.presentation(query: searchQuery, meetingIDs: meetingIDs), scopeCount: meetingIDs.count)
                }
            }
        case let .entity(id):
            if let page = read.pages.first(where: { $0.entity.id == id }) {
                KnowledgeEntityPageView(page: page, meetingTitles: read.meetingTitles, onAsk: { scope in
                    entityAsk = KnowledgeEntityAskRequest(name: page.entity.name, scope: scope,
                        conversation: conversations?.standaloneConversation() ?? MeetingChatViewModel())
                }, navigate: { path.append($0) })
            } else { KnowledgeBrowserUnavailable(scopeText: scopeChipText, onChooseSources: onChooseSources) }
        case .timeline:
            KnowledgeTimelineView(read: read)
        case let .compare(id):
            if let page = read.pages.first(where: { $0.entity.id == id }) {
                KnowledgeCompareView(page: page, pages: read.pages, meetingTitles: read.meetingTitles)
            } else { KnowledgeBrowserUnavailable(scopeText: scopeChipText, onChooseSources: onChooseSources) }
        case let .graph(id):
            if read.pages.contains(where: { $0.entity.id == id }) {
                KnowledgeGraphView(read: read, entityID: id, service: graphService, onChooseSources: onChooseSources)
            } else { KnowledgeBrowserUnavailable(scopeText: scopeChipText, onChooseSources: onChooseSources) }
        case .communities, .community:
            communityDestination(route!, read: read)
        case .evidence, .transcript:
            evidenceDestination(route!, read: read)
        }
    }

    /// The selected evidence as a detail card or inside its source transcript;
    /// a scope with no selected evidence is unavailable.
    @ViewBuilder
    private func evidenceDestination(_ route: KnowledgeBrowserRoute, read: KnowledgeBrowserRead) -> some View {
        if let source = read.selectedEvidence {
            switch route {
            case .evidence:
                KnowledgeEvidenceDetailView(
                    source: source, isPlaying: model.isPlaying, isLoadingAudio: model.isLoadingAudio,
                    currentTime: model.currentTime, duration: model.duration, playbackRate: model.playbackRate, audioError: model.audioError,
                    onSeek: { model.seekAudio(to: $0) }, onSkip: { model.skipAudio(by: $0) },
                    onCycleRate: { model.cycleRate() }
                ) {
                    if model.isPlaying { model.pauseAudio() } else { playRequest += 1 }
                }
            default:
                KnowledgeSourceTranscriptView(source: source, isPlaying: model.isPlaying, isLoadingAudio: model.isLoadingAudio) {
                    if model.isPlaying { model.stopAudio() } else { playRequest += 1 }
                }
            }
        } else { KnowledgeBrowserUnavailable(scopeText: scopeChipText, onChooseSources: onChooseSources) }
    }

    /// The communities list and one community's page; an unknown member hash
    /// resolves to the same unavailable state as every gone route target.
    @ViewBuilder
    private func communityDestination(_ route: KnowledgeBrowserRoute, read: KnowledgeBrowserRead) -> some View {
        switch route {
        case .communities:
            if let partition = graphService.partition(in: read),
               let overview = KnowledgeCommunityPresentation.overview(read: read, partition: partition) {
                KnowledgeCommunitiesView(overview: overview)
            } else { KnowledgeBrowserUnavailable(scopeText: scopeChipText, onChooseSources: onChooseSources) }
        case let .community(memberHash):
            if let partition = graphService.partition(in: read),
               let detail = KnowledgeCommunityPresentation.detail(read: read, memberHash: memberHash, partition: partition) {
                KnowledgeCommunityPageView(detail: detail, meetingTitles: read.meetingTitles)
            } else { KnowledgeBrowserUnavailable(scopeText: scopeChipText, onChooseSources: onChooseSources) }
        default:
            KnowledgeBrowserUnavailable(scopeText: scopeChipText, onChooseSources: onChooseSources)
        }
    }

    /// Whether this read has any community to list: the service detects the
    /// partition once per scope, so asking here is cheap.
    private func hasCommunities(_ read: KnowledgeBrowserRead) -> Bool {
        graphService.partition(in: read).map { !$0.isEmpty } ?? false
    }

    /// The entity page reads like a wiki page with its large title.
    private func routeIsEntityPage(_ route: KnowledgeBrowserRoute) -> Bool {
        if case .entity = route { return true }
        return false
    }

    private func title(_ route: KnowledgeBrowserRoute?) -> String {
        switch route {
        case let .entity(id):
            if case let .loaded(read) = state, let page = read.pages.first(where: { $0.entity.id == id }) { return page.entity.name }
            return KnowledgeBrowserCopy.text("title")
        case .timeline: return KnowledgeBrowserCopy.text("timeline")
        case .compare: return KnowledgeComparePresentation.copy("title")
        case .graph: return KnowledgeGraphPresentation.copy("title")
        case .communities: return KnowledgeBrowserCopy.text("communities")
        case let .community(memberHash):
            if case let .loaded(read) = state, let partition = graphService.partition(in: read),
               let row = KnowledgeCommunityPresentation.overview(read: read, partition: partition)?
                   .rows.first(where: { $0.memberHash == memberHash }),
               !row.title.isEmpty { return row.title }
            return KnowledgeBrowserCopy.text("community")
        case .evidence: return KnowledgeBrowserCopy.text("evidence")
        case .transcript: return KnowledgeBrowserCopy.text("transcript")
        case nil: return KnowledgeBrowserCopy.text("title")
        }
    }
}

/// An Ask about an entity, in a conversation of its own so the library Ask keeps its scope.
struct KnowledgeEntityAskRequest: Identifiable {
    let id = UUID()
    let name: String
    let scope: ChatSourceScope
    let conversation: MeetingChatViewModel
}

enum KnowledgeBrowserCopy {
    static func text(_ key: String) -> String { NSLocalizedString("knowledge.browser." + key, comment: "Knowledge reader") }
}

struct KnowledgeBrowserUnavailable: View {
    var scopeText: String = ""
    var onChooseSources: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(NSLocalizedString("detail.knowledge.unavailable", comment: "Unavailable"), systemImage: "lock.doc")
        } description: {
            Text(NSLocalizedString("detail.knowledge.unavailable_detail", comment: "Access/source changed"))
        } actions: {
            if let onChooseSources {
                // The scope chip stays reachable here so a blocked selection
                // can always be changed, not only from the loaded home.
                ActionChip(title: scopeText, systemImage: "list.bullet", opensMenu: true, action: onChooseSources)
                .accessibilityIdentifier("knowledge.chooseSources")
            }
        }
    }
}

struct KnowledgeHomeView: View {
    let read: KnowledgeBrowserRead
    var scopeLabel: String = ""
    /// Whether the scope's pages form at least one community (K7.5); the
    /// browser computes it once per read through the graph query service.
    var showsCommunities = false
    var onChooseSources: (() -> Void)?
    var onOpenReview: (() -> Void)?

    /// Pages with a fact recorded today lead the home as "Updated today".
    private var updatedToday: [KnowledgeWikiPage] {
        let calendar = Calendar.current
        return read.pages.filter { page in
            page.sections.flatMap(\.entries).contains { calendar.isDateInToday($0.fact.source.recordedAt) }
        }
    }

    private func facts(_ page: KnowledgeWikiPage) -> [KnowledgeWikiPage.Entry] {
        page.sections.flatMap(\.entries)
    }

    private func subtitle(_ page: KnowledgeWikiPage) -> String {
        let entries = facts(page)
        let kind = NSLocalizedString("knowledge.entity_kind." + page.entity.kind.rawValue, comment: "Entity kind")
        let meetings = Set(entries.map(\.fact.source.meetingID)).count
        return String(format: KnowledgeBrowserCopy.text("page_subtitle"), kind,
                      knowledgeCountText("knowledge.count.fact", entries.count),
                      knowledgeCountText("knowledge.count.meeting", meetings))
    }

    var body: some View {
        if read.pages.isEmpty {
            VStack(alignment: .leading) {
                scopeChip.padding(.horizontal, Theme.Spacing.screen)
                ContentUnavailableView(NSLocalizedString("detail.knowledge.empty", comment: "No contributions"), systemImage: "book.closed")
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.group) {
                    scopeChip
                    SectionLabel(KnowledgeBrowserCopy.text("explore")).padding(.top, Theme.Spacing.l)
                    VStack(spacing: 0) {
                        exploreRow
                        if let onOpenReview {
                            RowSeparator(inset: .icon)
                            Button(action: onOpenReview) {
                                HStack(spacing: Theme.Spacing.m) {
                                    IconWell(systemImage: "tray.full")
                                    Text(KnowledgeReviewCopy.text("title")).font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                                    Spacer()
                                    DisclosureChevron()
                                }
                                .padding(.horizontal, Theme.Spacing.row).padding(.vertical, Theme.Spacing.m)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("knowledge.review.open")
                        }
                    }
                    .kurnGroup()
                    let today = updatedToday
                    let rest = read.pages.filter { page in !today.contains(where: { $0.entity.id == page.entity.id }) }
                    if !today.isEmpty {
                        SectionLabel(KnowledgeBrowserCopy.text("updated_today")).padding(.top, Theme.Spacing.l)
                        pageGroup(today)
                        if !rest.isEmpty {
                            SectionLabel(KnowledgeBrowserCopy.text("all_pages")).padding(.top, Theme.Spacing.l)
                            pageGroup(rest)
                        }
                    } else {
                        SectionLabel(KnowledgeBrowserCopy.text("pages")).padding(.top, Theme.Spacing.l)
                        pageGroup(read.pages)
                    }
                }
                .padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.m).padding(.bottom, Theme.Spacing.xxl)
            }
            .accessibilityIdentifier("knowledge.browser.home")
        }
    }

    private var scopeTitle: String {
        let count = knowledgeCountText("knowledge.count.meeting", read.meetingIDs.count)
        return scopeLabel.isEmpty ? count : scopeLabel + " · " + count
    }

    /// "This week · N meetings ⌄" — the selection's name and count.
    @ViewBuilder
    private var scopeChip: some View {
        if let onChooseSources {
            ActionChip(title: scopeTitle, systemImage: "list.bullet", opensMenu: true, action: onChooseSources)
            .accessibilityIdentifier("knowledge.chooseSources")
        }
    }

    @ViewBuilder
    private var exploreRow: some View {
        VStack(spacing: 0) {
            LinkRow(route: KnowledgeBrowserRoute.timeline) {
                HStack(spacing: Theme.Spacing.m) {
                    IconWell(systemImage: "clock")
                    Text(KnowledgeBrowserCopy.text("timeline")).font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                }
            }
            .accessibilityIdentifier("knowledge.browser.timeline")
            if showsCommunities {
                RowSeparator(inset: .icon)
                LinkRow(route: KnowledgeBrowserRoute.communities) {
                    HStack(spacing: Theme.Spacing.m) {
                        IconWell(systemImage: "circle.hexagongrid")
                        Text(KnowledgeBrowserCopy.text("communities"))
                            .font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                    }
                }
                .accessibilityIdentifier("knowledge.browser.communities")
            }
            if let root = mostMentionedPage {
                RowSeparator(inset: .icon)
                LinkRow(route: KnowledgeBrowserRoute.graph(root.entity.id)) {
                    HStack(spacing: Theme.Spacing.m) {
                        IconWell(systemImage: "point.3.connected.trianglepath.dotted")
                        Text(KnowledgeBrowserCopy.text("relations")).font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                    }
                }
                .accessibilityIdentifier("knowledge.browser.relations")
            }
        }
    }

    /// The page with the most facts is where the graph opens from home.
    private var mostMentionedPage: KnowledgeWikiPage? {
        read.pages.max { facts($0).count < facts($1).count }
    }

    private func pageGroup(_ pages: [KnowledgeWikiPage]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(pages.enumerated()), id: \.element.entity.id) { index, page in
                if index > 0 { RowSeparator(inset: .icon) }
                LinkRow(route: KnowledgeBrowserRoute.entity(page.entity.id)) {
                    HStack(spacing: Theme.Spacing.m) {
                        IconWell(systemImage: "book")
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            Text(verbatim: page.entity.name).font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                            Text(verbatim: subtitle(page)).font(Theme.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                        }
                    }
                }
                .accessibilityIdentifier("knowledge.browser.entity")
            }
        }
        .kurnGroup()
    }
}

/// The K6.2 export bundle as a JSON document for `fileExporter`.
struct KnowledgeExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
