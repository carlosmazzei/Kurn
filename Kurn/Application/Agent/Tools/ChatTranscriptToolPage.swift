import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge

/// Lossless passage pagination. A partial passage continues at the same passage offset
/// with a scalar offset; advancing to the next passage would lose its unread suffix.
enum ChatTranscriptToolPage {
    struct InvalidOffset: Error {}

    static func output(_ page: ChatTranscriptPage, offset: Int, textOffset: Int,
                       maxBytes: Int = ChatSourceTools.maxOutputBytes) throws -> AgentToolOutput {
        var body = "transcript:\n"
        var nextPassage = offset
        var nextText = 0
        // Offsets count the neutralized text (`ChatSourceToolText.renderedField` explains why): the same input always
        // neutralizes to the same scalars, so a `textOffset` from one call still points at the same place in the next.
        let texts = page.passages.map { KnowledgeTextNeutralizer.neutralized($0.text) }
        let available = texts.enumerated().reduce(0) {
            $0 + max(0, $1.element.unicodeScalars.count - ($1.offset == 0 ? textOffset : 0))
        }
        var omitted = 0
        var returned = 0
        var meeting: UUID?
        for (index, passage) in page.passages.enumerated() {
            let scalars = texts[index].unicodeScalars
            let start = index == 0 ? textOffset : 0
            guard start <= scalars.count else { throw InvalidOffset() }
            let speaker = ChatSourceToolText.renderedField(passage.speaker, limit: 100)
            // The meeting is named once per run of its passages, not on every line.
            let heading = (passage.meetingID == meeting ? "" : "meeting \(passage.meetingID.uuidString):\n")
                + "\(ChatSourceToolText.timestamp(passage.timestamp)) \(speaker.text): "
            let room = maxBytes - body.utf8.count - heading.utf8.count - 200
            if room <= 0 { break }
            var chunk = String.UnicodeScalarView()
            var bytes = 0
            for scalar in scalars.dropFirst(start).prefix(max(0, 8_000 - returned)) {
                let size = scalar.utf8.count
                guard bytes + size <= room else { break }
                chunk.append(scalar)
                bytes += size
            }
            guard !chunk.isEmpty || start == scalars.count else { break }
            body += heading + String(chunk) + "\n"
            meeting = passage.meetingID
            returned += chunk.count
            omitted += speaker.omittedScalars
            if start + chunk.count < scalars.count {
                nextText = start + chunk.count
                break
            }
            nextPassage += 1
            if returned >= 8_000 { break }
        }
        let more = nextText > 0 || nextPassage < page.total
        guard !more || nextPassage > offset || nextText > textOffset else { throw InvalidOffset() }
        let continuation = more ? "next offset: \(nextPassage); textOffset: \(nextText)" : "end"
        body += "page: \(continuation); total passages: \(page.total)"
        return AgentToolOutput(content: body, summary: "Read \(returned) characters",
                               metrics: [.availableScalars: available, .returnedScalars: returned, .omittedScalars: omitted,
                                         .deferredScalars: max(0, available - returned), .deferredItems: max(0, page.total - nextPassage),
                                         .hasMore: more ? 1 : 0])
    }
}
