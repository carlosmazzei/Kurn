//
//  AppSettingsChatProviderTests.swift
//  KurnTests
//
//  Who answers in Ask: the summary provider while it can chat, else the one the
//  person picked there, which is its on-request grant.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct AppSettingsChatProviderTests {
    /// Keys saved for OpenAI and Anthropic, with summaries on the on-device
    /// provider, which cannot chat.
    private func settings() -> AppSettings {
        let suite = "kurn-chat-provider-\(UUID().uuidString)"
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite) ?? .standard,
                                   credentials: CredentialStore(keychain: ChatProviderKeychain()))
        settings.credentials.saveKey("key", for: .openAI)
        settings.credentials.saveKey("key", for: .anthropic)
        // Saving a key repoints the summary selection where Apple Intelligence
        // is unavailable, so it is set afterwards.
        settings.aiProviderID = AIProvider.appleOnDevice.id
        for provider in [AIProvider.openAI, .anthropic] {
            settings.revokeAllCloudConsent(settings.cloudConsentDestination(for: provider))
        }
        return settings
    }

    @Test func askOffersTheKeyedProvidersWhenTheSummaryOneCannotChat() {
        let settings = settings()
        #expect(settings.chatProvider == nil)
        #expect(Set(settings.chatProviderChoices.map(\.id)) == [AIProvider.openAI.id, AIProvider.anthropic.id])
    }

    @Test func choosingAProviderGrantsOnRequestAndKeepsSummaries() {
        let settings = settings()
        settings.chooseChatProvider(.anthropic)
        #expect(settings.chatProvider == .anthropic)
        #expect(settings.allowsCloud(.anthropic, for: .onRequest))
        #expect(!settings.allowsCloud(.anthropic, for: .automatic))
        #expect(settings.aiProvider == .appleOnDevice)
    }

    @Test func askFollowsASummaryProviderThatCanChatUntilOneIsPicked() {
        let settings = settings()
        settings.aiProviderID = AIProvider.openAI.id
        #expect(settings.chatProvider == .openAI)
        settings.chooseChatProvider(.anthropic)
        #expect(settings.chatProvider == .anthropic)
    }

    @Test func aPickedProviderWithoutAKeyIsNotUsed() {
        let settings = settings()
        settings.chooseChatProvider(.anthropic)
        settings.credentials.saveKey("", for: .anthropic)
        #expect(settings.chatProvider?.id != AIProvider.anthropic.id)
    }

    @Test func removingAllPermissionsForgetsThePick() {
        let settings = settings()
        settings.chooseChatProvider(.anthropic)
        settings.revokeAllCloudConsent(settings.cloudConsentDestination(for: .anthropic))
        #expect(settings.chatProviderID == nil)
        #expect(settings.chatProvider == nil)
    }
}

private final class ChatProviderKeychain: KeychainAccessing, @unchecked Sendable {
    private var values: [String: String] = [:]

    func set(_ value: String, for account: String) -> KeychainWriteOutcome {
        values[account] = value
        return .success
    }

    func get(_ account: String) -> KeychainReadOutcome {
        values[account].map { .found($0) } ?? .absent
    }

    func delete(_ account: String) -> KeychainWriteOutcome {
        values[account] = nil
        return .success
    }

    @discardableResult
    func deleteAll() -> KeychainWriteOutcome {
        values.removeAll()
        return .success
    }
}
