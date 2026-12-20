//
//  ProviderHTTPHeaders.swift
//  KurnProviders
//
//  The pieces of an HTTP response the provider transport reads without
//  needing the transport: a `Retry-After` value and a vendor's JSON error
//  message. `LLMHTTP` in the app applies them to its `URLResponse`s.
//

import Foundation

public enum ProviderHTTPHeaders {
    /// Seconds to wait from a `Retry-After` header value: either a number of
    /// seconds, or an HTTP date (RFC 9110's IMF-fixdate, plus the obsolete
    /// RFC 850 and asctime forms), measured from `now` and never negative.
    /// `nil` when the value is missing, empty or neither form.
    public static func retryAfterSeconds(_ value: String?, now: Date = Date()) -> TimeInterval? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.utf8.allSatisfy({ (48...57).contains($0) }),
           let seconds = TimeInterval(raw), seconds.isFinite {
            return seconds
        }
        let formats = [
            "EEE',' dd MMM yyyy HH':'mm':'ss zzz",
            "EEEE',' dd-MMM-yy HH':'mm':'ss zzz",
            "EEE MMM d HH':'mm':'ss yyyy"
        ]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.isLenient = false
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) {
                return max(0, date.timeIntervalSince(now))
            }
        }
        return nil
    }

    /// The `error.message` of a vendor's JSON error body
    /// (`{"error": {"message": …}}`), or `nil` when the body has another shape.
    public static func errorMessage(in data: Data) -> String? {
        struct Envelope: Decodable { struct E: Decodable { let message: String }; let error: E }
        return try? JSONDecoder().decode(Envelope.self, from: data).error.message
    }
}
