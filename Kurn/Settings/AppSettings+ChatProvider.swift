import Foundation
import KurnCore

/// Who answers in Ask. It follows the summary provider while that one can chat;
/// otherwise the person picks one in the chat itself, so Ask does not depend on
/// the summary setting.
extension AppSettings {
    static let chatProviderKey = "settings.chatProviderID"

    /// The provider picked in Ask; `nil` follows the summary provider.
    var chatProviderID: String? {
        get {
            access(keyPath: \.chatProviderID)
            return defaults.string(forKey: Self.chatProviderKey)
        }
        set {
            withMutation(keyPath: \.chatProviderID) { defaults.set(newValue, forKey: Self.chatProviderKey) }
        }
    }

    /// The configured providers that can run a chat, the choices Ask offers.
    var chatProviderChoices: [AIProvider] {
        configuredProviders.filter(\.kind.supportsAgentChat)
    }

    /// The provider Ask sends to: the one picked there, else the summary
    /// provider. `nil` when neither can chat, has a key and is allowed to
    /// receive what the person asks (CLAUDE.md, "Cloud consent").
    var chatProvider: AIProvider? {
        let picked = providers.first { $0.id == chatProviderID }
        return [picked, aiProvider].compactMap { $0 }.first {
            $0.kind.supportsAgentChat && credentials.isUsable($0) && allowsCloud($0, for: .onRequest)
        }
    }

    /// Picking a provider in Ask is its on-request grant, like picking a summary provider.
    func chooseChatProvider(_ provider: AIProvider) {
        grantCloudConsent(provider, for: .onRequest)
        chatProviderID = provider.id
    }
}
