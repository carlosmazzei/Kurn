import KurnCore
import SwiftData
import SwiftUI

struct SmartFolderSaveSheet: View {
    let filter: MeetingFilter
    let onSaved: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var name = ""
    @State private var saveError: AppError?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(NSLocalizedString("folder.name_placeholder", comment: "Name"), text: $name)
                        .accessibilityIdentifier("smart_folder.save.name")
                } header: {
                    Text(NSLocalizedString("smart_folder.name", comment: "Smart folder name"))
                } footer: {
                    Text(NSLocalizedString("smart_folder.save_scope", comment: "What a smart folder saves"))
                }
            }
            .navigationTitle(NSLocalizedString("smart_folder.save", comment: "Save as Smart Folder"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("common.save", comment: "Save"), action: save)
                        .disabled(trimmedName.isEmpty)
                        .accessibilityIdentifier("smart_folder.save.confirm")
                }
            }
            .errorAlert($saveError)
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).createSmartFolder(name: trimmedName, filter: filter)
            dismiss()
            onSaved(trimmedName)
        } catch {
            saveError = .persistenceFailed(NSLocalizedString("smart_folder.save_error", comment: "Could not save smart folder"))
        }
    }
}
