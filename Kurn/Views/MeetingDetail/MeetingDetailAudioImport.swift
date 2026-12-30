//
//  MeetingDetailAudioImport.swift
//  Kurn
//
//  "Import audio" in a meeting's Audio tab. State and actions are
//  `MeetingAudioImportViewModel`'s; this only renders the row and hosts the
//  Files picker.
//

import KurnCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension MeetingDetailView {
    var importAudioRow: some View {
        Button { audioImport.requestImport() } label: {
            HStack(spacing: Theme.Spacing.s) {
                if audioImport.isImporting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "square.and.arrow.down")
                        .foregroundStyle(Theme.link)
                        .accessibilityHidden(true)
                }
                Text(audioImport.isImporting
                    ? NSLocalizedString("audio_import.importing", comment: "Importing audio")
                    : NSLocalizedString("audio_import.action", comment: "Import audio"))
                    .font(Theme.body)
                    .foregroundStyle(Theme.link)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(audioImport.isImporting)
        .accessibilityIdentifier("detail.audio.import")
    }
}

extension View {
    /// The Files picker for "Import audio". A view takes only one `.fileImporter`
    /// and the attachments picker already uses the root, so this one sits on a
    /// background view of its own. That view is empty, so it is hidden from
    /// assistive technologies and presents nothing else: the error alert belongs
    /// on the screen itself, or its dialog would be drawn behind the content.
    func audioImporter(
        _ model: MeetingAudioImportViewModel,
        into meeting: Meeting,
        context: ModelContext,
        bitRate: Int
    ) -> some View {
        background {
            AudioImporterHost(model: model, meeting: meeting, context: context, bitRate: bitRate)
        }
    }
}

private struct AudioImporterHost: View {
    @Bindable var model: MeetingAudioImportViewModel
    let meeting: Meeting
    let context: ModelContext
    let bitRate: Int

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .fileImporter(
                isPresented: $model.isShowingImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: true
            ) { result in
                Task { await model.importPicked(result, into: meeting, context: context, bitRate: bitRate) }
            }
            .accessibilityHidden(true)
    }
}
