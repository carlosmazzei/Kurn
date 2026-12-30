import KurnCore
import KurnKnowledge
import SwiftData
import SwiftUI

struct KnowledgeSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Query(sort: \Meeting.createdAt, order: .reverse) private var allMeetings: [Meeting]
    @Environment(KnowledgeSettingsCoordinator.self) private var management: KnowledgeSettingsCoordinator?
    @Environment(KnowledgeDeletionCoordinator.self) private var deletion: KnowledgeDeletionCoordinator?
    @State private var model = KnowledgeSettingsViewModel()
    @State private var resetting = false
    @State private var deleting = false
    @State private var pendingCloudProvider: AIProvider?

    var body: some View {
        @Bindable var presentation = model
        Group {
            if let management, let controls = settings.knowledgeControls {
                form(controls, management: management)
            } else if management != nil {
                ContentUnavailableView {
                    Label(KnowledgeSettingsCopy.text("unreadable"), systemImage: "exclamationmark.triangle")
                } actions: { Button(KnowledgeSettingsCopy.text("reset")) { resetting = true } }
            } else {
                ContentUnavailableView(KnowledgeSettingsCopy.text("unlock"), systemImage: "lock")
            }
        }
        .navigationTitle(KnowledgeSettingsCopy.text("title"))
        .errorAlert($presentation.error)
        .kurnDialog(
            isPresented: Binding(get: { pendingCloudProvider != nil }, set: { if !$0 { pendingCloudProvider = nil } }),
            iconSystemName: "icloud.and.arrow.up",
            iconTint: Theme.info,
            title: KnowledgeSettingsCopy.text("cloud_title"),
            message: String(format: KnowledgeSettingsCopy.text("cloud_message"), pendingCloudProvider?.displayName ?? "",
                            PrivacyCloudCopy.host(of: pendingCloudProvider?.baseURLString ?? "")),
            primaryTitle: KnowledgeSettingsCopy.text("cloud_allow"),
            primaryAction: {
                guard let provider = pendingCloudProvider else { return }
                pendingCloudProvider = nil
                Task { await allowCloud(provider) }
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .kurnDialog(
            isPresented: $resetting,
            iconSystemName: "arrow.counterclockwise",
            iconTint: Theme.warning,
            title: KnowledgeSettingsCopy.text("reset"),
            message: KnowledgeSettingsCopy.text("reset_detail"),
            primaryTitle: KnowledgeSettingsCopy.text("reset"),
            primaryRole: .destructive,
            primaryAction: { do { try settings.resetKnowledgeControls() } catch { model.reportError() } },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .kurnDialog(
            isPresented: $deleting,
            iconSystemName: "exclamationmark.triangle.fill",
            iconTint: Theme.destructive,
            title: KnowledgeSettingsCopy.text("delete"),
            message: KnowledgeSettingsCopy.text("delete_detail"),
            primaryTitle: KnowledgeSettingsCopy.text("delete"),
            primaryRole: .destructive,
            primaryAction: { Task { await deleteCorpus() } },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
    }

    /// Destroying derived content re-authenticates like "Delete all data".
    private func deleteCorpus() async {
        guard let deletion else { return }
        await model.deleteCorpus(authorize: {
            switch await SensitiveActionAuthorizer().authorize(requireAuth: settings.requireAuthForRecordings) {
            case .authorized: return true
            case .cancelled: return false
            case .denied(let error): model.error = error; return false
            }
        }, delete: { try await deletion.deleteCorpus() })
    }

    private func form(_ controls: KnowledgeControls, management: KnowledgeSettingsCoordinator) -> some View {
        let status = KnowledgeSettingsStatus(enabled: settings.knowledgeEnabled, controls: controls, progress: management.progress)
        return Form {
            Section {
                Toggle(KnowledgeSettingsCopy.text("enable"), isOn: Binding(get: { settings.knowledgeEnabled }, set: { settings.knowledgeEnabled = $0 }))
                    .accessibilityIdentifier("knowledge.settings.enabled")
                HStack(spacing: Theme.Spacing.group) {
                    Label(status.text, systemImage: status.systemImage)
                        .foregroundStyle(status == .off ? Theme.textSecondary : Theme.textPrimary)
                    if status.isRunning { Spacer(); ProgressView() }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("knowledge.settings.status")
            } footer: { Text(KnowledgeSettingsCopy.text("wiki_about")) }
            Section {
                Toggle(KnowledgeSettingsCopy.text("automatic"), isOn: binding(controls, \.automaticCompilation))
                    .disabled(!settings.knowledgeEnabled).accessibilityIdentifier("knowledge.settings.automatic")
                Toggle(KnowledgeSettingsCopy.text("pause"), isOn: binding(controls, \.isPaused))
                    .disabled(!settings.knowledgeEnabled).accessibilityIdentifier("knowledge.settings.paused")
            } header: {
                Text(KnowledgeSettingsCopy.text("section_new"))
            } footer: { Text(KnowledgeSettingsCopy.text("automatic_detail")) }
            Section {
                Picker(KnowledgeSettingsCopy.text("provider"), selection: Binding(
                    get: { controls.providerID },
                    set: { id in choose(id, controls: controls) }
                )) {
                    ForEach(knowledgeProviders) { Text(verbatim: $0.displayName).tag($0.id) }
                }
                .accessibilityIdentifier("knowledge.settings.provider")
                if let provider = settings.knowledgeProvider, provider.kind != .appleOnDevice { modelRows(provider) }
            } header: {
                Text(KnowledgeSettingsCopy.text("section_write"))
            } footer: {
                if settings.knowledgeProvider?.kind != .appleOnDevice { Text(KnowledgeSettingsCopy.text("model_detail")) }
            }
            Section {
                NavigationLink {
                    KnowledgeScopeSettingsView(controls: controls)
                } label: {
                    LabeledContent(KnowledgeSettingsCopy.text("scope"), value: scopeValue(controls))
                }
                .accessibilityIdentifier("knowledge.settings.scope")
                NavigationLink {
                    KnowledgeOlderMeetingsView(management: management)
                } label: {
                    Label(KnowledgeSettingsCopy.text("older_link"), systemImage: "clock.arrow.circlepath")
                }
                .disabled(!settings.knowledgeEnabled)
                .accessibilityIdentifier("knowledge.settings.older")
            } header: {
                Text(KnowledgeSettingsCopy.text("section_meetings"))
            } footer: { Text(KnowledgeSettingsCopy.text("older_detail")) }
            KnowledgeLibraryStatusSection()
            Section {
                Toggle(KnowledgeSettingsCopy.text("auto_links"), isOn: Binding(
                    get: { settings.knowledgeAutomaticExactLinks }, set: { settings.knowledgeAutomaticExactLinks = $0 }))
                    .disabled(!settings.knowledgeEnabled)
                    .accessibilityIdentifier("knowledge.settings.auto_links")
                    .tint(Theme.link)
                Toggle(KnowledgeSettingsCopy.text("export"), isOn: Binding(get: { settings.knowledgeExportEnabled },
                                                                           set: { enabled in Task { await setExport(enabled) } }))
                    .disabled(!settings.knowledgeEnabled).accessibilityIdentifier("knowledge.settings.export")
                    .tint(Theme.link)
            } header: {
                Text(KnowledgeSettingsCopy.text("section_more"))
            } footer: {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text(KnowledgeSettingsCopy.text("auto_links_footer"))
                    Text(KnowledgeSettingsCopy.text("export_footer"))
                }
            }
            Section {
                Button(KnowledgeSettingsCopy.text("delete"), role: .destructive) { deleting = true }
                    .disabled(deletion == nil || model.isDeletingCorpus || deletion?.isDeletingCorpus == true
                        || management.progress?.isRunning == true)
                    .accessibilityIdentifier("knowledge.settings.delete")
                if model.isDeletingCorpus { ProgressView() }
                if model.corpusDeleted {
                    Label(KnowledgeSettingsCopy.text("deleted"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.success)
                        .accessibilityIdentifier("knowledge.settings.deleted")
                }
            } footer: { Text(KnowledgeSettingsCopy.text("delete_footer")) }
        }
    }

    /// Knowledge follows the model of summaries and chat until the person gives it one of its own.
    @ViewBuilder
    private func modelRows(_ provider: AIProvider) -> some View {
        Toggle(KnowledgeSettingsCopy.text("same_model"), isOn: Binding(
            get: { !settings.hasOwnKnowledgeModel(for: provider) },
            set: { settings.setKnowledgeModel($0 ? nil : settings.summaryModel(for: provider), for: provider) }
        ))
        .accessibilityIdentifier("knowledge.settings.same_model")
        if settings.hasOwnKnowledgeModel(for: provider) {
            SummaryModelPicker(settings: settings, provider: provider, selection: Binding(
                get: { settings.knowledgeModel(for: provider) },
                set: { settings.setKnowledgeModel($0, for: provider) }
            ))
        }
    }

    /// "3 of 12 meetings" — how much of the library Knowledge may read, on the row that opens the editor.
    private func scopeValue(_ controls: KnowledgeControls) -> String {
        String(format: KnowledgeSettingsCopy.text("scope_value"),
               allMeetings.filter { controls.allows($0.id) }.count, allMeetings.count)
    }

    private func binding(_ controls: KnowledgeControls, _ key: WritableKeyPath<KnowledgeControls, Bool>) -> Binding<Bool> {
        Binding(get: { settings.knowledgeControls?[keyPath: key] ?? false }, set: { value in var next = controls; next[keyPath: key] = value; save(next) })
    }
    /// On-device plus every keyed cloud provider that can generate text with a model set.
    private var knowledgeProviders: [AIProvider] {
        settings.providers.filter {
            $0.kind == .appleOnDevice
                || ($0.supportsSummarization && settings.credentials.hasKey(for: $0) && !settings.knowledgeModel(for: $0).isEmpty)
        }
    }

    /// Letting Knowledge leave the protected store re-authenticates like "Delete all data";
    /// turning export off never needs it.
    private func setExport(_ enabled: Bool) async {
        guard enabled else { settings.knowledgeExportEnabled = false; return }
        switch await SensitiveActionAuthorizer().authorize(requireAuth: settings.requireAuthForRecordings) {
        case .authorized: settings.knowledgeExportEnabled = true
        case .cancelled: return
        case .denied(let error): model.error = error
        }
    }

    /// Redirecting future transcripts off the device re-authenticates like
    /// "Delete all data", so an unlocked library alone is not enough.
    private func allowCloud(_ provider: AIProvider) async {
        switch await SensitiveActionAuthorizer().authorize(requireAuth: settings.requireAuthForRecordings) {
        case .authorized:
            settings.grantCloudConsent(provider, for: .automatic)
            guard let controls = settings.knowledgeControls else { return }
            choose(provider.id, controls: controls)
        case .cancelled: return
        case .denied(let error): model.error = error
        }
    }

    /// A cloud provider without the automatic grant asks first (CLAUDE.md, "Cloud consent").
    private func choose(_ id: String, controls: KnowledgeControls) {
        guard let provider = settings.providers.first(where: { $0.id == id }) else { return }
        guard settings.allowsCloud(provider, for: .automatic) else {
            pendingCloudProvider = provider
            return
        }
        var next = controls
        next.providerID = id
        save(next)
    }

    private func save(_ controls: KnowledgeControls) { do { try settings.saveKnowledgeControls(controls) } catch { model.reportError() } }
}

enum KnowledgeSettingsCopy {
    static func text(_ key: String) -> String { NSLocalizedString("knowledge.settings." + key, comment: "Knowledge settings") }
}
