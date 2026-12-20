//
//  ProviderHTTPHeadersTests.swift
//  KurnProvidersTests
//
//  `Retry-After` in both of its forms and a vendor's JSON error message. The
//  app's `LLMHTTPRetryTests` covers the same through `LLMHTTP` and real
//  `HTTPURLResponse`s.
//

import Foundation
import KurnProviders
import Testing

struct ProviderHTTPHeadersTests {
    @Test func secondsAreReadAsTheyAre() {
        #expect(ProviderHTTPHeaders.retryAfterSeconds(" 30 ") == 30)
        #expect(ProviderHTTPHeaders.retryAfterSeconds("0") == 0)
    }

    @Test(arguments: [
        "Sun, 06 Nov 1994 08:49:37 GMT",
        "Sunday, 06-Nov-94 08:49:37 GMT",
        "Sun Nov  6 08:49:37 1994"
    ])
    func httpDatesAreMeasuredFromNow(_ header: String) throws {
        let now = try #require(ISO8601DateFormatter().date(from: "1994-11-06T08:47:37Z"))
        #expect(ProviderHTTPHeaders.retryAfterSeconds(header, now: now) == 120)
    }

    @Test func aPastDateMeansNowAndAnythingElseIsNil() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "1994-11-06T08:50:37Z"))
        #expect(ProviderHTTPHeaders.retryAfterSeconds("Sun, 06 Nov 1994 08:49:37 GMT", now: now) == 0)
        #expect(ProviderHTTPHeaders.retryAfterSeconds("-1") == nil)
        #expect(ProviderHTTPHeaders.retryAfterSeconds("soon") == nil)
        #expect(ProviderHTTPHeaders.retryAfterSeconds("  ") == nil)
        #expect(ProviderHTTPHeaders.retryAfterSeconds(nil) == nil)
    }

    @Test func theErrorMessageIsReadFromTheVendorsEnvelope() {
        #expect(ProviderHTTPHeaders.errorMessage(in: Data(#"{"error":{"message":"quota","type":"x"}}"#.utf8)) == "quota")
        #expect(ProviderHTTPHeaders.errorMessage(in: Data(#"{"detail":"nope"}"#.utf8)) == nil)
        #expect(ProviderHTTPHeaders.errorMessage(in: Data()) == nil)
    }
}
