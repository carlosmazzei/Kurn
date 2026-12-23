import Foundation

public struct ChatSourceAvailability: Codable, Sendable, Equatable {
    public let summary: Bool
    public let attachments: Bool

    public init(summary: Bool = false, attachments: Bool = false) {
        self.summary = summary
        self.attachments = attachments
    }
}

public struct ChatSource: Codable, Sendable, Equatable {
    public let id: UUID
    public let title: String
    public let date: Date
    public let duration: Double
    public let tags: [String]
    public let folder: String?
    public let hasSummary: Bool
    public let hasAttachments: Bool

    public init(id: UUID, title: String, date: Date, duration: Double, tags: [String] = [],
                folder: String? = nil, availability: ChatSourceAvailability = ChatSourceAvailability()) {
        self.id = id
        self.title = title
        self.date = date
        self.duration = duration
        self.tags = tags
        self.folder = folder
        self.hasSummary = availability.summary
        self.hasAttachments = availability.attachments
    }
}

public struct ChatSourcePassage: Codable, Sendable, Equatable {
    public let meetingID: UUID
    public let timestamp: Double
    public let speaker: String
    public let text: String
    /// Who said which part of `text` and when, for a search passage that joins several segments. Empty when the passage
    /// is one segment, or when the transcript no longer holds what the index was built from. Presentation, never encoded.
    public private(set) var turns: [Turn] = []

    public struct Turn: Sendable, Equatable {
        public let timestamp: Double
        public let speaker: String
        public let text: String

        public init(timestamp: Double, speaker: String, text: String) {
            self.timestamp = timestamp
            self.speaker = speaker
            self.text = text
        }
    }

    private enum CodingKeys: String, CodingKey { case meetingID, timestamp, speaker, text }

    public init(meetingID: UUID, timestamp: Double, speaker: String, text: String) {
        self.meetingID = meetingID
        self.timestamp = timestamp
        self.speaker = speaker
        self.text = text
    }

    /// This search passage with its turns read back from `transcript`, the same meeting's segments in order.
    /// `TranscriptChunker` joins neighbouring segments under the one speaker who said most, so shown as it is stored a
    /// passage puts everyone's words in that person's mouth. The turns are taken only when the segments that start where
    /// the passage does join into exactly its text; otherwise the passage is returned unchanged.
    public func attributingTurns(from transcript: [ChatSourcePassage]) -> ChatSourcePassage {
        for start in transcript.indices where transcript[start].meetingID == meetingID
            && abs(transcript[start].timestamp - timestamp) < 0.001 {
            var found: [Turn] = []
            var joined = ""
            for segment in transcript[start...] {
                let spoken = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !spoken.isEmpty else { continue }
                joined += (joined.isEmpty ? "" : " ") + spoken
                guard text.hasPrefix(joined) else { break }
                found.append(Turn(timestamp: segment.timestamp, speaker: segment.speaker, text: spoken))
                if joined == text {
                    var attributed = self
                    attributed.turns = found
                    return attributed
                }
            }
        }
        return self
    }
}

public struct ChatTranscriptPage: Sendable {
    public let passages: [ChatSourcePassage]
    public let total: Int

    public init(passages: [ChatSourcePassage], total: Int) {
        self.passages = passages
        self.total = total
    }
}

public struct ChatSourceAttachment: Codable, Sendable, Equatable {
    public let id: UUID
    public let name: String

    public init(id: UUID, name: String) { self.id = id; self.name = name }
}

public protocol ChatSourceReader: Sendable {
    func listSources() async throws -> [ChatSource]
    func search(query: String, meetingIDs: Set<UUID>, limit: Int) async throws -> [ChatSourcePassage]
    func readTranscript(meetingID: UUID, offset: Int, limit: Int) async throws -> ChatTranscriptPage
    func readSummary(meetingID: UUID) async throws -> String?
    func listAttachments(meetingID: UUID) async throws -> [ChatSourceAttachment]
    func readAttachment(meetingID: UUID, attachmentID: UUID) async throws -> String?
}
