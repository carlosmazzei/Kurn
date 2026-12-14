import KurnCore
import SwiftUI

/// Settings → Wiki → "Meeting pages": everything about the per-meeting article in one place — switch, who writes it, how
/// many exist, and the three things that change them (generate the missing, rebuild all, clear), each with its progress
/// and result directly beneath.
struct KnowledgeMeetingPagesSection: View {
    @Environment(AppSettings.self) private var settings
    @Environment(WikiCoordinator.self) private var wiki
    /// On-device plus every keyed cloud provider that can write text.
    let writers: [AIProvider]
    /// The screen owns the cloud-consent dialog a cloud writer asks for.
    let chooseWriter: (String?) -> Void
    @State private var articleCount = 0
    @State private var showingClear = false

    private var hasKey: Bool { settings.credentials.isUsable(settings.aiProvider) }
    private var busy: Bool { wiki.bulkOperation != nil }

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { settings.wikiEnabled && hasKey }, set: { settings.wikiEnabled = $0 })) {
                SettingsRowLabel(
                    title: NSLocalizedString("settings.wiki", comment: "Meeting wiki toggle"),
                    detail: hasKey ? NSLocalizedString("settings.wiki_footer", comment: "Meeting wiki footer") : unavailableFooter
                )
            }
            .disabled(!hasKey)
            .accessibilityIdentifier("settings.wiki")
            if settings.wikiEnabled { writerRows }
            LabeledContent(NSLocalizedString("settings.wiki_articles", comment: "Wiki article count"), value: "\(articleCount)")
            if let progress = wiki.bulkOperation { progressRow(progress) }
            WikiBulkResultSection(onRetried: { articleCount = wiki.articleCount() })
            Button { run { await wiki.generateMissing() } } label: {
                Label(NSLocalizedString("settings.wiki_generate_missing", comment: "Generate missing wiki articles"), systemImage: "plus.circle")
            }
            .disabled(busy || !settings.wikiEnabled || !hasKey)
            Button { run { await wiki.rebuildWiki() } } label: {
                Label(NSLocalizedString("settings.wiki_rebuild", comment: "Rebuild all wiki articles"), systemImage: "arrow.clockwise")
            }
            .disabled(busy || !settings.wikiEnabled || !hasKey)
            Button(role: .destructive) { showingClear = true } label: {
                Label(NSLocalizedString("settings.wiki_clear", comment: "Clear wiki"), systemImage: "trash")
            }
            .disabled(busy || articleCount == 0)
            .accessibilityIdentifier("settings.wiki.clear")
        } header: {
            Text(KnowledgeSettingsCopy.text("section_meeting_pages"))
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("knowledge.settings.meeting_pages_note", comment: "Meeting pages are optional"))
                Text(NSLocalizedString("settings.wiki_section_footer", comment: "Explains Generate Missing"))
            }
        }
        .task { articleCount = wiki.articleCount() }
        .kurnDialog(
            isPresented: $showingClear,
            iconSystemName: "trash.circle.fill",
            iconTint: Theme.warning,
            title: NSLocalizedString("settings.wiki_clear_confirm.title", comment: "Clear wiki confirmation"),
            message: NSLocalizedString("settings.wiki_clear_confirm.message", comment: "Clear wiki message"),
            primaryTitle: NSLocalizedString("settings.wiki_clear", comment: "Clear wiki"),
            primaryRole: .destructive,
            primaryAction: { wiki.clearWiki(); articleCount = wiki.articleCount() },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
    }

    @ViewBuilder
    private var writerRows: some View {
        Picker(KnowledgeSettingsCopy.text("wiki_writer"), selection: Binding(
            get: { settings.wikiProviderID ?? "" },
            set: { chooseWriter($0.isEmpty ? nil : $0) }
        )) {
            Text(String(format: KnowledgeSettingsCopy.text("same_as_summaries"), settings.aiProvider.displayName)).tag("")
            ForEach(writers) { Text(verbatim: $0.displayName).tag($0.id) }
        }
        .accessibilityIdentifier("knowledge.settings.wiki_provider")
        if let writer = settings.wikiProviderID.flatMap({ id in settings.providers.first { $0.id == id } }) {
            if writer.kind == .appleOnDevice {
                // Exactly one on-device model, nothing to pick.
                LabeledContent(NSLocalizedString("settings.model", comment: "Model"),
                               value: NSLocalizedString("settings.on_device_model_name", comment: "Apple Intelligence"))
            } else {
                SummaryModelPicker(settings: settings, provider: writer, selection: Binding(
                    get: { settings.wikiModel(for: writer) }, set: { settings.setWikiModel($0, for: writer) }))
            }
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        Task { await work(); articleCount = wiki.articleCount() }
    }

    /// The reason the meeting-pages switch is disabled — names the on-device reason rather than always suggesting a key.
    private var unavailableFooter: String {
        if settings.aiProvider.kind == .appleOnDevice, let reason = OnDeviceModelAvailability.unavailableReason { return reason }
        return NSLocalizedString("settings.wiki_needs_key", comment: "Meeting wiki needs an API key")
    }

    /// Determinate "N of M" progress for a bulk run, straight from the coordinator's observable `bulkOperation`.
    private func progressRow(_ progress: (kind: WikiCoordinator.BulkOperationKind, completed: Int, total: Int)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(progress.kind == .missingOnly
                 ? NSLocalizedString("settings.wiki_generating_missing", comment: "Generating missing wikis")
                 : NSLocalizedString("settings.wiki_rebuilding", comment: "Rebuilding wiki"))
                .font(.subheadline).foregroundStyle(Theme.textPrimary)
            ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1)))
            Text(String(format: NSLocalizedString("settings.wiki_bulk_progress", comment: "N of M meetings"), progress.completed, progress.total))
                .font(.caption).foregroundStyle(Theme.textSecondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
