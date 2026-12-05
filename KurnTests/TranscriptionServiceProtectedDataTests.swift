import Foundation
import KurnCore
import Testing
@testable import Kurn

@Suite("TranscriptionService protected-data ordering")
struct TranscriptionServiceProtectedDataTests {
    private static let regions = [
        SpeechRegion(start: 0.2, end: 1.2),
        SpeechRegion(start: 1.8, end: 2.8)
    ]

    private static func fixture() throws -> URL {
        try AudioFixtures.wav(segments: [(220, 3.0)])
    }

    private static func config() -> PipelineConfiguration {
        var config = PipelineConfiguration()
        config.preprocessing = .none
        config.transcription = .appleSpeech
        config.diarization = .heuristic
        return config
    }

    private static func singleSpeakerOutcome() -> DiarizationOutcome {
        DiarizationOutcome(turns: [
            SpeakerTurn(speakerLabel: "Speaker 1", start: 0.0, end: 3.0)
        ])
    }

    @Test func protectedDataIsAvailableBeforeDiarizingPreprocessedAudio() async throws {
        let url = try Self.fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let harness = FakeEngines(regions: Self.regions)
        let eventLog = Locked<[String]>([])
        harness.diarizer.setEventLog(eventLog)
        var engines = harness.catalog
        engines.awaitProtectedData = {
            eventLog.write { $0.append("protected data") }
        }
        engines.observeProtectedDataLoss = {
            eventLog.write { $0.append("observe") }
            return { false }
        }
        var config = Self.config()
        config.diarizationPreprocessingEnabled = true

        _ = try await TranscriptionService(engines: engines).transcribe(
            fileURL: url,
            fileName: "fixture.wav",
            language: .english,
            config: config
        )

        #expect(eventLog.read { $0 } == ["observe", "protected data", "diarizer"])
    }

    @Test func protectedDataWaitIsSkippedWhenDiarizationPreprocessingIsDisabled() async throws {
        let url = try Self.fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let harness = FakeEngines(regions: Self.regions)
        let eventLog = Locked<[String]>([])
        let lossObservationCount = Locked(0)
        harness.diarizer.setEventLog(eventLog)
        var engines = harness.catalog
        engines.awaitProtectedData = {
            eventLog.write { $0.append("protected data") }
        }
        engines.observeProtectedDataLoss = {
            lossObservationCount.write { $0 += 1 }
            return { false }
        }
        var config = Self.config()
        config.diarizationPreprocessingEnabled = false

        _ = try await TranscriptionService(engines: engines).transcribe(
            fileURL: url,
            fileName: "fixture.wav",
            language: .english,
            config: config
        )

        #expect(eventLog.read { $0 } == ["diarizer"])
        #expect(lossObservationCount.read { $0 } == 0)
    }

    @Test func retriesWhenProtectedDataIsLostDuringDiarization() async throws {
        let url = try Self.fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let harness = FakeEngines(regions: Self.regions)
        let eventLog = Locked<[String]>([])
        let lossObservationCount = Locked(0)
        harness.diarizer.setEventLog(eventLog)
        var engines = harness.catalog
        engines.awaitProtectedData = {
            eventLog.write { $0.append("protected data") }
        }
        engines.observeProtectedDataLoss = {
            eventLog.write { $0.append("observe") }
            let attempt = lossObservationCount.read { $0 }
            lossObservationCount.write { $0 += 1 }
            return { attempt == 0 }
        }
        harness.diarizer.setOutcome(Self.singleSpeakerOutcome())
        var config = Self.config()
        config.diarizationPreprocessingEnabled = true

        _ = try await TranscriptionService(engines: engines).transcribe(
            fileURL: url,
            fileName: "fixture.wav",
            language: .english,
            config: config
        )

        #expect(eventLog.read { $0 } == [
            "observe", "protected data", "diarizer",
            "observe", "protected data", "diarizer"
        ])
        #expect(lossObservationCount.read { $0 } == 2)
    }

    @Test func keepsMultiSpeakerOutcomeWhenProtectedDataIsLost() async throws {
        let url = try Self.fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let harness = FakeEngines(regions: Self.regions)
        let eventLog = Locked<[String]>([])
        harness.diarizer.setEventLog(eventLog)
        var engines = harness.catalog
        engines.awaitProtectedData = {
            eventLog.write { $0.append("protected data") }
        }
        engines.observeProtectedDataLoss = {
            eventLog.write { $0.append("observe") }
            return { true }
        }
        var config = Self.config()
        config.diarizationPreprocessingEnabled = true

        _ = try await TranscriptionService(engines: engines).transcribe(
            fileURL: url,
            fileName: "fixture.wav",
            language: .english,
            config: config
        )

        #expect(harness.diarizer.requests.count == 1)
        #expect(eventLog.read { $0 } == ["observe", "protected data", "diarizer"])
    }

    @Test func stopsRetryingAfterThreeProtectedDataLosses() async throws {
        let url = try Self.fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let harness = FakeEngines(regions: Self.regions)
        let eventLog = Locked<[String]>([])
        harness.diarizer.setEventLog(eventLog)
        harness.diarizer.setOutcome(Self.singleSpeakerOutcome())
        var engines = harness.catalog
        engines.awaitProtectedData = {
            eventLog.write { $0.append("protected data") }
        }
        engines.observeProtectedDataLoss = {
            eventLog.write { $0.append("observe") }
            return { true }
        }
        var config = Self.config()
        config.diarizationPreprocessingEnabled = true

        _ = try await TranscriptionService(engines: engines).transcribe(
            fileURL: url,
            fileName: "fixture.wav",
            language: .english,
            config: config
        )

        #expect(harness.diarizer.requests.count == 3)
        #expect(eventLog.read { $0 } == [
            "observe", "protected data", "diarizer",
            "observe", "protected data", "diarizer",
            "observe", "protected data", "diarizer"
        ])
    }
}
