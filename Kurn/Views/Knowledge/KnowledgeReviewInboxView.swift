import Combine
import CoreData
import SwiftUI

struct KnowledgeReviewInboxView: View {
    let meetingIDs: Set<UUID>
    @Environment(KnowledgeCompilationCoordinator.self) private var coordinator
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var model = KnowledgeReviewViewModel()
    @State private var refresh = 0
    @State private var path: [UUID] = []
    @State private var pending: KnowledgeReviewCommand?
    @State private var evidence: EvidenceRoute?
    @State private var segment: ReviewSegment = .pending

    private enum ReviewSegment: Hashable { case pending, kept, history, automatic }

    private struct EvidenceRoute: Identifiable {
        let selection: KnowledgeEvidenceSelection
        var id: KnowledgeEvidenceSelection { selection }
    }

    private var state: KnowledgeReviewLoadState {
        settings.knowledgeEnabled ? model.presentation(meetingIDs: meetingIDs) : .unavailable
    }
    private var loadKey: String { meetingIDs.map(\.uuidString).sorted().joined(separator: ":") + ":\(refresh)" }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle(KnowledgeReviewCopy.text("title"))
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: UUID.self) { id in
                    if case let .loaded(read) = state, let candidate = read.candidates.first(where: { $0.id == id }) {
                        KnowledgeIdentityReviewView(candidate: candidate, allowsMutation: read.allowsMutation, decide: decide)
                    } else { KnowledgeBrowserUnavailable() }
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button { reload() } label: { Label(KnowledgeBrowserCopy.text("refresh"), systemImage: "arrow.clockwise") }
                            .disabled(model.isWorking)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(NSLocalizedString("common.done", comment: "Done")) { dismiss() }
                            .disabled(model.isWorking)
                            .accessibilityIdentifier("knowledge.review.done")
                    }
                }
        }
        .interactiveDismissDisabled(model.isWorking)
        .sheet(item: $evidence) { route in
            KnowledgeBrowserView(meetingIDs: meetingIDs, initialEvidenceSelection: route.selection)
        }
        .task(id: loadKey) {
            if refresh > 0 { do { try await Task.sleep(for: .milliseconds(150)) } catch { return } }
            await model.load(meetingIDs: meetingIDs, isEnabled: { settings.knowledgeEnabled }, reader: read)
        }
        .task(id: pending) {
            guard let pending else { return }
            await model.perform(pending, meetingIDs: meetingIDs, isEnabled: { settings.knowledgeEnabled }, reader: read,
                writer: { try await coordinator.decideKnowledgeReview($0, snapshot: $1) })
            self.pending = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave).receive(on: RunLoop.main)) { _ in reload() }
        .onChange(of: settings.knowledgeEnabled) { _, _ in reload() }
        .onChange(of: settings.knowledgeControls) { _, _ in reload() }
        .onChange(of: meetingIDs) { _, _ in path = []; reload() }
        .onChange(of: phase) { _, value in if value == .active { reload() } else { clear() } }
        .onDisappear { model.invalidate() }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .idle, .loading: ProgressView().accessibilityIdentifier("knowledge.review.loading")
        case .unavailable: KnowledgeBrowserUnavailable()
        case let .loaded(read): inbox(read)
        }
    }

    private func inbox(_ read: KnowledgeReviewRead) -> some View {
        let open = read.candidates.filter { !$0.isDismissed }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                notices(read)
                Picker(KnowledgeReviewCopy.text("title"), selection: $segment) {
                    Text("\(KnowledgeReviewCopy.text("pending")) · \(open.count)").tag(ReviewSegment.pending)
                    Text(KnowledgeReviewCopy.text("kept")).tag(ReviewSegment.kept)
                    Text(KnowledgeReviewCopy.text("history")).tag(ReviewSegment.history)
                    Text(KnowledgeReviewCopy.text("automatic")).tag(ReviewSegment.automatic)
                }
                .pickerStyle(.segmented)
                .padding(.top, Theme.Spacing.xs)
                segmentContent(read, open: open)
            }
            .padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.l).padding(.bottom, Theme.Spacing.xxl)
        }
        .kurnPageBackground()
        .accessibilityIdentifier("knowledge.review.inbox")
    }

    @ViewBuilder
    private func segmentContent(_ read: KnowledgeReviewRead, open: [KnowledgeReviewRead.Candidate]) -> some View {
        switch segment {
        case .pending:
            SectionLabel(KnowledgeReviewCopy.text("identities")).padding(.top, Theme.Spacing.s)
            if open.isEmpty { emptyCard } else {
                VStack(spacing: 0) {
                    ForEach(Array(open.enumerated()), id: \.element.id) { index, candidate in
                        if index > 0 { RowSeparator(inset: .icon) }
                        candidateLink(candidate)
                    }
                }
                .kurnGroup()
            }
            SectionLabel(KnowledgeReviewCopy.text("warnings")).padding(.top, Theme.Spacing.s)
            if read.warnings.isEmpty { emptyCard } else {
                ForEach(read.warnings) { warning in warningCard(warning) }
            }
        case .kept:
            ForEach(read.candidates.filter(\.isDismissed)) { candidate in candidateLink(candidate) }
            if !read.candidates.contains(where: \.isDismissed) { emptyCard }
        case .history:
            let merges = read.merges.filter { $0.origin == .review }
            ForEach(merges) { merge in mergeCard(merge, allowsMutation: read.allowsMutation) }
            if merges.isEmpty { emptyCard }
        case .automatic:
            let merges = read.merges.filter { $0.origin != .review }
            // The identifier marks the section, not the rows: an identifier on
            // a container propagates to its children and would mask each
            // row's "knowledge.review.undo" button identifier.
            SectionLabel(KnowledgeReviewCopy.text("automatic"))
                .accessibilityIdentifier("knowledge.review.automatic")
            VStack(spacing: 0) {
                ForEach(merges) { merge in mergeCard(merge, allowsMutation: read.allowsMutation) }
            }
            if merges.isEmpty { emptyCard }
        }
    }

    @ViewBuilder
    private func notices(_ read: KnowledgeReviewRead) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.label) {
            notice(KnowledgeReviewCopy.text("intro"))
            if !read.allowsMutation { notice(KnowledgeReviewCopy.text("read_only")) }
            if read.isTruncated { notice(KnowledgeReviewCopy.text("limited")) }
            if model.decisionFailed {
                notice(KnowledgeReviewCopy.text("decision_failed")).accessibilityIdentifier("knowledge.review.failed")
            }
            if read.evidenceUnavailable {
                notice(KnowledgeReviewCopy.text("evidence_unavailable")).accessibilityIdentifier("knowledge.review.evidenceUnavailable")
            }
        }
    }

    private func notice(_ text: String) -> some View {
        Text(text).font(Theme.footnote).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private var emptyCard: some View {
        Text(KnowledgeReviewCopy.text("none")).font(Theme.subheadline).foregroundStyle(Theme.textSecondary).kurnCard()
    }

    private func warningCard(_ warning: KnowledgeReviewRead.Warning) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Theme.Spacing.group) {
                notice(KnowledgeReviewCopy.text(warning.kind.copyKey + "_detail"))
                ForEach(Array(warning.entries.prefix(16)), id: \.fact.id) { entry in
                    RowSeparator()
                    Text(verbatim: entry.subject.name).font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
                    ForEach(Array(entry.fact.source.evidence.prefix(3)), id: \.id) { passage in
                        QuoteBlock(text: passage.quote)
                        ActionChip(title: KnowledgeReviewCopy.text("open_evidence"), systemImage: "text.quote") {
                            evidence = EvidenceRoute(selection: .init(assertionID: entry.fact.id, evidenceID: passage.id))
                        }
                        .accessibilityIdentifier("knowledge.review.evidence")
                    }
                }
                if warning.entries.count > 16 || warning.entries.contains(where: { $0.fact.source.evidence.count > 3 }) {
                    notice(KnowledgeReviewCopy.text("limited"))
                }
            }
            .padding(.top, Theme.Spacing.group)
        } label: {
            HStack(spacing: Theme.Spacing.m) {
                IconWell(systemImage: warning.kind.systemImage, tint: Theme.warning)
                Text(KnowledgeReviewCopy.text(warning.kind.copyKey))
                    .font(Theme.headline).foregroundStyle(Theme.textPrimary)
            }
        }
        .tint(Theme.textSecondary)
        .kurnCard()
    }

    private func mergeCard(_ merge: KnowledgeReviewRead.Merge, allowsMutation: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            HStack(spacing: Theme.Spacing.m) {
                IconWell(systemImage: "arrow.triangle.merge")
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: merge.sourceName + " → " + merge.targetName)
                        .font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
                    if merge.origin != .review {
                        Text(KnowledgeReviewCopy.text(merge.origin == .automaticExactAlias ? "rule_alias" : "rule_name"))
                            .font(Theme.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            if merge.isUndone {
                Text(KnowledgeReviewCopy.text("undone")).font(Theme.caption).foregroundStyle(Theme.textSecondary)
            } else {
                ActionChip(title: KnowledgeReviewCopy.text("undo"), systemImage: "arrow.uturn.backward") { decide(.undo(merge.id)) }
                    .disabled(!allowsMutation)
                    .accessibilityIdentifier("knowledge.review.undo")
            }
        }
        .kurnCard()
    }

    private func candidateLink(_ candidate: KnowledgeReviewRead.Candidate) -> some View {
        LinkRow(route: candidate.id) {
            HStack(spacing: Theme.Spacing.m) {
                IconWell(systemImage: candidate.isDismissed ? "person.2.slash" : "person.2")
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: candidate.source.name + " · " + candidate.target.name)
                        .font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
                    Text(candidate.isDismissed
                         ? KnowledgeReviewCopy.text("kept_separate")
                         : KnowledgeReviewCopy.text("candidate_reason"))
                        .font(Theme.caption).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityIdentifier(candidate.isDismissed ? "knowledge.review.dismissed" : "knowledge.review.candidate")
    }

    private func read() async throws -> KnowledgeReviewRead { try await coordinator.readKnowledgeReview(meetingIDs: meetingIDs) }
    private func decide(_ command: KnowledgeReviewCommand) {
        path = []
        pending = command
        // The decision's outcome lives in another segment: land on it.
        switch command {
        case .merge: segment = .history
        case .dismiss: segment = .kept
        case .reopen, .undo: segment = .pending
        }
    }
    private func clear() { pending = nil; evidence = nil; model.invalidate() }
    private func reload() { clear(); refresh += 1 }
}

enum KnowledgeReviewCopy {
    static func text(_ key: String) -> String { NSLocalizedString("knowledge.review." + key, comment: "Knowledge review") }
}
