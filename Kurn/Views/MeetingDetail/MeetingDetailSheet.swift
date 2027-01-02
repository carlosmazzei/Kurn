import KurnCore
import SwiftUI

/// The sheets a person opens from the meeting screen: one at a time, so one value instead of a flag each. Sheets that
/// open by themselves (a suggested tag, a matched speaker, the files just exported) keep an item of their own.
enum MeetingDetailSheet: Identifiable {
    case ask
    case edit
    case tags
    case folder
    case share(MeetingShareSelection.Scope)
    case photo(MeetingPhoto)
    case summaryTemplate
    case translate(Summary)
    case compareSummaries
    /// Also opened from a failure the large-transfer policy caused, so its switches are one tap from the error.
    case transcriptionSettings
    case glossary(TranscriptSegment)

    var id: String {
        switch self {
        case .ask: "ask"
        case .edit: "edit"
        case .tags: "tags"
        case .folder: "folder"
        case .share(let scope): "share.\(scope)"
        case .photo(let photo): "photo.\(photo.id)"
        case .summaryTemplate: "summaryTemplate"
        case .translate(let summary): "translate.\(summary.id)"
        case .compareSummaries: "compareSummaries"
        case .transcriptionSettings: "transcriptionSettings"
        case .glossary(let segment): "glossary.\(segment.id)"
        }
    }
}

extension MeetingDetailView {
    @ViewBuilder
    func sheetContent(_ sheet: MeetingDetailSheet) -> some View {
        switch sheet {
        case .ask:
            MeetingAskSheet(meeting: meeting) { jumpToTime($0) }
        case .edit:
            NavigationStack { MeetingFormView(meeting: meeting) }
        case .tags:
            TagPickerView(meeting: meeting)
        case .folder:
            FolderPickerView(meeting: meeting)
        case .share(let scope):
            MeetingShareSelectionView(meeting: meeting, preselectedSummary: selectedSummary, scope: scope) { urls in
                shareItem = ShareItem(urls: urls)
            }
        case .photo(let photo):
            PhotoViewerView(photo: photo, onDelete: { deletePhoto(photo) })
        case .summaryTemplate:
            SummaryTemplatePicker(
                templates: settings.summaryTemplates,
                selectedID: settings.lastSummaryTemplateID
            ) { runSummary(with: $0) }
        case .translate(let summary):
            SummaryTranslateLanguagePicker(
                suggestedLanguage: meeting.transcribedLanguage ?? meeting.language
            ) { runTranslateSummary(summary, to: $0) }
        case .compareSummaries:
            SummaryCompareView(
                summaries: meeting.summaries.sorted { $0.createdAt > $1.createdAt },
                currentID: selectedSummary?.id,
                meeting: meeting
            )
        case .glossary(let segment):
            NavigationStack {
                GlossaryShortcutView(text: segment.text) { _ = try transcription?.applyGlossary($0, to: meeting) }
            }
        case .transcriptionSettings:
            NavigationStack {
                TranscriptionSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(NSLocalizedString("common.done", comment: "Done")) { presentedSheet = nil }
                        }
                    }
            }
        }
    }
}
