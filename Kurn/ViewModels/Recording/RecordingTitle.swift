import Foundation

/// The recorder's meeting title: the field the person edits, the provisional "Meeting at <time>"
/// shown until they name the meeting, and the line the mini bar shows.
@MainActor
enum RecordingTitle {
    /// The "Meeting at <time>" placeholder, stamped with the moment capture began; shared between
    /// the title field's prompt and the mini bar's provisional title line.
    static func provisional(startedAt date: Date) -> String {
        String(
            format: NSLocalizedString("recorder.provisional_title", comment: "Provisional meeting title with start time"),
            date.formatted(date: .omitted, time: .shortened)
        )
    }

    /// The meeting's real title once set, else the provisional one.
    static func shown(for meeting: Meeting) -> String {
        let title = editable(of: meeting)
        return title.isEmpty ? provisional(startedAt: meeting.createdAt) : title
    }

    /// What the title field shows: empty while the meeting still carries the library's generated
    /// placeholder, so the field shows the provisional prompt instead of pre-filled generated text.
    static func editable(of meeting: Meeting) -> String {
        meeting.isDefaultTitle ? "" : meeting.title
    }

    /// Writes the field back; an empty or blank value restores the generated placeholder rather
    /// than leaving the meeting untitled.
    static func setEditable(_ value: String, on meeting: Meeting) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        meeting.title = trimmed.isEmpty ? Meeting.generatedTitle(for: meeting.createdAt) : value
    }
}
