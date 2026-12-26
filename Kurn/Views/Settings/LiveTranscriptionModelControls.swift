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
    /// Asked by the screen (`cloudLivePermissionDialog`): a dialog on a row covers only the row.
    @Binding var pending: CloudLivePermission?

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

    private func select(_ engine: LiveTranscriptionEngine) {
        switch engine {
        case .onDevice(let model):
            downloads.selectFluidAudioLiveModel(model, settings: settings)
        case .cloud(let model):
            guard let provider = settings.usableCloudLiveProviders.first(where: { $0.liveTranscriptionModels.contains(model) }) else { return }
            if settings.activeCloudLiveModel != nil, provider.id == settings.allowedCloudLiveProvider?.id {
                settings.capture.cloudLiveModel = model
            } else {
                pending = CloudLivePermission(provider: provider, model: model)
            }
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
    }
}

/// A cloud model chosen for live transcription, waiting for the permission to send it the audio.
struct CloudLivePermission: Equatable {
    let provider: AIProvider
    let model: CloudLiveModel
}

extension View {
    /// Goes on the screen that shows `LiveTranscriptionModelControls`.
    func cloudLivePermissionDialog(_ pending: Binding<CloudLivePermission?>, settings: AppSettings) -> some View {
        let request = pending.wrappedValue
        return kurnDialog(
            isPresented: Binding(get: { pending.wrappedValue != nil }, set: { if !$0 { pending.wrappedValue = nil } }),
            iconSystemName: "icloud.and.arrow.up.fill",
            iconTint: Theme.info,
            title: NSLocalizedString("settings.live_cloud.title", comment: "Send audio while recording"),
            message: String(
                format: NSLocalizedString("settings.live_cloud.message", comment: "Discloses sending audio while recording"),
                request?.provider.displayName ?? "",
                URLComponents(string: request?.provider.baseURLString ?? "")?.host ?? "",
                request?.model.megabytesPerHour ?? 0
            ),
            primaryTitle: NSLocalizedString("settings.live_cloud.allow", comment: "Allow sending audio while recording"),
            primaryAction: {
                if let request { settings.allowCloudLive(request.model, provider: request.provider) }
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
    }
}
