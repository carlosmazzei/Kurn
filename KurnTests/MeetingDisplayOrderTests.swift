import SwiftData
import Testing
@testable import Kurn

@MainActor
@Suite struct MeetingDisplayOrderTests {
    @Test func tagsAndSpeakersKeepOneOrder() throws {
        let container = try TestModelContainer.make()
        let meeting = Meeting(title: "Planning")
        container.mainContext.insert(meeting)
        for name in ["roadmap", "Q3", "Design"] {
            let tag = Tag(name: name)
            container.mainContext.insert(tag)
            meeting.tags.append(tag)
        }
        // "Speaker 10" comes after "Speaker 2": labels compare as numbers, not text.
        for label in ["Speaker 10", "Speaker 2", "Speaker 1"] {
            container.mainContext.insert(Speaker(meeting: meeting, label: label, color: "#000000"))
        }
        try container.mainContext.save()

        #expect(meeting.orderedTags.map(\.name) == ["Design", "Q3", "roadmap"])
        #expect(meeting.orderedSpeakers.map(\.label) == ["Speaker 1", "Speaker 2", "Speaker 10"])
    }
}
