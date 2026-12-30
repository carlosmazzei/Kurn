//
//  HealthRecoveryView.swift
//  Kurn
//
//  H9 PR 23: a single "repair surface, not analytics" screen aggregating six
//  conditions already tracked individually elsewhere in the app — pending
//  capture recovery, quarantined audio, degraded transcripts, failed/deferred
//  transcription jobs, corrupt on-device models, and recent failure codes —
//  so a user doesn't have to know which of six different screens to check.
//  Every action here calls the exact same recovery function its per-item
//  counterpart already does (`RecordingRecovery.retryRecovery`,
//  `RecordingQuarantine.recover`/`.delete`, `TranscriptionCoordinator
//  .retryCorrection`/`.startTranscription`, `ModelDownloadController
//  .deleteModel`) rather than reimplementing recovery logic — this screen
//  only aggregates and dispatches.
//

import SwiftUI
import SwiftData
import KurnCore

struct HealthRecoveryView: View {
    // Not `private` — `HealthRecoveryView+Sections.swift` (split out to keep
    // this file under SwiftLint's type-length warning) reads/calls these.
    @Environment(\.modelContext) var modelContext
    @Environment(AppSettings.self) var settings
    @Environment(TranscriptionCoordinator.self) private var sharedTranscription
    @Environment(ModelDownloadController.self) var downloads
    @Environment(\.providerCircuitBreaker) var circuitBreaker

    var transcription: TranscriptionCoordinator? { sharedTranscription }

    typealias DegradedItem = HealthRecoveryAggregation.DegradedItem

    @State var recoveryNeeded: [Recording] = []
    @State var stalledTranscriptions: [Recording] = []
    @State var degraded: [DegradedItem] = []
    @State var quarantineItems: [QuarantinedRecording] = []
    @State var corruptModels: [ModelStore.InstalledModel] = []
    @State var blockedProviders: [String] = []
    @State var recentFailures: [ReliabilityEvent] = []

    @State var selectedMeeting: Meeting?
    @State var actionError: AppError?
    @State var pendingQuarantineDeletion: QuarantinedRecording?
    @State var quarantineShareItem: ShareItem?

    /// Total open items across every check — the status card's count line.
    var issueCount: Int {
        recoveryNeeded.count + stalledTranscriptions.count + degraded.count
            + quarantineItems.count + corruptModels.count + blockedProviders.count
            + recentFailures.count
    }

    var isEmpty: Bool {
        HealthRecoveryAggregation.isEmpty(
            recoveryNeeded: recoveryNeeded,
            stalledTranscriptions: stalledTranscriptions,
            degraded: degraded,
            quarantineItems: quarantineItems,
            corruptModels: corruptModels,
            blockedProviders: blockedProviders,
            recentFailures: recentFailures
        )
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: Theme.Spacing.m) {
                    Image(systemName: isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                        .font(Theme.title)
                        .foregroundStyle(isEmpty ? Theme.success : Theme.warning)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text(isEmpty
                             ? NSLocalizedString("health.all_clear", comment: "Nothing needs attention")
                             : NSLocalizedString("health.needs_attention", comment: "Needs attention"))
                            .font(Theme.subheadlineEmphasized)
                        Text(isEmpty
                             ? NSLocalizedString("health.all_clear_detail", comment: "All checks pass")
                             : String(format: NSLocalizedString("health.issues_count", comment: "N items"), issueCount))
                            .font(Theme.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.vertical, Theme.Spacing.xs)
                .accessibilityIdentifier(isEmpty ? "health.all_clear" : "health.needs_attention")
            }
            if !isEmpty {
                recoverySection
                stalledSection
                degradedSection
                quarantineSection
                modelsSection
                blockedProvidersSection
                eventsSection
            }
        }
        .accessibilityIdentifier("health.list")
        .navigationTitle(NSLocalizedString("health.title", comment: "Health & Recovery"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            downloads.refreshInstalledModels()
            await refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: ProviderCircuitBreaker.didChange).receive(on: RunLoop.main)) { _ in
            Task { await refresh() }
        }
        .navigationDestination(item: $selectedMeeting) { meeting in
            MeetingDetailView(meeting: meeting)
        }
        .errorAlert($actionError, offersRecovery: false)
        .sheet(item: $quarantineShareItem) { item in
            ActivityView(items: item.urls)
        }
        .kurnDialog(
            isPresented: Binding(
                get: { pendingQuarantineDeletion != nil },
                set: { if !$0 { pendingQuarantineDeletion = nil } }
            ),
            iconSystemName: "trash.fill",
            iconTint: Theme.destructive,
            title: NSLocalizedString("quarantine.delete_confirm", comment: "Confirm quarantine delete"),
            message: NSLocalizedString("quarantine.delete_message", comment: "Deleting is permanent"),
            primaryTitle: NSLocalizedString("common.delete", comment: "Delete"),
            primaryRole: .destructive,
            primaryAction: {
                if let item = pendingQuarantineDeletion {
                    RecordingQuarantine.delete(item)
                    Task { await refresh() }
                }
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .kurnDialog(
            isPresented: Binding(
                get: { downloads.pendingModelDeletion != nil },
                set: { if !$0 { downloads.pendingModelDeletion = nil } }
            ),
            iconSystemName: "trash.fill",
            iconTint: Theme.destructive,
            title: NSLocalizedString("settings.models.delete_confirm", comment: "Confirm delete model"),
            message: NSLocalizedString("settings.models.delete_message", comment: "Re-download later"),
            primaryTitle: NSLocalizedString("settings.models.delete", comment: "Delete model"),
            primaryRole: .destructive,
            primaryAction: {
                if let model = downloads.pendingModelDeletion {
                    downloads.deleteModel(model, settings: settings)
                    Task { await refresh() }
                }
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
    }

    // MARK: - Actions

    func openMeeting(for recording: Recording) {
        selectedMeeting = recording.meeting
    }

    func retryCaptureRecovery(_ recording: Recording) {
        Task {
            if let error = await RecordingRecovery.retryRecovery(for: recording, context: modelContext) {
                actionError = error
            }
            await refresh()
        }
    }

    func retryTranscription(_ recording: Recording) {
        guard let transcription, let meeting = recording.meeting else { return }
        transcription.resetAutomaticResumeBudget(for: recording)
        transcription.startTranscription(recording, language: meeting.language, config: settings.pipelineConfiguration)
    }

    func retryCorrection(_ recording: Recording) {
        guard let transcription, let meeting = recording.meeting else { return }
        transcription.retryCorrection(recording, language: meeting.language, config: settings.pipelineConfiguration)
    }

    func recoverQuarantined(_ item: QuarantinedRecording) {
        if let error = RecordingQuarantine.recover(item, context: modelContext) {
            actionError = error
            return
        }
        Task { await refresh() }
    }

    func exportQuarantined(_ item: QuarantinedRecording) {
        do {
            quarantineShareItem = ShareItem(urls: [try RecordingQuarantine.exportURL(for: item)])
        } catch {
            actionError = .audioError(error.localizedDescription)
        }
    }

    /// Clears a provider's stuck circuit directly, without the user needing
    /// to re-save its config just to touch the reset path in
    /// `ProvidersSettingsView`. The next automatic wiki/AI-title attempt for
    /// that provider decides for itself whether the underlying problem is
    /// actually fixed — this only lifts the block guarding against retrying.
    func retryProvider(_ providerID: String) {
        Task {
            await circuitBreaker.reset(providerID: providerID)
            await refresh()
        }
    }

    /// A blocked provider's display name where it's still configured, or the
    /// raw id (e.g. a provider since deleted) as a legible fallback.
    func providerDisplayName(for providerID: String) -> String {
        settings.providers.first { $0.id == providerID }?.displayName ?? providerID
    }

    // MARK: - Loading

    func refresh() async {
        recoveryNeeded = (try? modelContext.fetch(HealthRecoveryAggregation.recoveryNeededDescriptor())) ?? []
        stalledTranscriptions = (try? modelContext.fetch(
            HealthRecoveryAggregation.stalledTranscriptionsDescriptor()
        )) ?? []

        let allTranscripts = (try? modelContext.fetch(FetchDescriptor<Transcript>())) ?? []
        degraded = HealthRecoveryAggregation.degradedItems(in: allTranscripts)

        quarantineItems = await Task.detached(priority: .utility) {
            RecordingQuarantine.items()
        }.value

        corruptModels = HealthRecoveryAggregation.corruptModels(in: downloads.installedModels)

        blockedProviders = await circuitBreaker.blockedProviderIDs()

        recentFailures = HealthRecoveryAggregation.recentFailures(
            in: ReliabilityEventStore.recentEvents(limit: HealthRecoveryAggregation.recentFailureWindow)
        )
    }
}
