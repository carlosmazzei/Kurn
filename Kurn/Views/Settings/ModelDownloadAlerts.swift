//
//  ModelDownloadAlerts.swift
//  Kurn
//
//  The model-download consent dialogs and progress row the Transcription,
//  Live transcription and Storage screens share, split out of `SettingsProviderViews`.
//

import KurnCore
import SwiftUI

// MARK: - Model download consent dialogs

/// Consent dialogs shown before the first FluidAudio model download for a given
/// feature, plus the failure alert. Every Settings screen that can start a
/// download attaches this, so the dialog follows whichever screen triggered it.
struct ModelDownloadAlerts: ViewModifier {
    @Bindable var downloads: ModelDownloadController
    let settings: AppSettings
    let onDecline: () -> Void

    func body(content: Content) -> some View {
        content
            .modelDownloadDialog(
                isPresented: $downloads.showingASRConsent,
                message: Self.consentMessage(for: .liveTranscriptionASR, nameKey: "settings.models.live"),
                onConfirm: { downloads.confirmLiveTranscriptionASR(settings: settings) },
                onCancel: { decline { downloads.clearPendingFluidAudioSelection(for: .liveTranscriptionASR) } }
            )
            .modelDownloadDialog(
                isPresented: $downloads.showingBatchASRConsent,
                message: Self.consentMessage(for: .onDeviceASR, nameKey: "settings.models.on_device_language"),
                onConfirm: { downloads.confirmBatchASR(settings: settings) },
                onCancel: { decline(downloads.cancelBatchASR) }
            )
            .modelDownloadDialog(
                isPresented: $downloads.showingDiarizationConsent,
                message: Self.consentMessage(for: .diarization, nameKey: "settings.models.diarization"),
                onConfirm: { downloads.confirmDiarization(settings: settings) },
                onCancel: { decline(downloads.cancelDiarization) }
            )
            .modelDownloadDialog(
                isPresented: $downloads.showingSherpaOnnxConsent,
                // Distinct copy: CPU-only (no ANE) and another vendor.
                message: NSLocalizedString("settings.model_download.message_sherpa_onnx", comment: ""),
                onConfirm: { downloads.confirmSherpaOnnx(settings: settings) },
                onCancel: { decline(downloads.cancelSherpaOnnx) }
            )
            .modelDownloadDialog(
                isPresented: $downloads.showingVADConsent,
                message: Self.consentMessage(for: .vad, nameKey: "settings.models.vad"),
                onConfirm: { downloads.confirmVAD(settings: settings) },
                onCancel: { decline(downloads.cancelVAD) }
            )
            .modelDownloadDialog(
                isPresented: $downloads.showingWhisperCppConsent,
                // whisper.cpp weights come from elsewhere and get their own text.
                message: NSLocalizedString("settings.model_download.message_whisper_cpp", comment: ""),
                onConfirm: { downloads.confirmWhisperCpp(settings: settings) },
                onCancel: { decline(downloads.cancelWhisperCpp) }
            )
            // Picking the engine has to also pick a size, since the size picker
            // only appears once whisper.cpp *is* the selected engine — i.e. after
            // the download it would otherwise have chosen for the user.
            .confirmationDialog(
                NSLocalizedString("settings.whisper_cpp.choose_model", comment: "Choose a Whisper model"),
                isPresented: $downloads.showingWhisperCppModelChoice,
                titleVisibility: .visible
            ) {
                ForEach(WhisperCppModel.allCases) { model in
                    Button(Self.choiceLabel(for: model)) {
                        downloads.chooseWhisperCppModel(model, settings: settings)
                    }
                }
                Button(NSLocalizedString("common.cancel", comment: "Cancel"), role: .cancel) {
                    decline(downloads.cancelWhisperCpp)
                }
            } message: {
                Text(NSLocalizedString("settings.model_download.message_whisper_cpp", comment: ""))
            }
            .fluidAudioModelDownloadConsent(downloads, settings: settings, onDecline: onDecline)
            .errorAlert($downloads.error)
    }

    private static func consentMessage(for set: ModelSet, nameKey: String) -> String {
        FluidAudioModelPresentation.consentMessage(
            modelName: NSLocalizedString(nameKey, comment: "Model name"),
            approximateBytes: set.approximateBytes
        )
    }

    private func decline(_ cancel: () -> Void) {
        cancel()
        onDecline()
    }

    /// Size to download, or a note that it's already on disk — so the cost of
    /// each option is visible before the user commits to one.
    private static func choiceLabel(for model: WhisperCppModel) -> String {
        let detail = WhisperCppModelDownloader.isInstalled(model)
            ? NSLocalizedString("settings.models.installed", comment: "Already downloaded")
            : ByteCountFormatter.string(fromByteCount: model.approximateBytes, countStyle: .file)
        return "\(model.displayName) · \(detail)"
    }
}

extension View {
    /// Attach the model-download consent dialogs and failure alert.
    func modelDownloadAlerts(
        _ downloads: ModelDownloadController,
        settings: AppSettings,
        onDecline: @escaping () -> Void = {}
    ) -> some View {
        modifier(ModelDownloadAlerts(
            downloads: downloads,
            settings: settings,
            onDecline: onDecline
        ))
    }
}

struct ModelDownloadFeedback: View {
    let downloads: ModelDownloadController
    var onOpenNetworkSettings: (() -> Void)?

    var body: some View {
        if let outcome = downloads.downloadOutcome {
            if outcome.isRunning {
                ModelDownloadProgressRow(progress: downloads.downloadProgress, onCancel: downloads.cancelDownload)
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.label) {
                    OperationFeedbackBanner(
                        outcome: outcome,
                        onDismiss: downloads.dismissDownloadOutcome,
                        failureDetail: downloads.downloadFailure?.errorDescription
                    )
                    if case .networkPolicyRestricted? = downloads.downloadFailure, let onOpenNetworkSettings {
                        ActionChip(
                            title: NSLocalizedString("error.network_policy_restricted.open_settings", comment: "Open network transfer settings"),
                            systemImage: "network",
                            action: onOpenNetworkSettings
                        )
                    }
                }
            }
        }
    }
}

/// Download indicator backed by the downloaders' progress and compile phase.
private struct ModelDownloadProgressRow: View {
    let progress: ModelDownloadStatus?
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(phaseLabel)
                        .font(Theme.subheadlineEmphasized)
                        .foregroundStyle(Theme.textPrimary)
                    if let progress {
                        Text(progress.fractionCompleted, format: .percent.precision(.fractionLength(0)))
                            .font(Theme.footnote.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("operation.outcome.running")
                Spacer(minLength: 0)
                GenerationCancelButton(action: onCancel)
                    .accessibilityIdentifier("settings.model_download.cancel")
            }
            Group {
                if let progress {
                    ProgressView(value: progress.fractionCompleted)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .tint(Theme.ink)
        }
        .kurnFeedbackSurface()
    }

    private var phaseLabel: String {
        switch progress?.phase {
        case .preparing:
            NSLocalizedString("settings.model_download.preparing", comment: "Preparing model")
        case .compiling:
            NSLocalizedString("settings.model_download.compiling", comment: "Compiling model")
        case .downloading, nil:
            NSLocalizedString("settings.model_download.downloading", comment: "Downloading model")
        }
    }
}

private extension View {
    func modelDownloadDialog(
        isPresented: Binding<Bool>,
        message: String,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) -> some View {
        kurnDialog(
            isPresented: isPresented,
            iconSystemName: "arrow.down.circle.fill",
            iconTint: Theme.info,
            title: NSLocalizedString("settings.model_download.title", comment: "One-time model download"),
            message: message,
            primaryTitle: NSLocalizedString("settings.model_download.allow", comment: "Allow and Download"),
            primaryAction: onConfirm,
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel"),
            secondaryAction: onCancel
        )
    }
}
