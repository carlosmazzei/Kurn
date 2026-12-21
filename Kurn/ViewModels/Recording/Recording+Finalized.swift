import Foundation
import KurnCore
import SwiftData

extension Recording {
    /// Takes in what finalizing the capture file measured and what the recorder handed back: duration,
    /// size, highlights, whether the recording is ready or needs recovery (`recoveryReason`), and the
    /// photos taken during it, each inserted into `context` and sent to text recognition.
    @MainActor
    func applyFinalized(_ file: FinalizedRecordingFile, result: AudioRecordingResult?,
                        recoveryReason: CaptureRecoveryReason?, in context: ModelContext) {
        duration = file.duration
        fileSize = file.fileSize
        highlights = result?.highlights ?? highlights
        captureState = recoveryReason == nil ? .ready : .recoveryNeeded
        captureRecoveryReason = recoveryReason
        for captured in result?.photos ?? [] {
            let photo = MeetingPhoto(id: captured.id, recording: self, fileName: captured.fileName,
                                     capturedAt: captured.capturedAt, createdAt: captured.createdAt)
            context.insert(photo)
            PhotoTextRecognition.start(for: photo, in: context)
        }
    }
}
