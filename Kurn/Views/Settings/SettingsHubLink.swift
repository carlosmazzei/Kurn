//
//  SettingsHubLink.swift
//  Kurn
//
//  One row of the Settings hub, and of the Support screen under it: icon and
//  title, pushing a destination.
//

import SwiftUI

struct SettingsHubLink<Destination: View>: View {
    /// Passed on to the destination by hand. The hub is the root content of a
    /// `NavigationStack` (see `MeetingsListView`), so pushed screens are hosted
    /// by the stack and don't reliably inherit an object installed inside the
    /// root. Every other object the screens read comes from `KurnApp`, above
    /// the stack.
    @Environment(ModelDownloadController.self) private var downloads

    private let title: String
    private let systemImage: String
    private let value: String?
    private let needsAttention: Bool
    private let identifier: String
    private let destination: () -> Destination

    init(
        _ title: String,
        systemImage: String,
        value: String? = nil,
        needsAttention: Bool = false,
        identifier: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) {
        self.title = title
        self.systemImage = systemImage
        self.value = value
        self.needsAttention = needsAttention
        self.identifier = identifier
        self.destination = destination
    }

    var body: some View {
        NavigationLink {
            destination()
                .environment(downloads)
        } label: {
            HStack(spacing: Theme.Spacing.m) {
                IconWell(systemImage: systemImage)
                Text(title)
                Spacer()
                if needsAttention {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Theme.warning)
                        .accessibilityLabel(NSLocalizedString("health.needs_attention", comment: "Needs attention"))
                }
                if let value {
                    Text(value).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .accessibilityIdentifier(identifier)
    }
}
