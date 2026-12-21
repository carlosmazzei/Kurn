//
//  RecorderHelpersTests.swift
//  KurnTests
//
//  The pieces split out of `RecorderViewModel` that run without a microphone:
//  storing a photo's recognized text (`PhotoTextRecognition`, with the OCR
//  replaced) and naming a microphone route from its port type
//  (`MicrophoneRouteName`). Also `WikiGenerationOutcome`'s mappings, split out
//  of `WikiCoordinator` in the same change.
//

import AVFoundation
import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

@MainActor
struct RecorderHelpersTests {

    @Test func recognizedTextIsSavedOnThePhotoRow() async throws {
        let context = ModelContext(TestModelContainer.make())
        let photo = MeetingPhoto(fileName: "\(UUID().uuidString).jpg", capturedAt: 12)
        context.insert(photo)
        try context.save()

        await PhotoTextRecognition.start(for: photo, in: context, recognize: { _ in "Roadmap Q3" }).value

        #expect(photo.recognizedText == "Roadmap Q3")
    }

    @Test func aPhotoWithNoLegibleTextKeepsNone() async throws {
        let context = ModelContext(TestModelContainer.make())
        let photo = MeetingPhoto(fileName: "\(UUID().uuidString).jpg", capturedAt: 3, recognizedText: "stale")
        context.insert(photo)
        try context.save()

        await PhotoTextRecognition.start(for: photo, in: context, recognize: { _ in nil }).value

        #expect(photo.recognizedText == nil)
    }

    @Test func aPhotoDeletedMeanwhileIsLeftAlone() async throws {
        let context = ModelContext(TestModelContainer.make())
        let photo = MeetingPhoto(fileName: "\(UUID().uuidString).jpg", capturedAt: 3)
        context.insert(photo)
        try context.save()
        let task = PhotoTextRecognition.start(for: photo, in: context, recognize: { _ in "Late" })
        context.delete(photo)
        try context.save()

        await task.value

        let remaining = try context.fetch(FetchDescriptor<MeetingPhoto>())
        #expect(remaining.isEmpty)
    }

    @Test func portTypesWithoutAUsefulNameGetALocalizedOne() {
        #expect(MicrophoneRouteName.localizedName(for: .builtInMic)
            == NSLocalizedString("recorder.mic.builtin", comment: ""))
        #expect(MicrophoneRouteName.localizedName(for: .bluetoothHFP)
            == NSLocalizedString("recorder.mic.bluetooth", comment: ""))
        #expect(MicrophoneRouteName.localizedName(for: .bluetoothLE)
            == NSLocalizedString("recorder.mic.bluetooth", comment: ""))
        #expect(MicrophoneRouteName.localizedName(for: .headsetMic)
            == NSLocalizedString("recorder.mic.headset", comment: ""))
        #expect(MicrophoneRouteName.localizedName(for: .usbAudio)
            == NSLocalizedString("recorder.mic.usb", comment: ""))
        #expect(MicrophoneRouteName.localizedName(for: .lineIn) == nil)
    }

    @Test func wikiOutcomesMapToTheLineAndTheBanner() {
        let date = Date(timeIntervalSince1970: 1_000)
        let cases: [(WikiGenerationOutcome, PostTranscriptionResult, OperationOutcome.State)] = [
            (.generated, .done, .succeeded),
            (.upToDate, .upToDate, .upToDate),
            (.notEligible(.featureOff), .skipped(code: OperationSkipReason.featureOff.code),
             .skipped(code: OperationSkipReason.featureOff.code)),
            (.deferred(code: "recording"), .skipped(code: "recording"), .skipped(code: "recording")),
            (.failed(code: "timeout"), .failed(code: "timeout"), .failed(code: "timeout")),
        ]
        for (outcome, line, state) in cases {
            #expect(outcome.postTranscriptionResult == line)
            #expect(outcome.isFailure == (line == .failed(code: "timeout")))
            let banner = outcome.operationOutcome(operation: "wiki", at: date)
            #expect(banner.operation == "wiki")
            #expect(banner.state == state)
        }
    }
}
