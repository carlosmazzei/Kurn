//
//  MeetingsListAudioImport.swift
//  Kurn
//
//  "Import audio" from the meetings list: the picked files go to the same sheet
//  a shared file does (`IncomingFileInbox` → `AttachToMeetingView`), which asks
//  which meeting they belong to.
//

import KurnCore
import SwiftUI
import UniformTypeIdentifiers

extension View {
    func listAudioImporter(isPresented: Binding<Bool>, onFailure: @escaping (AppError) -> Void) -> some View {
        modifier(ListAudioImporter(isPresented: isPresented, onFailure: onFailure))
    }
}

private struct ListAudioImporter: ViewModifier {
    @Binding var isPresented: Bool
    let onFailure: (AppError) -> Void
    /// Optional so hosts without the environment object still work.
    @Environment(IncomingFileInbox.self) private var incomingFiles: IncomingFileInbox?

    func body(content: Content) -> some View {
        content.fileImporter(
            isPresented: $isPresented,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls): urls.forEach { incomingFiles?.receive($0) }
            case .failure(let failure): onFailure(.audioImportFailed(failure.localizedDescription))
            }
        }
    }
}
