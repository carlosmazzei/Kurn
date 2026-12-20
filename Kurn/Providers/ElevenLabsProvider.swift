//
//  ElevenLabsProvider.swift
//  Kurn
//
//  ElevenLabs: transcription-only vendor (Scribe speech-to-text), so it
//  conforms to `TranscriptionProvider` and not to `LLMProvider` — there is no
//  text-generation route to stub. It plugs into the same
//  `ProviderFactory`/Settings/consent machinery as OpenAI and Groq:
//  `AIProviderKind.elevenLabs`/`AIProvider.supportsTranscription` is what makes
//  it selectable in the transcription-provider picker, and
//  `AIProvider.supportsSummarization == false` is what keeps it out of the
//  summary-provider picker. Its text-to-speech route is a separate seam,
//  `ElevenLabsSpeechProvider` (read aloud).
//

import Foundation
import KurnCore
import KurnProviders

struct ElevenLabsProvider: TranscriptionProvider {
    let provider: AIProvider

    private let apiKey: String
    private let session: URLSession
    private let transcriptionModel: String
    private let largeTransferPolicy: LargeTransferPolicy

    init(
        provider: AIProvider = .elevenLabs,
        apiKey: String,
        transcriptionModel: String = "scribe_v1",
        session: URLSession = .shared,
        largeTransferPolicy: LargeTransferPolicy = .wifiOnly
    ) {
        self.provider = provider
        self.apiKey = apiKey
        self.transcriptionModel = transcriptionModel
        self.session = session
        self.largeTransferPolicy = largeTransferPolicy
    }

    // MARK: - Transcription (Scribe)

    func transcribe(
        audioData: Data,
        fileName: String,
        language: MeetingLanguage
    ) async throws -> RawTranscript {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)
        let url = try LLMHTTP.requireEndpoint(provider: provider, path: "speech-to-text")

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = LLMHTTP.transcriptionTimeout
        // ElevenLabs uses its own header, not `Authorization: Bearer` — the
        // one real divergence from the OpenAI-compatible Whisper route.
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )

        var fields: [(name: String, value: String)] = [
            ("model_id", transcriptionModel),
            ("diarize", "true")
        ]
        if let code = language.whisperCode {
            fields.append(("language_code", code))
        }
        // Diarization is always requested: it costs nothing extra to ask for,
        // and whether it's actually *used* (vs. the app's own diarizers) is
        // decided independently by `DiarizationEngine.transcriptionProviderNative`
        // — see `RawTranscript.speakerTurns` and
        // `TranscriptionService.nativeDiarizationOutcome`.

        request.httpBody = multipartBody(
            boundary: boundary,
            fields: fields,
            file: MultipartFile(field: "file", name: fileName, data: audioData, mimeType: "audio/m4a")
        )
        largeTransferPolicy.apply(to: &request)

        AppLog.transcription.atInfo.info("ElevenLabsProvider: transcribing \(audioData.count, privacy: .public) bytes via \(provider.displayName, privacy: .public), model=\(transcriptionModel, privacy: .public)")

        let data: Data
        do {
            data = try await LLMHTTP.sendValidated(
                request,
                session: session,
                policy: .automated(totalDeadline: request.timeoutInterval)
            ).0
        } catch {
            let code = (error as? AppError)?.logCode ?? "unexpected"
            AppLog.transcription.atError.error("ElevenLabsProvider: transcription request failed for \(provider.displayName, privacy: .public) code=\(code, privacy: .public)")
            throw error
        }

        return try Self.transcript(from: data, provider: provider)
    }

    /// Decode one Scribe response into a `RawTranscript` (KurnProviders'
    /// `ScribeTranscript`, which also groups `speaker_id` into turns). `static`
    /// so it is reachable from tests with a captured response and no network.
    static func transcript(from data: Data, provider: AIProvider) throws -> RawTranscript {
        do {
            let transcript = try ScribeTranscript.decode(data)
            AppLog.transcription.atInfo.info("ElevenLabsProvider: transcription succeeded for \(provider.displayName, privacy: .public), spans=\(transcript.spans.count, privacy: .public), speakerTurns=\(transcript.speakerTurns?.count ?? 0, privacy: .public)")
            return transcript
        } catch {
            AppLog.transcription.atError.error("ElevenLabsProvider: failed to decode transcription response from \(provider.displayName, privacy: .public) code=decode_failed")
            throw AppError.decodingError(error.localizedDescription)
        }
    }

    private func multipartBody(
        boundary: String,
        fields: [(name: String, value: String)],
        file: MultipartFile
    ) -> Data {
        var body = Data()
        for field in fields {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(field.name)\"\r\n\r\n".utf8))
            body.append(Data("\(field.value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(file.field)\"; filename=\"\(file.name)\"\r\n".utf8))
        body.append(Data("Content-Type: \(file.mimeType)\r\n\r\n".utf8))
        body.append(file.data)
        body.append(Data("\r\n".utf8))
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }
}

private struct MultipartFile {
    let field: String
    let name: String
    let data: Data
    let mimeType: String
}
