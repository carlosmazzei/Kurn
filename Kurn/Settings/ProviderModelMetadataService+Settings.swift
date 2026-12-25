//
//  ProviderModelMetadataService+Settings.swift
//  Kurn
//
//  Keeps what the providers say about the models in use at hand, so a summary or
//  a price rarely has to fall back to the catalog.
//

import Foundation
import KurnCore

extension ProviderModelMetadataService {
    struct ModelInUse: Equatable, Sendable {
        let provider: AIProvider
        let model: String
    }

    /// The models summaries, the chat and Knowledge use, each once.
    @MainActor static func modelsInUse(_ settings: AppSettings) -> [ModelInUse] {
        var models = [ModelInUse(provider: settings.aiProvider, model: settings.summaryModel(for: settings.aiProvider))]
        if let chat = settings.chatProvider { models.append(ModelInUse(provider: chat, model: settings.summaryModel(for: chat))) }
        if settings.knowledgeEnabled, let knowledge = settings.knowledgeProvider {
            models.append(ModelInUse(provider: knowledge, model: settings.knowledgeModel(for: knowledge)))
        }
        return models.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Asks at most once a day per model; a failure leaves what is known.
    func refresh(_ models: [ModelInUse]) async {
        for use in models { _ = try? await refresh(provider: use.provider, model: use.model) }
    }
}
