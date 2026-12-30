//
//  StorageSettingsView.swift
//  Kurn
//
//  What Kurn is using on disk: recorded audio (with the largest meetings called
//  out), reclaimable temp files, the one-shot recording compaction, and the
//  downloaded FluidAudio model groups. Deleting a model group frees its space
//  and turns the matching feature off so it can be re-downloaded on demand.
//
//  The compaction and largest-meetings sections live in
//  `StorageSettingsSections.swift` as an extension, so several members here are
//  non-private — an extension in another file cannot see `private` ones.
//

import KurnCore
import SwiftData
import SwiftUI

struct StorageSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModelDownloadController.self) private var downloads
    @Environment(PlaybackEnhancementViewModel.self) private var enhancement
    @Environment(\.modelContext) private var modelContext

    @State private var storageText = "—"
    /// The stacked usage bar's three segments: audio (originals + enhanced
    /// copies), on-device models, and whatever else the app container holds.
    @State private var usageAudio: Int64 = 0
    @State private var usageModels: Int64 = 0
    @State private var usageOther: Int64 = 0
    /// Free space on the volume, for context next to what Kurn is using.
    @State private var freeSpaceText = "—"
    /// Current estimate of temp files that can be removed by the manual cleanup.
    @State private var cacheCleanupPreview: (files: Int, bytes: Int64) = (0, 0)
    /// Result of the temp-file cleanup (files count + bytes) to show in an alert.
    @State private var cacheCleanupResult: (files: Int, bytes: Int64)?
    @State private var showingClearCacheConfirm = false
    /// Current size of derived enhanced copies that can be reclaimed.
    @State private var enhancedAudioBytes: Int64 = 0
    @State private var showingDeleteEnhancedConfirm = false
    /// Created lazily in `.task` because it needs the environment's model context.
    @State var compaction: RecordingCompactionViewModel?
    @State var showingCompactConfirm = false
    /// Originals preserved by `RecordingQuarantine` instead of deleted.
    @State var quarantineItems: [QuarantinedRecording] = []
    @State var pendingQuarantineDeletion: QuarantinedRecording?
    @State var quarantineShareItem: ShareItem?
    @State var quarantineError: AppError?

    private var compactionResultPresentation: RecordingCompactionPresentation {
        RecordingCompactionPresentation(compaction?.result, formatBytes: AudioFileStore.formattedSize)
    }

    var body: some View {
        Form {
            Section(NSLocalizedString("settings.storage", comment: "Storage")) {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    StorageUsageBar(audio: usageAudio, models: usageModels, other: usageOther)
                    HStack(spacing: Theme.Spacing.m) {
                        legendDot(Theme.ink, NSLocalizedString("settings.storage.audio", comment: "Audio"), usageAudio)
                        legendDot(Theme.textSecondary, NSLocalizedString("settings.models", comment: "On-device models"), usageModels)
                        legendDot(Theme.info, NSLocalizedString("settings.storage.other", comment: "Other"), usageOther)
                    }
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
                }
                .padding(.vertical, Theme.Spacing.xs)
                .accessibilityElement(children: .combine)
                LabeledContent(
                    NSLocalizedString("settings.free_space", comment: "Free space"),
                    value: freeSpaceText
                )
            }
            Section(NSLocalizedString("settings.storage.free_up", comment: "Free up space")) {
                if enhancedAudioBytes > 0 {
                    Button {
                        showingDeleteEnhancedConfirm = true
                    } label: {
                        HStack {
                            Label(
                                NSLocalizedString("settings.storage.enhanced_audio", comment: "Enhanced audio"),
                                systemImage: "trash"
                            )
                            Spacer()
                            Text(AudioFileStore.formattedSize(enhancedAudioBytes))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                Button {
                    Task { @MainActor in
                        cacheCleanupPreview = await loadCacheCleanupPreview()
                        showingClearCacheConfirm = true
                    }
                } label: {
                    HStack {
                        Label(
                            NSLocalizedString("settings.clear_cache", comment: "Clear temporary files"),
                            systemImage: "trash"
                        )
                        Spacer()
                        Text(
                            String(
                                format: NSLocalizedString("settings.clear_cache.preview", comment: "Reclaimable temp space"),
                                AudioFileStore.formattedSize(cacheCleanupPreview.bytes)
                            )
                        )
                        .foregroundStyle(Theme.textSecondary)
                    }
                }
            }

            compactionSection
            largestMeetingsSection
            quarantineSection
            modelsSection
        }
        .accessibilityIdentifier("settings.storage.form")
        .navigationTitle(NSLocalizedString("settings.storage", comment: "Storage"))
        .task {
            if compaction == nil {
                compaction = RecordingCompactionViewModel(modelContext: modelContext)
            }
            compaction?.refresh(targetBitRate: settings.capture.audioQuality.bitRate)
            refreshStorage()
            cacheCleanupPreview = await loadCacheCleanupPreview()
            enhancedAudioBytes = await loadEnhancedAudioBytes()
            quarantineItems = await loadQuarantineItems()
            downloads.refreshInstalledModels()
            // The chart's segments come from the loaded values — recompute
            // after the enhanced-audio and model queries land, not on the
            // numbers captured before them.
            refreshStorage()
        }
        .errorAlert($quarantineError, offersRecovery: false)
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
                    Task { @MainActor in
                        quarantineItems = await loadQuarantineItems()
                        refreshStorage()
                    }
                }
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .errorAlert(Binding(
            get: { compaction?.error },
            set: { compaction?.error = $0 }
        ), offersRecovery: false)
        .errorAlert(Binding(
            get: { enhancement.error },
            set: { enhancement.error = $0 }
        ), offersRecovery: false)
        .kurnDialog(
            isPresented: $showingCompactConfirm,
            iconSystemName: "arrow.down.circle.fill",
            iconTint: Theme.ink,
            title: NSLocalizedString("settings.compact.confirm", comment: "Compact recordings"),
            message: String(
                format: NSLocalizedString("settings.compact.message", comment: "Compaction is irreversible"),
                compaction?.candidateCount ?? 0,
                AudioFileStore.formattedSize(compaction?.estimatedSavings ?? 0)
            ),
            primaryTitle: NSLocalizedString("settings.compact", comment: "Compact recordings"),
            primaryRole: .destructive,
            primaryAction: {
                compaction?.start(targetBitRate: settings.capture.audioQuality.bitRate)
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .kurnDialog(
            isPresented: $showingDeleteEnhancedConfirm,
            iconSystemName: "trash.fill",
            iconTint: Theme.destructive,
            title: NSLocalizedString("settings.storage.enhanced_audio", comment: "Enhanced audio"),
            message: NSLocalizedString(
                "settings.storage.enhanced_audio_message",
                comment: "Delete generated enhanced copies"
            ),
            primaryTitle: NSLocalizedString("settings.storage.enhanced_audio_delete", comment: "Delete Enhanced Audio"),
            primaryRole: .destructive,
            primaryAction: {
                enhancement.deleteAllEnhancedAudio()
                Task { @MainActor in
                    enhancedAudioBytes = await loadEnhancedAudioBytes()
                    refreshStorage()
                }
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .kurnDialog(
            isPresented: Binding(
                get: { compaction?.result != nil },
                set: { if !$0 { compaction?.result = nil } }
            ),
            iconSystemName: compactionResultPresentation.icon,
            iconTint: compactionResultPresentation.isWarning ? Theme.warning : Theme.ink,
            title: compactionResultPresentation.title,
            message: compactionResultPresentation.message,
            primaryTitle: NSLocalizedString("common.ok", comment: "OK"),
            primaryAction: { refreshStorage() }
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
                }
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
        .kurnDialog(
            isPresented: Binding(
                get: { cacheCleanupResult != nil },
                set: { if !$0 { cacheCleanupResult = nil } }
            ),
            iconSystemName: "checkmark.circle.fill",
            iconTint: Theme.ink,
            title: NSLocalizedString("settings.clear_cache.done", comment: "Temporary files cleared"),
            message: cacheCleanupResult.map { result in
                String(
                    format: NSLocalizedString("settings.clear_cache.result", comment: "Cache cleared result"),
                    result.files,
                    AudioFileStore.formattedSize(result.bytes)
                )
            } ?? "",
            primaryTitle: NSLocalizedString("common.ok", comment: "OK"),
            primaryAction: {}
        )
        .kurnDialog(
            isPresented: $showingClearCacheConfirm,
            iconSystemName: "trash.fill",
            iconTint: Theme.destructive,
            title: NSLocalizedString("settings.clear_cache.confirm", comment: "Clear temporary files"),
            message: String(
                format: NSLocalizedString("settings.clear_cache.message", comment: "Clear cache message"),
                cacheCleanupPreview.files,
                AudioFileStore.formattedSize(cacheCleanupPreview.bytes)
            ),
            primaryTitle: NSLocalizedString("settings.clear_cache", comment: "Clear temporary files"),
            primaryRole: .destructive,
            primaryAction: {
                Task {
                    let result = await Task.detached(priority: .utility) {
                        TempFileCleaner.forceCleanup()
                    }.value
                    cacheCleanupResult = result
                    refreshStorage()
                    cacheCleanupPreview = await loadCacheCleanupPreview()
                }
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
    }

    /// Downloaded on-device models the user can inspect and remove. Only groups
    /// actually present on disk are listed; unassociated FluidAudio folders show
    /// up as a separate entry.
    @ViewBuilder
    private var modelsSection: some View {
        Section {
            if downloads.installedModels.isEmpty {
                Text(NSLocalizedString("settings.models.none", comment: "No models downloaded"))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(downloads.installedModels) { model in
                    HStack {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            HStack(spacing: Theme.Spacing.xs) {
                                Text(model.displayName)
                                if case .verified = model.verificationState {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.success)
                                        .accessibilityHidden(true)
                                }
                            }
                            if case .corrupt = model.verificationState {
                                Label {
                                    Text(NSLocalizedString("settings.models.corrupt", comment: "Model failed verification"))
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .accessibilityHidden(true)
                                }
                                .font(Theme.caption)
                                .foregroundStyle(Theme.destructive)
                            }
                        }
                        Spacer()
                        Text(AudioFileStore.formattedSize(model.size))
                            .foregroundStyle(Theme.textSecondary)
                        Button {
                            downloads.pendingModelDeletion = model
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .tint(Theme.destructive)
                        .disabled(downloads.isDownloading)
                        .accessibilityLabel(
                            "\(model.displayName): \(NSLocalizedString("settings.models.delete", comment: "Delete model"))"
                        )
                    }
                }
            }
        } header: {
            Text(NSLocalizedString("settings.models", comment: "On-device models"))
        } footer: {
            Text(NSLocalizedString("settings.models_footer", comment: "Models footer"))
        }
    }

    func refreshStorage() {
        storageText = AudioFileStore.formattedSize(AudioFileStore.totalAudioBytes())
        freeSpaceText = AudioFileStore.formattedSize(ResourceGuard.availableStorageBytes() ?? 0)
        usageAudio = AudioFileStore.totalAudioBytes() + enhancedAudioBytes
        usageModels = downloads.installedModels.reduce(0) { $0 + $1.size }
        let footprint = Self.appFootprintBytes()
        usageOther = max(footprint - usageAudio - usageModels, 0)
    }

    /// Everything under the app's own containers, recursively — the "Other"
    /// segment is whatever this leaves after audio and models.
    private static func appFootprintBytes() -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for domain in [FileManager.SearchPathDirectory.documentDirectory,
                       .applicationSupportDirectory] {
            guard let base = fm.urls(for: domain, in: .userDomainMask).first,
                  let enumerator = fm.enumerator(
                      at: base,
                      includingPropertiesForKeys: [.fileSizeKey],
                      options: [.skipsHiddenFiles]
                  ) else { continue }
            for case let url as URL in enumerator {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                total += Int64(size)
            }
        }
        return total
    }

    private func legendDot(_ color: Color, _ label: String, _ bytes: Int64) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            ColorDot(color: color, size: .inline)
            Text("\(label) \(AudioFileStore.formattedSize(bytes))")
        }
    }

    private func loadCacheCleanupPreview() async -> (files: Int, bytes: Int64) {
        await Task.detached(priority: .utility) {
            TempFileCleaner.reclaimableSpace()
        }.value
    }

    private func loadEnhancedAudioBytes() async -> Int64 {
        await Task.detached(priority: .utility) {
            AudioFileStore.enhancedAudioBytes()
        }.value
    }

    func loadQuarantineItems() async -> [QuarantinedRecording] {
        await Task.detached(priority: .utility) {
            RecordingQuarantine.items()
        }.value
    }

    func recoverQuarantined(_ item: QuarantinedRecording) {
        if let error = RecordingQuarantine.recover(item, context: modelContext) {
            quarantineError = error
            return
        }
        Task { @MainActor in
            quarantineItems = await loadQuarantineItems()
            refreshStorage()
        }
    }

    func exportQuarantined(_ item: QuarantinedRecording) {
        do {
            quarantineShareItem = ShareItem(urls: [try RecordingQuarantine.exportURL(for: item)])
        } catch {
            quarantineError = .audioError(error.localizedDescription)
        }
    }
}

/// The three-segment usage bar at the top of Storage: audio in ink, models in
/// secondary, everything else a hairline-grey remainder.
struct StorageUsageBar: View {
    let audio: Int64
    let models: Int64
    let other: Int64

    var body: some View {
        let total = max(audio + models + other, 1)
        GeometryReader { geo in
            HStack(spacing: Theme.Spacing.xxs) {
                segment(Theme.ink, fraction: CGFloat(audio) / CGFloat(total), width: geo.size.width)
                segment(Theme.textSecondary, fraction: CGFloat(models) / CGFloat(total), width: geo.size.width)
                segment(Theme.info, fraction: CGFloat(other) / CGFloat(total), width: geo.size.width)
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    private func segment(_ color: Color, fraction: CGFloat, width: CGFloat) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: max(width * fraction, fraction > 0 ? 3 : 0))
    }
}
