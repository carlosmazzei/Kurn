//
//  GeminiSpeechAudioTests.swift
//  KurnProvidersTests
//

import Foundation
import KurnProviders
import Testing

struct GeminiSpeechAudioTests {
    @Test func inlinePCMIsWrappedAsWAVEAtTheMIMETypesRate() throws {
        let pcm = Data([0, 1, 2, 3, 4, 5])
        let json = """
        {"candidates":[{"content":{"parts":[{"text":"x"},{"inlineData":{"mimeType":"audio/L16;codec=pcm;rate=16000","data":"\(pcm.base64EncodedString())"}}]}}]}
        """
        let wave = try #require(try GeminiSpeechAudio.wave(from: Data(json.utf8)))
        #expect(wave.count == 44 + pcm.count)
        #expect(String(decoding: wave.prefix(4), as: UTF8.self) == "RIFF")
        #expect(wave.suffix(pcm.count) == pcm)
    }

    @Test func aReplyWithoutAudioIsNil() throws {
        let json = #"{"candidates":[{"content":{"parts":[{"text":"no audio"}]}}]}"#
        #expect(try GeminiSpeechAudio.wave(from: Data(json.utf8)) == nil)
        #expect(try GeminiSpeechAudio.wave(from: Data(#"{}"#.utf8)) == nil)
    }

    @Test func aBodyThatIsNotAReplyThrows() {
        #expect(throws: (any Error).self) { try GeminiSpeechAudio.wave(from: Data("[1]".utf8)) }
    }
}
