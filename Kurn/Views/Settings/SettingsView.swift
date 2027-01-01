//
//  SettingsView.swift
//  Kurn
//
//  The Settings hub. This screen used to be one flat `Form` with twelve stacked
//  sections — providers, the whole recognition pipeline, summaries, tags, search,
//  templates, recording, diagnostics, storage, models and about — which meant a
//  long undifferentiated scroll that mixed unrelated decisions.
//
//  It is now a short list of destinations grouped by subject, each pushing a
//  focused screen in `Views/Settings/`. What stays here is what has to: the
//  destructive reset. Key status and the provider-selection invariants live in
//  `AppSettings.credentials` / `AppSettings+ProviderSelection.swift`.
//

import SwiftData
import KurnCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) var settings
    @Environment(\.modelContext) var modelContext
    @Environment(\.dismiss) var dismiss
    /// Optional: Settings also renders in the security cover window, which
    /// does not inject the transcription coordinator.
    @Environment(TranscriptionCoordinator.self) var transcription: TranscriptionCoordinator?
    @Environment(ChatConversationHost.self) var chatConversations: ChatConversationHost?

    /// The FluidAudio download state shared by the Transcription, Live transcription and
    /// Storage screens. Owned by `KurnApp` rather than here: the diarization
    /// models are also offered from a meeting's transcript, and a second
    /// controller would track a download this one knows nothing about.
    @Environment(ModelDownloadController.self) private var downloads

    @State var showingDeleteConfirm = false
    /// Set when "Delete all data" fails to erase the store, so the failure
    /// surfaces instead of the wipe silently doing nothing.
    @State var dataError: AppError?

    /// "N providers" is read through `settings.configuredProviders`, which
    /// already re-derives on any key change via `credentials`.
    private var providerCount: Int { settings.configuredProviders.count }

    /// The used-space figure shown as the Storage row's value — the same
    /// number the Storage screen computes for "Audio usage".
    @State private var storageUsed = ""
    /// Health is one level down, under Support, so its row says when a
    /// recording is waiting to be recovered.
    @State private var hasAudioToRecover = false

    var body: some View {
        Form {
            Section {
                SettingsHubLink(PrivacyCloudCopy.text("title"), systemImage: "lock.shield",
                                identifier: "settings.link.privacyCloud") {
                    PrivacyCloudSettingsView()
                }
                SettingsHubLink(
                    NSLocalizedString("settings.providers", comment: "AI Providers"),
                    systemImage: "cpu",
                    value: providerCount > 0 ? "\(providerCount)" : nil,
                    identifier: "settings.link.providers"
                ) {
                    ProvidersSettingsView()
                }
            }

            Section {
                SettingsHubLink(
                    NSLocalizedString("settings.recording", comment: "Recording"),
                    systemImage: "mic",
                    identifier: "settings.link.recording"
                ) {
                    RecordingSettingsView()
                }
                SettingsHubLink(
                    NSLocalizedString("settings.transcription", comment: "Transcription"),
                    systemImage: "waveform",
                    value: TranscriptionPreset.current(settings: settings)?.title
                        ?? NSLocalizedString("settings.preset.custom", comment: "Custom preset"),
                    identifier: "settings.link.transcription"
                ) {
                    TranscriptionSettingsView()
                }
            } header: {
                Text(NSLocalizedString("settings.group.capture", comment: "Capture group"))
            }

            Section {
                SettingsHubLink(
                    NSLocalizedString("settings.summary", comment: "Summary"),
                    systemImage: "sparkles",
                    identifier: "settings.link.summary"
                ) {
                    SummarySettingsView()
                }
                SettingsHubLink(
                    KnowledgeSettingsCopy.text("title"),
                    systemImage: "book",
                    value: settings.knowledgeEnabled
                        ? NSLocalizedString("common.on", comment: "On")
                        : NSLocalizedString("common.off", comment: "Off"),
                    identifier: "settings.link.knowledge"
                ) {
                    KnowledgeSettingsView()
                }
                SettingsHubLink(
                    NSLocalizedString("settings.read_aloud.title", comment: "Read Aloud"),
                    systemImage: "speaker.wave.2",
                    identifier: "settings.link.readAloud"
                ) {
                    ReadAloudSettingsView()
                }
            } header: {
                Text(NSLocalizedString("settings.group.intelligence", comment: "Intelligence group"))
            }

            Section {
                SettingsHubLink(
                    NSLocalizedString("settings.search_and_tags.title", comment: "Search & tags"),
                    systemImage: "magnifyingglass",
                    identifier: "settings.link.searchAndTags"
                ) {
                    SearchAndTagsSettingsView()
                }
                SettingsHubLink(
                    NSLocalizedString("settings.storage", comment: "Storage"),
                    systemImage: "internaldrive",
                    value: storageUsed.isEmpty ? nil : storageUsed,
                    identifier: "settings.link.storage"
                ) {
                    StorageSettingsView()
                }
            } header: {
                Text(NSLocalizedString("settings.group.library", comment: "Library group"))
            }

            Section {
                SettingsHubLink(
                    NSLocalizedString("settings.support.title", comment: "Support"),
                    systemImage: "lifepreserver",
                    needsAttention: hasAudioToRecover,
                    identifier: "settings.link.support"
                ) {
                    SupportSettingsView()
                }
                SettingsHubLink(
                    NSLocalizedString("settings.about", comment: "About Kurn"),
                    systemImage: "heart",
                    identifier: "settings.link.about"
                ) {
                    AboutSettingsView()
                }
            } header: {
                Text(NSLocalizedString("settings.group.system", comment: "System group"))
            }

            Section {
                Button(role: .destructive) { showingDeleteConfirm = true } label: {
                    Text(NSLocalizedString("settings.delete_all", comment: "Delete All Data"))
                }
                .confirmationDialog(
                    NSLocalizedString("settings.delete_all.confirm", comment: "Confirm delete all"),
                    isPresented: $showingDeleteConfirm,
                    titleVisibility: .visible
                ) {
                    Button(NSLocalizedString("settings.delete_all", comment: "Delete All Data"), role: .destructive) {
                        Task { await authorizeAndDeleteAllData(removingKeys: false) }
                    }
                    if settings.hasStoredKeys {
                        Button(
                            NSLocalizedString("settings.delete_all.with_keys", comment: "Delete all data and API keys"),
                            role: .destructive
                        ) {
                            Task { await authorizeAndDeleteAllData(removingKeys: true) }
                        }
                    }
                    Button(NSLocalizedString("common.cancel", comment: "Cancel"), role: .cancel) {}
                } message: {
                    Text(deleteAllMessage)
                }
            }
        }
        .navigationTitle(NSLocalizedString("settings.title", comment: "Settings"))
        .navigationBarTitleDisplayMode(.large)
        .environment(downloads)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(NSLocalizedString("common.done", comment: "Done")) { dismiss() }
            }
        }
        .task {
            storageUsed = AudioFileStore.formattedSize(AudioFileStore.totalAudioBytes())
            hasAudioToRecover = await HealthRecoveryAggregation.hasAudioToRecover(in: modelContext)
        }
        // Key writes re-apply this themselves (`AppSettings.credentials`);
        // running it on appear also catches what no write announces, such as
        // the on-device model becoming unavailable.
        .onAppear { settings.ensureProviderSelectionsAreUsable() }
        .errorAlert($dataError)
    }

    private var deleteAllMessage: String {
        let message = NSLocalizedString("settings.delete_all.message", comment: "")
        guard settings.hasStoredKeys else { return message }
        return message + "\n\n" + NSLocalizedString("settings.delete_all.keys_note", comment: "API keys are kept unless chosen")
    }
}

// The section screens live in `Views/Settings/`; the shared provider helpers and
// the destructive reset live in an `extension SettingsView` in
// `SettingsSections.swift`. `ProviderRow`, `ProviderEditor`, `AddProviderView`,
// `SummaryModelPicker` are in `SettingsProviderViews.swift`; `ModelDownloadAlerts`
// and `ModelDownloadProgressRow` in `ModelDownloadAlerts.swift`.
