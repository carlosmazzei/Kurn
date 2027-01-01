//
//  SettingsSections.swift
//  Kurn
//
//  Helpers for the Settings hub: the destructive reset. Which providers have a
//  key, and the invariants that keep the selected providers valid, live in
//  `AppSettings+ProviderSelection.swift`.
//
//  The section bodies these used to sit next to now live one per screen in
//  `Views/Settings/`.
//

import KurnCore
import SwiftData
import SwiftUI

extension SettingsView {

    /// Erasing the library is irreversible, so it re-authenticates first —
    /// being inside an unlocked session is not proof of who is holding the
    /// device.
    func authorizeAndDeleteAllData(removingKeys: Bool) async {
        // A recording minimized to the mini bar is still writing a row and a
        // file this would erase out from under it.
        guard !RecordingCommandRouter.shared.hasActiveSession else {
            dataError = .audioError(NSLocalizedString(
                "settings.delete_all.while_recording",
                comment: "Delete all data is unavailable while a recording is in progress"
            ))
            return
        }
        await SensitiveActionAuthorizer().perform(
            requireAuth: settings.requireAuthForRecordings,
            onDenied: { dataError = $0 },
            { deleteAllData(removingKeys: removingKeys) }
        )
    }

    /// Stops whatever could still write meeting content (a running
    /// transcription, read-aloud, a chat reply) and hands the erase to `LibraryEraser`,
    /// which also removes the recovery copies a plain model delete leaves. API keys
    /// go last, and only when asked: they are not meeting content.
    func deleteAllData(removingKeys: Bool) {
        ReadAloudController.shared.stop()
        transcription?.cancelAllTranscriptions()
        Task {
            await transcription?.awaitActiveTranscriptions()
            // Retained conversations hold sessions this deletes; settle and drop them first.
            await chatConversations?.closeAll()
            let residual: Int
            do {
                residual = try LibraryEraser.eraseAll(context: modelContext)
            } catch {
                AppLog.persistence.atError.error(
                    "Failed to delete all data code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)"
                )
                dataError = .persistenceFailed(error.localizedDescription)
                return
            }
            if residual > 0 {
                dataError = .audioError(String(
                    format: NSLocalizedString("settings.delete_all.residual", comment: "Files left after delete all"),
                    residual
                ))
            }
            do {
                try settings.glossary.removeAll()
            } catch {
                dataError = error as? AppError ?? .persistenceFailed(error.localizedDescription)
            }
            if removingKeys, case .failed(let reason) = settings.credentials.removeAllKeys() {
                dataError = .keychainAccessFailed(reason.rawValue)
            }
        }
    }
}
