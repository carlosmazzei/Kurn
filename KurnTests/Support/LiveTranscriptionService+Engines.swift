#if canImport(FluidAudio)
import FluidAudio
import KurnCore
@testable import Kurn

extension LiveTranscriptionService {
    /// A service over scripted FluidAudio engines, which cover the on-device
    /// adapter along with the service.
    convenience init(
        engineFactory: @escaping @MainActor @Sendable (MeetingLanguage, FluidAudioLiveModel) async throws -> any StreamingAsrManager
    ) {
        self.init(makeTranscriber: { source, language in
            guard case .onDevice(let model) = source else { throw LiveTranscriptionStopped(code: "unexpected_source") }
            return FluidAudioLiveTranscriber(engine: try await engineFactory(language, model))
        })
    }
}
#endif
