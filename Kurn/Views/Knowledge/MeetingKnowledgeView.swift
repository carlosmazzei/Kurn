import KurnCore
import KurnKnowledge
import SwiftUI

/// The meeting Knowledge tab: the extracted knowledge is the content — each fact
/// once, grouped by section kind, with its quote and a seek chip.
struct MeetingKnowledgeView<Header: View>: View {
    let meeting: Meeting
    let state: MeetingKnowledgeState
    let hasTranscript: Bool
    @ViewBuilder let header: () -> Header
    let onRefresh: () -> Void
    /// Seek the recording a piece of evidence came from (recording-relative seconds).
    let onSeek: (UUID, TimeInterval) -> Void
    @Environment(KnowledgeCompilationCoordinator.self) private var coordinator
    @Environment(AppSettings.self) private var settings
    @State private var selectedEntityID: UUID?
    @State private var showingSettings = false
    /// The last loaded read, kept while a refresh re-reads the store so the
    /// tab never drops to the loading placeholder and back (the flicker on
    /// "Update knowledge").
    @State private var lastRead: MeetingKnowledgeRead?
    /// Fixed when the update starts, so the placeholder progress shown before
    /// the coordinator's first report does not restart its clock every render.
    @State private var updateStartedAt = Date()

    /// The section order the tab shows — specific kinds first, generic claims last.
    private static var sectionOrder: [KnowledgeWikiPage.Kind] { [.decisions, .actions, .risks, .questions, .metrics, .claims] }

    var body: some View {
        ScrollView {
            header()
            VStack(alignment: .leading, spacing: 16) {
                if case let .loaded(read) = shownState, !read.contributions.isEmpty {
                    headerRow(read)
                    knowledgeProgressRow(hasFacts: true)
                    compileResultNote
                    statusRow
                    factsSections(read)
                    pagesChips(read)
                } else {
                    knowledgeProgressRow(hasFacts: false)
                    compileResultNote
                    statusRow
                    if case let .loaded(read) = shownState {
                        if read.contributions.isEmpty, !isUpdateRunning {
                            // While facts are being extracted the progress state above is the
                            // whole screen: "No wiki yet" and its action beneath it contradict it
                            // and push the button under the Ask bar.
                            emptyState
                        }
                    } else {
                        statePlaceholder
                    }
                }
            }
            // The same insets as the Transcript and Summary tabs.
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 24)
        }
        .accessibilityIdentifier("knowledge.content")
        .onChange(of: state, initial: true) { _, new in
            if case let .loaded(read) = new { lastRead = read } else if new == .unavailable { lastRead = nil }
        }
        .sheet(isPresented: Binding(get: { selectedEntityID != nil }, set: { if !$0 { selectedEntityID = nil } })) {
            if let selectedEntityID { KnowledgeBrowserView(meetingIDs: [meeting.id], initialEntityID: selectedEntityID) }
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack { SettingsView() }
        }
    }

    /// An extraction is running (its progress state is on screen).
    private var isUpdateRunning: Bool {
        coordinator.progress(for: meeting.id) != nil || updateInFlight
    }

    /// `state`, except that a re-read in progress keeps showing the last read.
    private var shownState: MeetingKnowledgeState {
        switch state {
        case .loading, .idle: return lastRead.map { .loaded($0) } ?? state
        default: return state
        }
    }

    /// "<N> facts · <M> pages" with the refresh ghost on the right.
    private func headerRow(_ read: MeetingKnowledgeRead) -> some View {
        HStack {
            Text(verbatim: String(format: NSLocalizedString("detail.knowledge.changed_summary", comment: "Facts and pages"),
                                  knowledgeCountText("knowledge.count.fact", read.assertionCount),
                                  knowledgeCountText("knowledge.count.page", read.contributions.count)))
                .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("knowledge.header")
            Spacer()
            refreshButton
        }
    }

    /// The compile's live progress in the app's two progress idioms: with no
    /// facts yet, the Transcript tab's centred in-progress state (phase as the
    /// title, a 200pt determinate bar, its percent and the leave-screen hint);
    /// with facts on screen, the Audio tab's transcribing row (title, one
    /// status line, a thin bar) in a grouped card above the list, which stays
    /// in place.
    @ViewBuilder
    private func knowledgeProgressRow(hasFacts: Bool) -> some View {
        if let progress = coordinator.progress(for: meeting.id) ?? (updateInFlight ? pendingProgress : nil) {
            let percent = Int((progress.fraction * 100).rounded())
            let title = progress.phase.displayName.trimmingCharacters(in: CharacterSet(charactersIn: "…."))
            Group {
                if hasFacts {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center) {
                            Text(NSLocalizedString("knowledge.update.title", comment: "Updating knowledge"))
                                .font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
                            Spacer(minLength: 8)
                            stopUpdateButton
                        }
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text("\(percent)% · " + updateStatusLine(progress, title: title, at: context.date))
                                .font(Theme.footnote).monospacedDigit().foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ProgressView(value: progress.fraction).tint(Theme.ink)
                    }
                    .padding(.leading, 16).padding(.trailing, 4).padding(.bottom, 16).padding(.top, 4)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                } else {
                    ContentUnavailableView {
                        Label(title, systemImage: "sparkles")
                    } description: {
                        VStack(spacing: 10) {
                            ProgressView(value: progress.fraction).tint(Theme.ink).frame(width: 200)
                            Text("\(percent)%").font(Theme.footnote).monospacedDigit().foregroundStyle(Theme.textSecondary)
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(updateStatusLine(progress, title: nil, at: context.date))
                                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                            }
                            Text(NSLocalizedString("detail.transcript.leave_hint", comment: "You can leave this screen"))
                        }
                    } actions: {
                        stopUpdateButton
                    }
                    .padding(.top, 24)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("knowledge.progress")
        }
    }

    /// The Summary bar's ghost Cancel — the same control for every
    /// cancellable generation.
    private var stopUpdateButton: some View {
        GenerationCancelButton { coordinator.stopUpdate(meetingID: meeting.id) }
            .disabled(coordinator.progress(for: meeting.id) == nil)
            .accessibilityIdentifier("knowledge.stop")
    }

    /// "<phase> · <model> · <elapsed>s" (the phase only on the card, where it
    /// is not already the title) — the summary's generating line, shorter.
    private func updateStatusLine(_ progress: KnowledgeCompilationProgress, title: String?, at now: Date) -> String {
        let elapsed = Int(now.timeIntervalSince(progress.startedAt))
        let model = progress.modelLabel.isEmpty ? progress.providerLabel : progress.modelLabel
        return ([title].compactMap { $0 } + [model, "\(elapsed)s"]).joined(separator: " · ")
    }

    /// The count published by the completed extraction or a confirmed stop.
    @ViewBuilder
    private var compileResultNote: some View {
        if !isUpdateRunning, let result = coordinator.result(for: meeting.id) {
            // "12 facts published · 2 discarded · 18,204 tokens · ≈$0.04" — the
            // chat's usage caption format for the tokens and cost.
            let headline = resultHeadline(result)
            let discarded = result.discardedFacts > 0
                ? [knowledgeCountText("knowledge.updated.discarded", result.discardedFacts)] : []
            let usage = result.usage.map {
                [MeetingChatTurnView.usageCaptionText(usage: $0, costUSD: result.costUSD, elapsedSeconds: nil)]
            } ?? []
            Text(([headline] + discarded + usage).joined(separator: " · "))
                .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("knowledge.update.result")
                .transition(.opacity)
        } else if !isUpdateRunning, coordinator.lastStoppedUpdateMeetingID == meeting.id {
            Text(stoppedMessage)
                .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("knowledge.update.stopped")
        }
    }

    private func resultHeadline(_ result: KnowledgeCompilationResult) -> String {
        if result.factCount > 0 { return knowledgeCountText("knowledge.updated.fact", result.factCount) }
        return NSLocalizedString(result.modelEmpty ? "knowledge.updated_empty" : "knowledge.updated_none",
                                 comment: "No facts found or published")
    }

    private var stoppedMessage: String {
        NSLocalizedString("knowledge.update.stopped", comment: "The user stopped the Knowledge update")
    }

    /// The last explicit update's refusal, in the Audio tab's failed-row shape, with a retry.
    @ViewBuilder
    private var statusRow: some View {
        if !isUpdateRunning, let problem = lastUpdateProblem {
            let opensSettings = problem.action == .openSettings
            KnowledgeUpdateProblemRow(
                title: problem.blocked
                    ? NSLocalizedString("knowledge.update.blocked", comment: "Update could not start")
                    : NSLocalizedString("knowledge.update.failed_title", comment: "Failure title"),
                reason: problem.reason,
                action: problemAction(problem.action),
                opensSettings: opensSettings,
                blocked: problem.blocked)
        }
    }

    private func problemAction(_ action: AppErrorRecoveryAction?) -> (() -> Void)? {
        switch action {
        case .openSettings: return { showingSettings = true }
        case .retry: return updateKnowledge
        default: return nil
        }
    }

    /// Each fact once (the projector lists a claim on both its subject's and its
    /// object's page), grouped by the kind the projector assigns.
    private func factGroups(_ read: MeetingKnowledgeRead) -> [(KnowledgeWikiPage.Kind, [KnowledgeWikiPage.Entry])] {
        var seen = Set<UUID>()
        var entries: [KnowledgeWikiPage.Entry] = []
        for contribution in read.contributions {
            for entry in contribution.entries where seen.insert(entry.fact.id).inserted {
                entries.append(entry)
            }
        }
        return Self.sectionOrder.compactMap { kind in
            let group = entries.filter { KnowledgeWikiProjector.section($0) == kind }
            return group.isEmpty ? nil : (kind, group)
        }
    }

    private func factsSections(_ read: MeetingKnowledgeRead) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            KnowledgeSectionLabel(NSLocalizedString("detail.knowledge.facts_title", comment: "Knowledge from this meeting"))
            ForEach(factGroups(read), id: \.0) { kind, entries in
                Text(NSLocalizedString("knowledge.browser.section." + kind.rawValue, comment: "Fact section"))
                    .font(Theme.footnoteEmphasized).foregroundStyle(Theme.textSecondary)
                    .padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.fact.id) { index, entry in
                        if index > 0 { Divider().overlay(Theme.separator).padding(.leading, 14).accessibilityHidden(true) }
                        MeetingFactRow(entry: entry, onOpen: { selectedEntityID = entry.subject.id }, onSeek: onSeek)
                    }
                }
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    /// The entity pages this meeting touched — one compact chip row, each chip
    /// opens the page in the Knowledge reader sheet.
    private func pagesChips(_ read: MeetingKnowledgeRead) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            KnowledgeSectionLabel(NSLocalizedString("knowledge.browser.pages", comment: "Pages"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(read.contributions) { contribution in
                        Button { selectedEntityID = contribution.id } label: {
                            KnowledgeChipLabel(title: contribution.name, systemImage: "book")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// A meeting with no facts yet: what the Knowledge tab holds and the action that extracts it.
    private var emptyState: some View {
        let provider = settings.knowledgeProvider
        let providerAvailable = provider.map { coordinator.providerIsUsable($0) } ?? false
        let openSettings = hasTranscript && !providerAvailable
        let description = hasTranscript
            ? NSLocalizedString("detail.knowledge.no_page_detail", comment: "What Knowledge holds")
            : AppError.wikiGenerationDeferred(reason: "no_transcript").localizedDescription
        let action = problemAction(openSettings ? .openSettings : .retry)
        return MeetingGenerateEmptyState(
            systemImage: "book",
            title: NSLocalizedString("detail.knowledge.no_page", comment: "No wiki yet"),
            // `knowledge.header` rides on the description while the
            // counters line is hidden — the identifier stays findable.
            description: description,
            descriptionIdentifier: "knowledge.header",
            actionTitle: openSettings ? NSLocalizedString("settings.title", comment: "Settings")
                : hasTranscript ? NSLocalizedString("detail.knowledge.update", comment: "Update knowledge") : nil,
            actionIdentifier: openSettings ? "knowledge.update.settings" : "knowledge.generateNotes",
            footnote: knowledgeModelNudge,
            action: action
        )
    }

    @ViewBuilder
    private var statePlaceholder: some View {
        switch state {
        case .idle, .loading:
            ProgressView(NSLocalizedString("detail.knowledge.loading", comment: "Loading contributions"))
                .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity).padding(.top, 24)
        case .unavailable:
            ContentUnavailableView(NSLocalizedString("detail.knowledge.unavailable", comment: "Knowledge unavailable"), systemImage: "lock.doc",
                description: Text(NSLocalizedString("detail.knowledge.unavailable_detail", comment: "Access or source data changed")))
        case .loaded:
            EmptyView()
        }
    }

    /// The most recent explicit compile refusal for this meeting — surfaced
    /// identically whether the request came from the tab or the ⋯ menu, and
    /// an integrity-gate rejection reads as its own sentence.
    private struct UpdateProblem {
        let reason: String
        let action: AppErrorRecoveryAction?
        let blocked: Bool
    }

    private var lastUpdateProblem: UpdateProblem? {
        guard coordinator.lastExplicitFailure?.meetingID == meeting.id,
              let code = coordinator.lastExplicitFailure?.code else { return nil }
        let blocked = KnowledgeJobDeferred.Reason(rawValue: code) != nil || code == "no_transcript" || code == "source_not_ready"
        let error = AppError.wikiGenerationDeferred(reason: code)
        let description = if KnowledgeExtractionError(rawValue: code) != nil {
            NSLocalizedString("knowledge.updated_rejected", comment: "Integrity check rejected output")
        } else {
            error.localizedDescription
        }
        return UpdateProblem(reason: description, action: error.recoveryAction, blocked: blocked)
    }

    /// "Update knowledge" — a forced explicit recompile with real progress.
    private var refreshButton: some View {
        KnowledgeChipButton(title: NSLocalizedString("detail.knowledge.update", comment: "Update knowledge"),
                            systemImage: "sparkles", action: updateKnowledge)
            .accessibilityIdentifier("knowledge.refresh")
            .disabled(updateInFlight || coordinator.progress(for: meeting.id) != nil)
    }

    /// Same provider·model nudge the Summary empty state shows, for the Knowledge provider.
    private var knowledgeModelNudge: String? {
        guard let provider = settings.knowledgeProvider else { return nil }
        return MeetingGenerateEmptyState.modelNudge(provider: provider, model: settings.knowledgeModel(for: provider))
    }

    /// True while a tab-initiated compile is anywhere before the worker —
    /// the progress row shows its first phase until real progress arrives.
    @State private var updateInFlight = false
    @State private var compileTask: Task<Void, Never>?

    /// Placeholder used between the tap and the worker's first phase report.
    private var pendingProgress: KnowledgeCompilationProgress {
        KnowledgeCompilationProgress(startedAt: updateStartedAt,
                                     providerLabel: settings.knowledgeProvider?.displayName ?? "",
                                     modelLabel: settings.knowledgeProvider.map { settings.knowledgeModel(for: $0) } ?? "")
    }

    private func updateKnowledge() {
        compileTask?.cancel()
        compileTask = Task { await updateKnowledgeRun() }
    }

    /// Forced explicit recompile — the failure reason lands on the
    /// coordinator's `lastExplicitFailure`, the count on its result note.
    private func updateKnowledgeRun() async {
        updateStartedAt = Date()
        updateInFlight = true
        defer { updateInFlight = false }
        let outcome = await coordinator.compile(meetingID: meeting.id, trigger: .explicit, force: true)
        if outcome != .deferred { onRefresh() }
        if let problem = lastUpdateProblem {
            AccessibilityNotification.Announcement(problem.reason).post()
        } else if coordinator.lastStoppedUpdateMeetingID == meeting.id {
            AccessibilityNotification.Announcement(stoppedMessage).post()
        } else if outcome == .completed, let result = coordinator.result(for: meeting.id) {
            AccessibilityNotification.Announcement(resultHeadline(result)).post()
        }
    }
}

/// One fact row: the plain claim sentence (tap → the subject's page in the
/// Knowledge reader), an optional non-plain tag, then the quote with a `[m:ss]`
/// seek chip.
private struct MeetingFactRow: View {
    let entry: KnowledgeWikiPage.Entry
    let onOpen: () -> Void
    let onSeek: (UUID, TimeInterval) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onOpen) {
                Text(verbatim: MeetingKnowledgeClaimPresentation.sentence(entry))
                    .font(Theme.body).foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("knowledge.openEntity")
            if let tag {
                Text(tag)
                    .font(Theme.caption2Emphasized).foregroundStyle(Theme.textSecondary)
            }
            if let evidence = entry.fact.source.evidence.first {
                HStack(alignment: .top, spacing: 8) {
                    Text(verbatim: evidence.quote)
                        .font(Theme.footnote).italic().foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("knowledge.quote")
                    Button {
                        onSeek(evidence.recordingID, TimeInterval(evidence.startMs) / 1_000)
                    } label: {
                        Text(verbatim: "[\((TimeInterval(evidence.startMs) / 1_000).clockDisplay)]")
                            .font(Theme.caption).monospacedDigit()
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.fill, in: Capsule())
                            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("knowledge.browser.play", comment: "Play from this passage"))
                    .accessibilityIdentifier("knowledge.seek")
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    /// Non-plain assertions only: a tentative/inferred modality tag and a
    /// "Negated" tag — a reported positive fact carries no badge.
    private var tag: String? {
        var parts: [String] = []
        if KnowledgeTemporalReducer.tentative.contains(entry.fact.qualifiers.modality)
            || entry.fact.qualifiers.modality == .inferred {
            parts.append(NSLocalizedString("knowledge.modality." + entry.fact.qualifiers.modality.rawValue, comment: "Claim modality"))
        }
        if entry.fact.qualifiers.polarity == .negative {
            parts.append(NSLocalizedString("detail.knowledge.negated", comment: "Negated claim"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Explains why an update stopped and exposes the relevant recovery action.
private struct KnowledgeUpdateProblemRow: View {
    let title: String
    let reason: String
    let action: (() -> Void)?
    let opensSettings: Bool
    let blocked: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
                Text(reason).font(Theme.footnote).foregroundStyle(blocked ? Theme.textSecondary : Theme.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action: action) {
                    Image(systemName: opensSettings ? "gearshape" : "arrow.clockwise")
                        .font(Theme.bodyEmphasized).foregroundStyle(Theme.ink)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(opensSettings ? NSLocalizedString("settings.title", comment: "Settings")
                    : NSLocalizedString("detail.try_again", comment: "Try again"))
                .accessibilityIdentifier(opensSettings ? "knowledge.update.settings" : "knowledge.retry")
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("knowledge.update.problem")
    }
}
