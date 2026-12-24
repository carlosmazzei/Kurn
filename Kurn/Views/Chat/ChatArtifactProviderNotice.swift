import SwiftUI

/// Shown while Ask has no provider to send to: one tap picks a configured one,
/// and with none configured it leads to provider settings. The composer is
/// hidden entirely wherever this renders.
struct ChatArtifactProviderNotice: View {
    let settings: AppSettings
    /// The meeting this chat is scoped to; `nil` for the library-wide Ask —
    /// the description then stays generic.
    var meetingTitle: String?
    @State private var showingSettings = false

    var body: some View {
        let choices = settings.chatProviderChoices
        ContentUnavailableView {
            Label(NSLocalizedString(choices.isEmpty ? "chat.provider.title" : "chat.provider.choose.title",
                                    comment: "Connect or choose an AI provider"),
                  systemImage: choices.isEmpty ? "icloud.slash" : "bubble.left.and.bubble.right")
        } description: {
            Text(description(choosing: !choices.isEmpty))
        } actions: {
            if choices.isEmpty {
                Button(NSLocalizedString("chat.provider.setup", comment: "Set up provider")) {
                    showingSettings = true
                }
                .inkProminent()
                .accessibilityIdentifier("chat.artifact.provider.settings")
            } else {
                ForEach(choices) { provider in
                    Button(String(format: NSLocalizedString("chat.provider.use", comment: "Use this provider"),
                                  provider.displayName)) {
                        settings.chooseChatProvider(provider)
                    }
                    .inkProminent()
                    .accessibilityIdentifier("chat.provider.use.\(provider.id)")
                }
            }
        }
        .accessibilityIdentifier("chat.artifact.provider.notice")
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                ProvidersSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(NSLocalizedString("common.done", comment: "Done")) {
                                showingSettings = false
                            }
                        }
                    }
            }
        }
    }

    private func description(choosing: Bool) -> String {
        if choosing {
            return NSLocalizedString("chat.provider.choose.subtitle", comment: "What is sent to the chosen provider")
        }
        guard let meetingTitle else {
            return NSLocalizedString("chat.provider.subtitle", comment: "Provider notice description")
        }
        return String(format: NSLocalizedString(
            "chat.provider.subtitle.meeting",
            comment: "Provider notice description for a meeting-scoped chat"), meetingTitle)
    }
}
