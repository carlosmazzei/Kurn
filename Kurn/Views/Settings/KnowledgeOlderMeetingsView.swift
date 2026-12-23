import KurnCore
import KurnKnowledge
import SwiftData
import SwiftUI

/// Settings → Knowledge → "Process older meetings": the explicit, previewed batch (K2.7) on its own screen, so each step —
/// choose, preview, start, follow progress — reads top to bottom with its result beside the button that caused it.
struct KnowledgeOlderMeetingsView: View {
    @Environment(AppSettings.self) private var settings
    @Query(sort: \Meeting.createdAt, order: .reverse) private var allMeetings: [Meeting]
    let management: KnowledgeSettingsCoordinator
    @State private var sourceIDs: Set<UUID> = []
    @State private var showingSources = false
    @State private var rebuild = false
    @State private var model = KnowledgeSettingsViewModel()
    @State private var action: PendingAction?
    @State private var confirming = false
    @State private var confirmingAll = false

    private struct PendingAction: Hashable {
        let id = UUID()
        let action: KnowledgeSettingsViewModel.SettingsAction
    }

    private var isRunning: Bool { management.batch?.isActive == true }
    /// Every meeting in the Knowledge scope with a transcript, newest first: the candidates "all missing" goes through.
    private var allCandidates: [Meeting] {
        allMeetings.filter { meeting in
            settings.knowledgeControls?.allows(meeting.id) == true && meeting.recordings.contains { $0.transcript != nil }
        }
    }
    private var canAct: Bool { settings.knowledgeEnabled && !sourceIDs.isEmpty && !model.isBusy && !isRunning }

    var body: some View {
        @Bindable var presentation = model
        Group {
            if let controls = settings.knowledgeControls {
                form(controls)
            } else {
                ContentUnavailableView(KnowledgeSettingsCopy.text("unreadable"), systemImage: "exclamationmark.triangle")
            }
        }
        .navigationTitle(KnowledgeSettingsCopy.text("older_link"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingSources) {
            let allowed = allMeetings.filter { settings.knowledgeControls?.allows($0.id) == true }
            KnowledgeMeetingSelectionView(selectedIDs: sourceIDs, allowedIDs: allowed.map(\.id), meetings: allowed) {
                sourceIDs = $0; showingSources = false
            }
        }
        .task(id: action) {
            guard let action else { return }
            await model.perform(action.action, meetingIDs: sourceIDs, rebuild: rebuild, settings: settings,
                operations: .init(preview: { try await management.preview(meetingIDs: $0, rebuild: $1) },
                    coverage: { try await management.coverage(meetingIDs: $0) }, pages: { try await management.rebuildPages(meetingIDs: $0) }))
        }
        .onChange(of: sourceIDs) { _, _ in invalidate() }
        .onChange(of: rebuild) { _, _ in invalidate() }
        .onChange(of: settings.knowledgeEnabled) { _, _ in invalidate() }
        .onChange(of: settings.knowledgeControls) { _, _ in
            sourceIDs = Set(sourceIDs.filter { settings.knowledgeControls?.allows($0) == true }); invalidate()
        }
        .onDisappear { invalidate() }
        .errorAlert($presentation.error)
        .kurnDialog(
            isPresented: $confirming,
            iconSystemName: "books.vertical",
            iconTint: Theme.info,
            title: KnowledgeSettingsCopy.text("confirm"),
            message: costText,
            primaryTitle: KnowledgeSettingsCopy.text("start"),
            primaryAction: { if let plan = model.plan { management.start(plan) } },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .kurnDialog(
            isPresented: $confirmingAll,
            iconSystemName: "books.vertical",
            iconTint: Theme.info,
            title: KnowledgeSettingsCopy.text("all_confirm"),
            message: costText + " " + KnowledgeSettingsCopy.text("all_detail"),
            primaryTitle: KnowledgeSettingsCopy.text("start"),
            primaryAction: {
                let candidates = allCandidates
                management.startAllMissing(meetingIDs: candidates.map(\.id),
                    titles: Dictionary(candidates.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first }))
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .task { management.resumeBatch() }
    }

    private func form(_ controls: KnowledgeControls) -> some View {
        Form {
            KnowledgeBackfillBatchSection(management: management)
            if !isRunning { allMissingSection(controls) }
            Section {
                Button { showingSources = true } label: { Label(KnowledgeSettingsCopy.text("choose"), systemImage: "checklist") }
                    .accessibilityIdentifier("knowledge.settings.choose")
                    .disabled(!settings.knowledgeEnabled || isRunning)
                LabeledContent(KnowledgeSettingsCopy.text("selected_label"), value: "\(sourceIDs.count)")
                Toggle(KnowledgeSettingsCopy.text("recompile"), isOn: $rebuild)
                    .disabled(isRunning)
            } header: {
                Text(KnowledgeSettingsCopy.text("step_choose"))
            } footer: {
                Text(KnowledgeSettingsCopy.text("selection_detail") + " " + KnowledgeSettingsCopy.text("recompile_detail"))
            }
            Section {
                actionButton("preview", .preview, systemImage: "eye")
                    .accessibilityIdentifier("knowledge.settings.preview")
            } header: {
                Text(KnowledgeSettingsCopy.text("step_preview"))
            } footer: {
                Text(sourceIDs.isEmpty ? KnowledgeSettingsCopy.text("choose_first") : KnowledgeSettingsCopy.text("preview_detail"))
            }
            if let plan = model.plan { planSection(plan, controls: controls) }
            Section {
                actionButton("coverage", .coverage, systemImage: "chart.bar")
                actionButton("pages", .pages, systemImage: "doc.richtext")
                if model.pagesRebuilt {
                    Label(KnowledgeSettingsCopy.text("pages_done"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.success)
                        .accessibilityIdentifier("knowledge.settings.pages_done")
                }
            } header: {
                Text(KnowledgeSettingsCopy.text("step_other"))
            } footer: {
                Text(KnowledgeSettingsCopy.text("pages_detail"))
            }
            if let coverage = model.coverage { KnowledgeCoverageSection(report: coverage.report) }
        }
    }

    /// A row that says it is working: its own spinner replaces the silent wait the buttons used to give.
    private func actionButton(_ key: String, _ kind: KnowledgeSettingsViewModel.SettingsAction, systemImage: String) -> some View {
        Button { action = .init(action: kind) } label: {
            HStack {
                Label(KnowledgeSettingsCopy.text(key), systemImage: systemImage)
                Spacer()
                if model.runningAction == kind { ProgressView() }
            }
        }
        .disabled(!canAct)
    }

    private func planSection(_ plan: KnowledgeBackfillPlan, controls: KnowledgeControls) -> some View {
        Section {
            ForEach(plan.read.sources) { source in
                VStack(alignment: .leading) {
                    Text(verbatim: source.title)
                    Text(KnowledgeSettingsCopy.text(source.segments == 0 ? "no_transcript" : (source.isCurrent ? "current" : "needs_work")))
                        .foregroundStyle(.secondary)
                }
            }
            Text(String(format: KnowledgeSettingsCopy.text("planned"), plan.pending.count))
                .accessibilityIdentifier("knowledge.settings.plan")
            Text(costText)
            if plan.requiresRebuild { Text(KnowledgeSettingsCopy.text("recompile_required")) }
            let canStart = !plan.pending.isEmpty && !plan.requiresRebuild && !controls.isPaused && management.canCompile && !isRunning
            Button { confirming = true } label: {
                Text(KnowledgeSettingsCopy.text("start"))
                    .foregroundStyle(canStart ? Theme.onInk : Theme.textPrimary)
            }
            .inkProminent()
            .disabled(!canStart)
            .accessibilityIdentifier("knowledge.settings.start")
            if controls.isPaused { Text(KnowledgeSettingsCopy.text("paused_hint")) }
            if !management.canCompile { Text(OnDeviceModelAvailability.unavailableReason ?? KnowledgeSettingsCopy.text("unavailable")) }
        } header: {
            Text(KnowledgeSettingsCopy.text("step_start"))
        }
    }

    /// One button for the whole library: no picking, no preview, current meetings passed over as the batch reaches them.
    private func allMissingSection(_ controls: KnowledgeControls) -> some View {
        Section {
            Button { confirmingAll = true } label: {
                Label(String(format: KnowledgeSettingsCopy.text("all_button"), allCandidates.count), systemImage: "square.stack.3d.down.forward")
            }
            .disabled(!settings.knowledgeEnabled || allCandidates.isEmpty || controls.isPaused || !management.canCompile)
            .accessibilityIdentifier("knowledge.settings.all_missing")
        } header: {
            Text(KnowledgeSettingsCopy.text("all_header"))
        } footer: {
            Text(KnowledgeSettingsCopy.text("all_detail"))
        }
    }

    private var costText: String {
        guard let provider = settings.knowledgeProvider, provider.kind != .appleOnDevice else {
            return KnowledgeSettingsCopy.text("local_cost")
        }
        return String(format: KnowledgeSettingsCopy.text("cloud_cost"), provider.displayName)
    }

    private func invalidate() { action = nil; model.invalidate() }
}
