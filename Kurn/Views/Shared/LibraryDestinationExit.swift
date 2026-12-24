import SwiftUI

/// The root exit in the navigation comparison. Nested screens keep their own
/// back and Done actions.
struct LibraryDestinationExit: ToolbarContent {
    var returnsToLibrary: Bool
    let action: () -> Void

    var body: some ToolbarContent {
        if returnsToLibrary {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: action) {
                    Label(NSLocalizedString("meetings.bucket", comment: "Library"), systemImage: "chevron.backward")
                        .labelStyle(.titleAndIcon)
                }
                .accessibilityIdentifier("root.return_to_library")
            }
        } else {
            ToolbarItem(placement: .confirmationAction) {
                Button(NSLocalizedString("common.done", comment: "Done"), action: action)
            }
        }
    }
}
