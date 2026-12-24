//
//  MeetingAudioImporterTests.swift
//  KurnTests
//
//  Audio recorded elsewhere becomes an ordinary recording segment: converted to
//  the storage format, the source left alone, nothing left behind when the file
//  is refused or the save fails. Conversion runs for real against
//  `AudioFixtures` files. Nested in `RecordingsDirectorySuite` because the
//  imported files live in the shared recordings directory across awaits.
//

import AVFoundation
import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

extension RecordingsDirectorySuite {
@MainActor
struct MeetingAudioImporterTests {

    private struct PickerFailure: Error {}

    private func makeMeeting() throws -> (Meeting, ModelContext) {
        let context = ModelContext(TestModelContainer.make())
        let meeting = try MeetingLibrary(context: context).createMeeting(title: "Planning")
        return (meeting, context)
    }

    private func storedFiles(for meeting: Meeting) -> [String] {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: AudioFileStore.recordingsDirectoryURL.path)) ?? []
        return items.filter { $0.hasPrefix(meeting.id.uuidString) }
    }

    private func cleanUp(_ meeting: Meeting) {
        for name in storedFiles(for: meeting) { AudioFileStore.delete(fileName: name) }
    }

    @Test func importsAWAVAsAStorageFormatSegmentAndKeepsTheSource() async throws {
        let (meeting, context) = try makeMeeting()
        defer { cleanUp(meeting) }
        let source = try AudioFixtures.wav(segments: [(200, 2)], sampleRate: 44_100)
        defer { try? FileManager.default.removeItem(at: source) }

        let recording = try await MeetingAudioImporter(library: MeetingLibrary(context: context))
            .importAudio(from: source, into: meeting)

        #expect(abs(recording.duration - 2) < 0.1)
        #expect(recording.isReadyForConsumption)
        #expect(recording.transcriptionStatus == .none)
        #expect(recording.fileSize > 0)
        #expect(meeting.recordings.map(\.id) == [recording.id])
        #expect(recording.fileName == AudioFileStore.fileName(meetingID: meeting.id, recordingID: recording.id))
        let stored = try AVAudioFile(forReading: recording.fileURL)
        #expect(stored.fileFormat.sampleRate == AudioRecorderService.storageSampleRate)
        #expect(stored.fileFormat.channelCount == 1)
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func aFileThatIsNotAudioIsRefusedAndLeavesNothing() async throws {
        let (meeting, context) = try makeMeeting()
        defer { cleanUp(meeting) }
        let source = AudioFixtures.tempURL(ext: "mp3")
        try Data("not audio".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let capture = ReliabilityEventCapture()
        let importer = MeetingAudioImporter(library: MeetingLibrary(context: context), recordEvent: capture.record)

        do throws(AppError) {
            try await importer.importAudio(from: source, into: meeting)
            Issue.record("an unreadable file must be refused")
        } catch {
            #expect(error.logCode == "audio_import")
        }
        #expect(storedFiles(for: meeting).isEmpty)
        #expect(meeting.recordings.isEmpty)
        #expect(capture.recorded.map(\.outcome) == [.failed])
    }

    @Test func audioTooShortToKeepIsRefused() async throws {
        let (meeting, context) = try makeMeeting()
        defer { cleanUp(meeting) }
        let source = try AudioFixtures.wav(segments: [(200, 0.1)])
        defer { try? FileManager.default.removeItem(at: source) }

        do throws(AppError) {
            try await MeetingAudioImporter(library: MeetingLibrary(context: context))
                .importAudio(from: source, into: meeting)
            Issue.record("audio too short must be refused")
        } catch {
            #expect(error.logCode == "audio_import")
        }
        #expect(storedFiles(for: meeting).isEmpty)
    }

    @Test func aSaveFailureRemovesTheConvertedFile() async throws {
        let (meeting, context) = try makeMeeting()
        defer { cleanUp(meeting) }
        let source = try AudioFixtures.wav(segments: [(200, 1)])
        defer { try? FileManager.default.removeItem(at: source) }
        let failing = MeetingLibrary(context: context, persist: { _ in .persistenceFailed("disk") })

        do throws(AppError) {
            try await MeetingAudioImporter(library: failing).importAudio(from: source, into: meeting)
            Issue.record("a failed save must not report success")
        } catch {
            #expect(error.logCode == AppError.persistenceFailed("").logCode)
        }
        #expect(storedFiles(for: meeting).isEmpty)
        #expect(meeting.recordings.isEmpty)
    }

    @Test func aCancelledImportStoresNothing() async throws {
        let (meeting, context) = try makeMeeting()
        defer { cleanUp(meeting) }
        let capture = ReliabilityEventCapture()
        let importer = MeetingAudioImporter(
            library: MeetingLibrary(context: context),
            convert: { _, _, _ in 1 },
            recordEvent: capture.record
        )

        let task = Task {
            _ = try await importer.importAudio(from: URL(fileURLWithPath: "/tmp/memo.m4a"), into: meeting)
        }
        task.cancel()
        _ = await task.result

        #expect(meeting.recordings.isEmpty)
        #expect(capture.recorded.map(\.outcome) == [.cancelled])
    }

    @Test func theRecordingDateComesFromTheFile() throws {
        let source = try AudioFixtures.wav(segments: [(200, 1)])
        defer { try? FileManager.default.removeItem(at: source) }
        let past = Date(timeIntervalSinceNow: -86_400)
        try FileManager.default.setAttributes([.creationDate: past], ofItemAtPath: source.path)
        let now = Date()

        #expect(abs(MeetingAudioImporter.recordingDate(of: source, now: now).timeIntervalSince(past)) < 1)
        let missing = URL(fileURLWithPath: "/tmp/does-not-exist-\(UUID().uuidString).m4a")
        #expect(MeetingAudioImporter.recordingDate(of: missing, now: now) == now)
    }

    @Test func aSharedAudioFileStartsANewMeetingNamedAfterIt() async throws {
        let context = ModelContext(TestModelContainer.make())
        let source = try AudioFixtures.wav(
            segments: [(200, 1)],
            at: FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent("Client call.wav")
        )
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        let viewModel = AttachToMeetingViewModel(files: [source], modelContext: context, bitRate: 48_000)
        #expect(viewModel.includesAudio)

        await viewModel.attachToNewMeeting()

        let meeting = try #require(try context.fetch(FetchDescriptor<Meeting>()).first)
        defer { cleanUp(meeting) }
        #expect(meeting.title == "Client call")
        #expect(meeting.recordings.count == 1)
        #expect(viewModel.attachedMeetingTitle == "Client call")
        #expect(viewModel.error == nil)
    }

    @Test func theMeetingScreenImportsAndSurfacesFailures() async throws {
        let (meeting, context) = try makeMeeting()
        defer { cleanUp(meeting) }
        let source = try AudioFixtures.wav(segments: [(200, 1)])
        defer { try? FileManager.default.removeItem(at: source) }
        let viewModel = MeetingAudioImportViewModel()
        viewModel.requestImport()
        #expect(viewModel.isShowingImporter)

        await viewModel.importPicked(.success([source]), into: meeting, context: context, bitRate: 48_000)
        #expect(viewModel.error == nil)
        #expect(!viewModel.isImporting)
        #expect(meeting.recordings.count == 1)

        await viewModel.importPicked(.success([]), into: meeting, context: context, bitRate: 48_000)
        #expect(viewModel.error == nil)
        await viewModel.importPicked(.failure(PickerFailure()), into: meeting, context: context, bitRate: 48_000)
        #expect(viewModel.error?.logCode == "audio_import")
    }

    @Test func onlyLocalAudioAndPDFFilesAreImportable() {
        #expect(ImportableFileKind(url: URL(fileURLWithPath: "/tmp/a.M4A")) == .audio)
        #expect(ImportableFileKind(url: URL(fileURLWithPath: "/tmp/a.mp3")) == .audio)
        #expect(ImportableFileKind(url: URL(fileURLWithPath: "/tmp/a.wav")) == .audio)
        #expect(ImportableFileKind(url: URL(fileURLWithPath: "/tmp/a.pdf")) == .document)
        #expect(ImportableFileKind(url: URL(fileURLWithPath: "/tmp/a.txt")) == nil)
        #expect(ImportableFileKind(url: URL(string: "https://example.com/a.mp3")!) == nil)
        #expect(IncomingFileInbox.accepts(URL(fileURLWithPath: "/tmp/a.mp3")))
    }
}
}
