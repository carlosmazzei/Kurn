//
//  CloudLiveTranscription.swift
//  Kurn
//
//  Where a recording's audio goes when a cloud provider transcribes it live. It
//  exists only with the person's consent for that destination
//  (`AppSettings.cloudLiveTranscription`).
//

import Foundation
import KurnCore
import KurnProviders

struct CloudLiveTranscription: Sendable {
    let provider: AIProvider
    let model: CloudLiveModel
    let transferPolicy: LargeTransferPolicy

    func request(language: MeetingLanguage, keychain: any KeychainAccessing = KeychainManager.shared) throws -> URLRequest {
        let key = keychain.value(for: provider.keychainAccount) ?? ""
        try LLMHTTP.requireAPIKey(key, provider: provider)
        let endpoint = try LLMHTTP.requireEndpoint(
            provider: provider,
            path: ScribeRealtime.path,
            queryItems: ScribeRealtime.queryItems(model: model, language: language)
        )
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw AppError.invalidProviderURL
        }
        components.scheme = "wss"
        guard let url = components.url else { throw AppError.invalidProviderURL }
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        // Silence from the server is normal while nobody speaks; the engine has
        // its own limits for connecting and for finishing.
        request.timeoutInterval = 24 * 60 * 60
        transferPolicy.apply(to: &request)
        return request
    }
}

/// A live engine that cannot go on: the provider refused, or stayed out of reach.
struct LiveTranscriptionStopped: Error {
    let code: String
}
