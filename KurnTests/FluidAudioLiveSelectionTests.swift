#if canImport(FluidAudio)
import KurnCore
import Testing
@testable import Kurn

/// Choosing Nemotron Unified never downloads, and checks the disk only for a
/// language it can transcribe.
struct FluidAudioLiveSelectionTests {
    @Test func unsupportedUnifiedLanguageNeverProbesTheInstallation() async {
        let probes = Recorded<Int>()
        await #expect(throws: AppError.self) {
            _ = try await FluidAudioLiveTranscriber.load(.nemotronUnified, language: .japanese) { probes.append(1); return false }
        }
        #expect(probes.values.isEmpty)
    }

    @Test(arguments: [MeetingLanguage.english, .portuguese, .autoDetect])
    func missingUnifiedWeightsAreAnErrorNotADownload(language: MeetingLanguage) async {
        let probes = Recorded<Int>()
        await #expect(throws: AppError.self) {
            _ = try await FluidAudioLiveTranscriber.load(.nemotronUnified, language: language) { probes.append(1); return false }
        }
        #expect(probes.values.count == 1)
    }

    @MainActor
    @Test func theServiceNeedsConsentAndShowsAMissingModelAsUnavailable() async {
        let loads = Recorded<Int>()
        let service = LiveTranscriptionService(makeTranscriber: { _, language in
            loads.append(1)
            return try await FluidAudioLiveTranscriber.load(.nemotronUnified, language: language) { false }
        })
        await service.start(language: .english, modelsConsented: false, model: .nemotronUnified)
        #expect(loads.values.isEmpty)
        #expect(service.isUnavailable)

        await service.start(language: .english, modelsConsented: true, model: .nemotronUnified)
        #expect(loads.values.count == 1)
        #expect(service.isUnavailable)
        #expect(!service.isActive)
        #expect(!service.isLoading)
        #expect(service.partialText.isEmpty)
    }
}
#endif
