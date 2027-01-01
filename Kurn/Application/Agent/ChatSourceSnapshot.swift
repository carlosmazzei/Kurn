//
//  ChatSourceSnapshot.swift
//  Kurn
//
//  Everything one Ask run may read, copied out of the store as values before the run starts.
//

import AgentHarness
import Foundation
import KurnCore
import SwiftData

struct ChatSourceSnapshot: Sendable {
    struct Source: Codable, Sendable {
        let metadata: ChatSource
        let parts: [ChatSourcePart]
        let passages: [ChatSourcePassage]
        let summary: String?
        let attachments: [ChatSourceAttachment]
        let attachmentText: [String: String]
        let candidates: [SemanticSearchService.Candidate]
    }

    let sources: [UUID: Source]
    let workload: AgentWorkload
    /// The provenance a document written by the run records.
    let artifactSources: ChatArtifactSources

    /// Reads what `scope` allows on the caller's executor. Ask goes through `ChatSourceSnapshotLoader` instead: on a
    /// large library this is far too much work for the main actor.
    static func read(scope: ChatSourceScope, in context: ModelContext) throws -> Self {
        let transcripts = DecodedTranscripts()
        let resolved = try SourceScopeResolver.resolve(scope, context: context, isTranscribed: transcripts.hasText)
        var sources: [UUID: Source] = [:]
        for meeting in resolved.meetings {
            try Task.checkCancellation()
            sources[meeting.id] = source(meeting, parts: scope.parts(for: meeting.id), transcripts: transcripts)
        }
        return Self(sources: sources, workload: ChatWorkloadEstimator.estimate(Array(sources.values)),
                    artifactSources: ChatArtifactSources(scope: scope, resolved: resolved))
    }

    private static func source(_ meeting: Meeting, parts: Set<ChatSourcePart>, transcripts: DecodedTranscripts) -> Source {
        let readsTranscript = parts.contains(.transcript)
        let summary = parts.contains(.summary)
            ? meeting.latestSummary.map { SummaryService.markdownText(from: $0.sections) } : nil
        let attachments = parts.contains(.attachments) ? meeting.sortedAttachments : []
        let metadata = ChatSource(
            id: meeting.id, title: meeting.title, date: meeting.createdAt, duration: meeting.totalDuration,
            tags: meeting.tags.map(\.name).sorted(), folder: meeting.folder?.name,
            availability: ChatSourceAvailability(summary: summary != nil, attachments: !attachments.isEmpty))
        return Source(
            metadata: metadata, parts: ChatSourcePart.allCases.filter { parts.contains($0) },
            passages: readsTranscript ? passages(of: meeting, transcripts: transcripts) : [], summary: summary,
            attachments: attachments.map { ChatSourceAttachment(id: $0.id, name: $0.displayName) },
            attachmentText: Dictionary(uniqueKeysWithValues: attachments.compactMap { attachment in
                attachment.extractedText.map { (attachment.id.uuidString, $0) }
            }),
            candidates: readsTranscript
                ? meeting.semanticChunks.map(\.searchCandidate).sorted { $0.chunkID.uuidString < $1.chunkID.uuidString } : [])
    }

    private static func passages(of meeting: Meeting, transcripts: DecodedTranscripts) -> [ChatSourcePassage] {
        let meetingID = meeting.id
        return meeting.recordings.sorted { $0.recordedAt < $1.recordedAt }.flatMap { recording -> [ChatSourcePassage] in
            guard let transcript = recording.transcript else { return [] }
            let offset = meeting.startOffset(of: recording)
            return transcripts.segments(of: transcript).map {
                ChatSourcePassage(meetingID: meetingID, timestamp: offset + $0.startTime, speaker: $0.speakerLabel, text: $0.text)
            }
        }
    }

    /// The transcripts of one read, each decoded once. Not `TranscriptSegmentsCache`: a pass over the library would
    /// empty it of the transcript on screen.
    private final class DecodedTranscripts {
        private var decoded: [UUID: [TranscriptSegment]] = [:]

        func segments(of transcript: Transcript) -> [TranscriptSegment] {
            if let segments = decoded[transcript.id] { return segments }
            let segments = JSONStorage.decodeAuthoritative([TranscriptSegment].self, from: transcript.segmentsData).decodedValue ?? []
            decoded[transcript.id] = segments
            return segments
        }

        /// The same answer as `Meeting.hasAnyTranscript`.
        func hasText(_ meeting: Meeting) -> Bool {
            meeting.recordings.contains { $0.transcript.map { !segments(of: $0).isEmpty } ?? false }
        }
    }
}

/// Reads a snapshot away from the main actor, through a context of its own. It sees the store as last saved, so the
/// caller saves pending edits first (`AuthorizedChatSourceReader.load`).
actor ChatSourceSnapshotLoader {
    private let container: ModelContainer

    init(container: ModelContainer) { self.container = container }

    func load(scope: ChatSourceScope) throws -> ChatSourceSnapshot {
        let context = ModelContext(container)
        return try withExtendedLifetime(context) { try ChatSourceSnapshot.read(scope: scope, in: context) }
    }
}
