//
//  MeetingLibrary.swift
//  Kurn
//
//  The library's user-initiated mutations: creating and deleting meetings,
//  recordings, photos, attachments and summaries, and managing tags, folders, smart folders
//  and generated documents.
//
//  These used to be spread across eight Views, each inserting or deleting
//  straight into its `ModelContext`, and a `MeetingsViewModel` that Views and
//  `RecordingLauncher` built ad hoc for the parts that also clean up files.
//  The rules therefore lived in the UI — tag names deduplicated
//  case-insensitively in three separate places, a meeting deletion journaled
//  in one path — and a lower layer (`RecordingLauncher`) depended on a view
//  model. This is the one owner of those rules, below both.
//
//  Every mutation saves before returning and throws the already-logged
//  `AppError` from `saveOrError()` when the commit fails, so a caller can
//  surface it with `.errorAlert`. Anything that removes a file goes through
//  `RecordingOperationJournal.performDelete` (trash → commit → purge), so a
//  failed save or a process death never loses audio the store still points at.
//
//  Transcription, recording, and chat persistence stay with their own
//  coordinators: those are pipeline outputs, not library management.
//

import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

@MainActor
struct MeetingLibrary {
    let context: ModelContext
    /// Commits the context. Production saves it; a test substitutes a failing
    /// commit to reach the rollback paths, which a real store will not fail on
    /// demand.
    private let persist: @MainActor (ModelContext) -> AppError?
    private let loadTags: @MainActor (ModelContext) throws -> [Tag]

    init(
        context: ModelContext,
        persist: @escaping @MainActor (ModelContext) -> AppError? = { $0.saveOrError() },
        fetchTags: @escaping @MainActor (ModelContext) throws -> [Tag] = { try $0.fetch(FetchDescriptor<Tag>()) }
    ) {
        self.context = context
        self.persist = persist
        self.loadTags = fetchTags
    }

    // MARK: - Meetings

    /// Inserts and saves a new meeting. A blank title becomes the localized
    /// dated default. When the save fails the insert is undone, so no caller
    /// can go on to record into a meeting the store never committed.
    @discardableResult
    func createMeeting(
        title: String,
        notes: String = "",
        language: MeetingLanguage = .autoDetect
    ) throws(AppError) -> Meeting {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        // One `createdAt` feeds both the generated title and the meeting, so
        // `Meeting.isDefaultTitle` still recognizes it across a minute rollover.
        let createdAt = Date()
        let finalTitle = trimmed.isEmpty ? Meeting.generatedTitle(for: createdAt) : trimmed
        let meeting = Meeting(title: finalTitle, createdAt: createdAt, notes: notes, language: language)
        context.insert(meeting)
        if let failure = persist(context) {
            context.delete(meeting)
            throw failure
        }
        return meeting
    }

    /// Compensates a newly created meeting whose attachment import failed.
    /// There are no owned files; a failed save must also undo the pending delete.
    func discardNewMeeting(_ meeting: Meeting) throws(AppError) {
        context.delete(meeting)
        if let failure = persist(context) {
            context.insert(meeting)
            throw failure
        }
    }

    /// Deletes a meeting (its recordings, transcripts, summaries, chats,
    /// photos and attachments cascade with it) and every audio, photo and
    /// attachment file it owns.
    ///
    /// Runs as a journaled trash → model commit → purge operation: intent is
    /// durable before any file moves, a `save()` failure restores the files
    /// immediately, and a process death at any boundary is replayed or rolled
    /// back from the journal record on the next launch. See
    /// `RecordingOperationJournal`'s header comment.
    func deleteMeeting(_ meeting: Meeting) throws(AppError) {
        try requireNoCaptureInProgress(meeting.recordings)
        let fileNames = meeting.recordings.map(\.fileName)
            + meeting.recordings.flatMap { $0.photos.map(\.fileName) }
            + meeting.attachments.map(\.fileName)
        let jobs = try derivedJobs(for: [meeting.id])
        let tombstones = try knowledgeTombstones(for: [meeting.id], scope: .meeting)
        try journaledDelete(fileNames: fileNames) {
            for job in jobs { context.delete(job) }
            for tombstone in tombstones { context.insert(tombstone) }
            context.delete(meeting)
        }
    }

    /// Deletes several meetings as one journaled operation: one save commits
    /// them all or none, so a failure never leaves half a selection deleted.
    /// Refused as a whole when any of them is still being recorded.
    func deleteMeetings(_ meetings: [Meeting]) throws(AppError) {
        guard !meetings.isEmpty else { return }
        let recordings = meetings.flatMap(\.recordings)
        try requireNoCaptureInProgress(recordings)
        let fileNames = recordings.map(\.fileName)
            + recordings.flatMap { $0.photos.map(\.fileName) }
            + meetings.flatMap { $0.attachments.map(\.fileName) }
        let jobs = try derivedJobs(for: Set(meetings.map(\.id)))
        let tombstones = try knowledgeTombstones(for: Set(meetings.map(\.id)), scope: .meeting)
        try journaledDelete(fileNames: fileNames) {
            for job in jobs { context.delete(job) }
            for tombstone in tombstones { context.insert(tombstone) }
            for meeting in meetings { context.delete(meeting) }
        }
    }

    /// Operational checkpoints do not cascade from Meeting. Unfinished
    /// extraction is purged in the same commit; canonical history goes through
    /// the tombstone below. Fetch before moving any files; deletion shares the
    /// journal's model commit.
    private func derivedJobs(for meetingIDs: Set<UUID>) throws(AppError) -> [KnowledgeJob] {
        let extraction = KnowledgeJobKind.extraction.rawValue
        let succeeded = KnowledgeJobState.succeeded.rawValue
        do {
            return try context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate {
                $0.kindRaw == extraction && $0.stateRaw != succeeded
            }))
                .filter { $0.meetingID.map(meetingIDs.contains) ?? false }
        } catch { throw .persistenceFailed(error.localizedDescription) }
    }

    /// Knowledge relates to meetings by ID, so no cascade reaches it. A
    /// tombstone committed with the deletion makes `KnowledgeDeletionCoordinator`
    /// purge what the source supported, even after a process death (K2.8).
    private func knowledgeTombstones(for meetingIDs: Set<UUID>, scope: KnowledgeDeletionScope) throws(AppError) -> [KnowledgeJob] {
        do { return try KnowledgeDeletionRows.tombstones(for: meetingIDs, scope: scope, in: context) }
        catch { throw .persistenceFailed(error.localizedDescription) }
    }

    /// Deletes one recording segment, its audio and the photos taken during
    /// it, through the same journaled path as `deleteMeeting`. Knowledge
    /// compiled from the meeting quoted it, so that is purged too and can be
    /// recompiled from the recordings that remain.
    func deleteRecording(_ recording: Recording) throws(AppError) {
        try requireNoCaptureInProgress([recording])
        let fileNames = [recording.fileName] + recording.photos.map(\.fileName)
        var tombstones: [KnowledgeJob] = []
        if let meeting = recording.meeting, recording.transcript != nil {
            tombstones = try knowledgeTombstones(for: [meeting.id], scope: .source)
        }
        try journaledDelete(fileNames: fileNames) {
            for tombstone in tombstones { context.insert(tombstone) }
            context.delete(recording)
        }
    }

    /// Refuses to delete a recording the live recorder is still writing. A
    /// minimized recorder leaves the meeting reachable mid-capture, and
    /// deleting the row under it would leave the recorder finalizing into a
    /// deleted model and its audio file without an owner.
    private func requireNoCaptureInProgress(_ recordings: [Recording]) throws(AppError) {
        guard recordings.contains(where: \.isCaptureInProgress) else { return }
        throw AppError.audioError(NSLocalizedString(
            "library.delete_while_recording",
            comment: "A meeting or recording cannot be deleted while it is being recorded"
        ))
    }

    /// Deletes one photo and its file. A photo is meeting-derived content like
    /// any other, so it gets the same crash-safety guarantee as a recording.
    func deletePhoto(_ photo: MeetingPhoto) throws(AppError) {
        try journaledDelete(fileNames: [photo.fileName]) { context.delete(photo) }
    }

    // MARK: - Imported audio

    /// Records an audio file already converted into the recordings directory as
    /// a finished segment of `meeting`. When the save fails the insert is undone
    /// and the file removed, so neither an orphaned file nor a row pointing at
    /// nothing survives.
    @discardableResult
    func addImportedRecording(
        to meeting: Meeting,
        id: UUID,
        fileName: String,
        duration: TimeInterval,
        recordedAt: Date
    ) throws(AppError) -> Recording {
        let recording = Recording(
            id: id,
            meeting: meeting,
            fileName: fileName,
            duration: duration,
            recordedAt: recordedAt,
            fileSize: AudioFileStore.byteSize(fileName: fileName)
        )
        context.insert(recording)
        if let failure = persist(context) {
            recording.meeting = nil
            context.delete(recording)
            AudioFileStore.delete(fileName: fileName)
            throw failure
        }
        return recording
    }

    // MARK: - Attachments

    /// Records a document already copied into `AttachmentFileStore` as an
    /// attachment of `meeting`. When the save fails the insert is undone and
    /// the copied file removed, so neither an orphaned file nor a row
    /// pointing at nothing survives.
    @discardableResult
    func addAttachment(
        to meeting: Meeting,
        fileName: String,
        displayName: String,
        pageCount: Int,
        extractedText: String?
    ) throws(AppError) -> MeetingAttachment {
        let attachment = MeetingAttachment(
            meeting: meeting,
            fileName: fileName,
            displayName: displayName,
            fileSize: AttachmentFileStore.byteSize(fileName: fileName),
            pageCount: pageCount,
            extractedText: extractedText
        )
        context.insert(attachment)
        if let failure = persist(context) {
            // Detach first: deleting a never-saved row leaves it in the
            // meeting's in-memory `attachments` until the next save, where
            // the screen would still show it.
            attachment.meeting = nil
            context.delete(attachment)
            AttachmentFileStore.delete(fileName: fileName)
            throw failure
        }
        return attachment
    }

    /// Deletes one attachment and its file, through the same journaled path
    /// as a photo.
    func deleteAttachment(_ attachment: MeetingAttachment) throws(AppError) {
        try journaledDelete(fileNames: [attachment.fileName]) { context.delete(attachment) }
    }

    /// Deletes one of a meeting's summaries; the others are left alone.
    func deleteSummary(_ summary: Summary) throws(AppError) {
        context.delete(summary)
        try save()
    }

    // MARK: - Transcripts

    /// Replaces the misheard forms of `term` in `transcripts` and returns how
    /// many of them changed. Only the text of the lines changes; when the save
    /// fails every transcript goes back to what it was.
    @discardableResult
    func applyGlossary(_ term: GlossaryTerm, to transcripts: [Transcript]) throws(AppError) -> Int {
        let glossary = TranscriptGlossary(terms: [term])
        var previous: [(transcript: Transcript, data: Data)] = []
        for transcript in transcripts {
            let segments = transcript.segments
            let corrected = glossary.applied(to: segments)
            guard corrected != segments else { continue }
            previous.append((transcript, transcript.segmentsData))
            transcript.segments = corrected
        }
        guard !previous.isEmpty else { return 0 }
        if let failure = persist(context) {
            for item in previous { item.transcript.segmentsData = item.data }
            throw failure
        }
        return previous.count
    }

    // MARK: - Tags

    /// The existing tag whose name matches `name` case-insensitively, if any.
    /// Tag names are unique in that sense everywhere a user can create one.
    func existingTag(named name: String) throws(AppError) -> Tag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let tags = try fetchTags()
        return tags.first { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
    }

    /// Creates a tag, unless the name is blank or one with the same name
    /// already exists. Returns the new tag, or `nil` when nothing was created.
    @discardableResult
    func createTag(named name: String) throws(AppError) -> Tag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, try existingTag(named: trimmed) == nil else { return nil }
        let tag = Tag(name: trimmed)
        context.insert(tag)
        try save()
        return tag
    }

    /// Attaches the tag named `name` to `meeting`, reusing an existing tag of
    /// that name or creating one. A no-op for a blank name or a tag the
    /// meeting already carries.
    func attachTag(named name: String, to meeting: Meeting) throws(AppError) {
        guard try attach(named: name, to: meeting) else { return }
        try save()
    }

    /// Applies an auto-tagging suggestion: existing tags by id, then new names
    /// (reused when a tag of that name already exists), skipping any the
    /// meeting already carries. Saves once for the whole suggestion.
    func applyTags(ids: [UUID], newNames: [String], to meeting: Meeting) throws(AppError) {
        let tags = try fetchTags()
        let byID = Dictionary(tags.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var resolved = meeting.tags
        var namesToCreate: [String] = []
        for id in ids {
            if let tag = byID[id], !resolved.contains(where: { $0.id == id }) {
                resolved.append(tag)
            }
        }
        for name in newNames {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let existing = tags.first(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
                if !resolved.contains(where: { $0.id == existing.id }) {
                    resolved.append(existing)
                }
            } else if !namesToCreate.contains(where: { $0.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
                namesToCreate.append(trimmed)
            }
        }
        for name in namesToCreate {
            let tag = Tag(name: name)
            context.insert(tag)
            resolved.append(tag)
        }
        meeting.tags = resolved
        try save()
    }

    /// Deletes a tag. The relationship is `.nullify`, so its meetings only
    /// lose the tag.
    func deleteTag(_ tag: Tag) throws(AppError) {
        context.delete(tag)
        try save()
    }

    /// Moves every meeting tagged `source` onto `target`, then deletes
    /// `source`.
    func mergeTag(_ source: Tag, into target: Tag) throws(AppError) {
        for meeting in source.meetings where !meeting.tags.contains(where: { $0.id == target.id }) {
            meeting.tags.append(target)
        }
        context.delete(source)
        try save()
    }

    // MARK: - Folders

    @discardableResult
    func createFolder(
        name: String,
        iconName: String,
        colorHex: String,
        parent: Folder?
    ) throws(AppError) -> Folder {
        let folder = Folder(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            iconName: iconName,
            colorHex: colorHex,
            parent: parent
        )
        context.insert(folder)
        try save()
        return folder
    }

    /// Deletes a folder. Both relationships are `.nullify`, so its meetings
    /// and subfolders are detached, never deleted.
    func deleteFolder(_ folder: Folder) throws(AppError) {
        context.delete(folder)
        try save()
    }

    @discardableResult
    func createSmartFolder(name: String, filter: MeetingFilter) throws(AppError) -> SmartFolder {
        let smartFolder = SmartFolder(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            filter: filter
        )
        context.insert(smartFolder)
        if let failure = persist(context) {
            context.delete(smartFolder)
            throw failure
        }
        return smartFolder
    }

    // MARK: - Documents

    /// Deletes a generated document. Documents snapshot their sources, so
    /// nothing else is affected.
    func deleteDocument(_ document: GeneratedDocument) throws(AppError) {
        context.delete(document)
        try save()
    }

    // MARK: - Helpers

    /// Attaches (creating if needed) the tag named `name` without saving.
    /// Returns whether the meeting changed.
    @discardableResult
    private func attach(named name: String, to meeting: Meeting) throws(AppError) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let existing = try existingTag(named: trimmed) {
            guard !meeting.tags.contains(where: { $0.id == existing.id }) else { return false }
            meeting.tags.append(existing)
        } else {
            let tag = Tag(name: trimmed)
            context.insert(tag)
            meeting.tags.append(tag)
        }
        return true
    }

    private func save() throws(AppError) {
        if let failure = persist(context) { throw failure }
    }

    private func fetchTags() throws(AppError) -> [Tag] {
        do {
            return try loadTags(context)
        } catch {
            AppLog.persistence.atError.error("Failed to fetch tags code=\(error.publicLogCode, privacy: .public)")
            throw .persistenceFailed(error.localizedDescription)
        }
    }

    private func journaledDelete(fileNames: [String], mutation: () -> Void) throws(AppError) {
        // Establish a save point so rolling back a failed delete preserves
        // pending edits, such as the title of another meeting.
        if context.hasChanges, let failure = persist(context) { throw failure }
        let failure = RecordingOperationJournal.performDelete(fileNames: fileNames) {
            mutation()
            let failure = persist(context)
            if failure != nil { context.rollback() }
            return failure
        }
        if let failure { throw failure }
    }
}

extension MeetingLibrary {
    func saveDocument(artifact: ChatDocumentArtifact, origin: ChatArtifactOrigin, sources: ChatArtifactSources,
                      sessionID: UUID, updating existing: GeneratedDocument?) throws(AppError) -> GeneratedDocument {
        let document = existing ?? GeneratedDocument(title: artifact.title, bodyMarkdown: artifact.markdown,
            userPrompt: origin.question, sourceKind: sources.kind, sourceNames: sources.names,
            sourceMeetingIDs: sources.meetingIDs, generatorModelIdentifier: origin.modelIdentifier)
        let previous = existing.map { DocumentSnapshot($0) }
        document.title = artifact.title
        document.bodyMarkdown = artifact.markdown
        document.userPrompt = origin.question
        document.generatorModelIdentifier = origin.modelIdentifier
        document.sourceKind = sources.kind
        document.sourceNames = sources.names
        document.sourceMeetingIDs = sources.meetingIDs
        document.sourceChatSessionID = sessionID
        document.sourceArtifactID = artifact.id
        document.sourceArtifactVersion = artifact.version
        if existing == nil { context.insert(document) }
        if let error = persist(context) {
            if let previous { previous.restore(document) } else { context.delete(document) }
            throw error
        }
        return document
    }

    private struct DocumentSnapshot {
        let title: String, body: String, prompt: String, model: String, kind: String
        let names: Data, ids: Data
        let sessionID: UUID?, artifactID: UUID?, version: Int?

        init(_ document: GeneratedDocument) {
            title = document.title
            body = document.bodyMarkdown
            prompt = document.userPrompt
            model = document.generatorModelIdentifier
            kind = document.sourceKindRaw
            names = document.sourceNamesData
            ids = document.sourceMeetingIDsData
            sessionID = document.sourceChatSessionID
            artifactID = document.sourceArtifactID
            version = document.sourceArtifactVersion
        }

        func restore(_ document: GeneratedDocument) {
            document.title = title
            document.bodyMarkdown = body
            document.userPrompt = prompt
            document.generatorModelIdentifier = model
            document.sourceKindRaw = kind
            document.sourceNamesData = names
            document.sourceMeetingIDsData = ids
            document.sourceChatSessionID = sessionID
            document.sourceArtifactID = artifactID
            document.sourceArtifactVersion = version
        }
    }
}
