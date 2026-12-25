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

extension CloudLiveModel {
    /// Rounded to tens, for the permission text.
    var megabytesPerHour: Int {
        Int((Double(wire(language: .autoDetect).approximateBytesPerHour) / 10_000_000).rounded()) * 10
    }
}

struct CloudLiveTranscription: Sendable {
    let provider: AIProvider
    let model: CloudLiveModel
    let transferPolicy: LargeTransferPolicy

    func request(language: MeetingLanguage, keychain: any KeychainAccessing = KeychainManager.shared) throws -> URLRequest {
        let key = keychain.value(for: provider.keychainAccount) ?? ""
        try LLMHTTP.requireAPIKey(key, provider: provider)
        let wire = model.wire(language: language)
        let endpoint = try LLMHTTP.requireEndpoint(provider: provider, path: wire.path, queryItems: wire.queryItems)
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw AppError.invalidProviderURL
        }
        components.scheme = "wss"
        guard let url = components.url else { throw AppError.invalidProviderURL }
        var request = URLRequest(url: url)
        for (field, value) in wire.headers(apiKey: key) { request.setValue(value, forHTTPHeaderField: field) }
        // Silence from the server is normal while nobody speaks; the engine has
        // its own limits for connecting and for finishing.
        request.timeoutInterval = 24 * 60 * 60
        transferPolicy.apply(to: &request)
        return request
    }
}
