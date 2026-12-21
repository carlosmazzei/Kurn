//
//  PhotoTextRecognition.swift
//  Kurn
//
//  Reads the text in a photo taken during a recording and stores it on the
//  photo's row, split out of `RecorderViewModel`, which starts it for each
//  photo once the recording is saved.
//

import Foundation
import KurnCore
import SwiftData

@MainActor
enum PhotoTextRecognition {
    /// On-device OCR (Vision) over a just-captured photo, best-effort and
    /// off-main. Never fails the capture itself — a failure just leaves
    /// `recognizedText` nil, same as a photo with no legible text.
    @discardableResult
    static func start(
        for photo: MeetingPhoto,
        in modelContext: ModelContext,
        recognize: @escaping @Sendable (URL) async -> String? = { await PhotoTextRecognizer.recognizeText(at: $0) }
    ) -> Task<Void, Never> {
        let photoID = photo.id
        let url = photo.fileURL
        return Task {
            let operationID = OperationID()
            do {
                let text = try await withResourceReservation(.photoTextRecognition) {
                    await Task.detached(priority: .utility) {
                        await recognize(url)
                    }.value
                }
                let descriptor = FetchDescriptor<MeetingPhoto>(predicate: #Predicate { $0.id == photoID })
                if let row = try? modelContext.fetch(descriptor).first {
                    row.recognizedText = text
                    if let saveFailure = modelContext.saveOrError() {
                        throw saveFailure
                    }
                }
                ReliabilityLog.record(ReliabilityEvent(
                    operationID: operationID,
                    operation: "photo_ocr",
                    outcome: .succeeded
                ))
            } catch {
                ReliabilityLog.record(ReliabilityEvent(
                    operationID: operationID,
                    operation: "photo_ocr",
                    outcome: .failed,
                    code: error.publicLogCode
                ))
            }
        }
    }
}
