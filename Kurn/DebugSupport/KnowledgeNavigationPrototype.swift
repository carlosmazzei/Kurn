#if DEBUG
import SwiftData
import SwiftUI

/// The production meetings screen with Knowledge on, opened on its Knowledge
/// sheet for deterministic CI screenshots. Requires all three synthetic
/// UI-test arguments; it supplies only the initial synthetic Knowledge
/// selection, while Ask and Documents use the real screens.
struct KnowledgeNavigationPrototype: View {
    // The automatic-links fixture adds "Example portal follow-up"; it must be
    // in the initial scope for its seeded cross-meeting merge to appear in the
    // Review inbox (the read filters audits to the selected meetings).
    @Query(filter: #Predicate<Meeting> { $0.title == "Example portal review" || $0.title == "Example portal follow-up" })
    private var meetings: [Meeting]
    @State private var selection: LibrarySelection = .allMeetings

    var body: some View {
        NavigationStack {
            MeetingsListView(selection: $selection, initialKnowledgeSourceIDs: Set(meetings.map(\.id)))
        }
    }
}
#endif
