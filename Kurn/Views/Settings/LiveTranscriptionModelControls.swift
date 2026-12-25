//
//  LiveTranscriptionModelControls.swift
//  Kurn
//
//  Which model transcribes while recording: one on the device, or a cloud model,
//  whose choice is also the permission to send it the audio.
//

import KurnCore
import SwiftUI

struct LiveTranscriptionModelControls: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModelDownloadController.self) private var downloads
    @State private var pending: PendingPermission?

    private struct PendingPermission: Equatable {
        let provider: AIProvider
        let model: CloudLiveModel
    }

    var body: some View {
        modelPicker
        if settings.activeCloudLiveModel != nil, let provider = settings.allowedCloudLiveProvider {
            footnote(String(
                format: NSLocalizedString("settings.live_cloud.footer", comment: "Audio is sent to the provider while recording"),
                provider.displayName
            ))
        } else {
            onDeviceDetails
            if settings.usableCloudLiveProviders.isEmpty, !settings.cloudLiveProviders.isEmpty {
                footnote(String(
                    format: NSLocalizedString("settings.live_cloud.needs_key", comment: "Cloud live transcription needs a provider key"),
                    settings.cloudLiveProviders.map(\.displayName).formatted(.list(type: .or))
                ))
            }
        }
    }

    private var modelPicker: some View {
        Picker(
            NSLocalizedString("settings.fluid_audio.live_model", comment: ""),
            selection: Binding(get: { settings.liveTranscriptionEngine }, set: { select($0) })
        ) {
            ForEach(FluidAudioLiveModel.allCases) { model in
                Text(verbatim: FluidAudioModelPresentation.liveModelLabel(model))
                    .tag(LiveTranscriptionEngine.onDevice(model))
                    .disabled(!FluidAudioModelPresentation.canSelectLiveModel(
                        model,
                        language: settings.defaultLanguage,
                        isDownloading: downloads.isDownloading
                    ))
            }
            ForEach(settings.usableCloudLiveProviders) { provider in
                ForEach(provider.liveTranscriptionModels) { model in
                    Text(verbatim: String(
                        format: NSLocalizedString("settings.live_cloud.option", comment: "Name of a cloud live model"),
                        model.displayName
                    ))
                    .tag(LiveTranscriptionEngine.cloud(model))
                }
            }
        }
        .accessibilityIdentifier("settings.fluid_audio.live_model")
        .disabled(downloads.isDownloading)
        .kurnDialog(
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            iconSystemName: "icloud.and.arrow.up.fill",
            iconTint: Theme.info,
            title: NSLocalizedString("settings.live_cloud.title", comment: "Send audio while recording"),
            message: consentMessage,
            primaryTitle: NSLocalizedString("settings.live_cloud.allow", comment: "Allow sending audio while recording"),
            primaryAction: {
                if let pending { settings.allowCloudLive(pending.model, provider: pending.provider) }
                pending = nil
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
    }

    @ViewBuilder
    private var onDeviceDetails: some View {
        FluidAudioSelectedModelDownloadButton(
            isInstalled: FluidAudioModelPresentation.isLiveModelInstalled(
                settings.pipeline.fluidAudioLiveModel,
                automaticInstalled: downloads.isAutomaticFluidAudioLiveInstalled,
                unifiedInstalled: downloads.isFluidAudioUnifiedStreamingInstalled
            ),
            isSelectionEnabled: FluidAudioModelPresentation.canSelectLiveModel(
                settings.pipeline.fluidAudioLiveModel,
                language: settings.defaultLanguage,
                isDownloading: downloads.isDownloading
            ),
            action: { downloads.selectFluidAudioLiveModel(settings.pipeline.fluidAudioLiveModel, settings: settings) }
        )
        if let guidance = FluidAudioModelPresentation.liveLanguageGuidance(.nemotronUnified, language: settings.defaultLanguage) {
            footnote(guidance)
        }
        footnote(NSLocalizedString("settings.fluid_audio.live_model_footer", comment: ""))
    }

    private var consentMessage: String {
        let provider = pending?.provider
        let host = URLComponents(string: provider?.baseURLString ?? "")?.host ?? ""
        return String(
            format: NSLocalizedString("settings.live_cloud.message", comment: "Discloses sending audio while recording"),
            provider?.displayName ?? "",
            host,
            pending?.model.megabytesPerHour ?? 0
        )
    }

    private func select(_ engine: LiveTranscriptionEngine) {
        switch engine {
        case .onDevice(let model):
            downloads.selectFluidAudioLiveModel(model, settings: settings)
        case .cloud(let model):
            guard let provider = settings.usableCloudLiveProviders.first(where: { $0.liveTranscriptionModels.contains(model) }) else { return }
            if settings.activeCloudLiveModel != nil, provider.id == settings.allowedCloudLiveProvider?.id {
                settings.capture.cloudLiveModel = model
            } else {
                pending = PendingPermission(provider: provider, model: model)
            }
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
    }
}
