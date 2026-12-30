//
//  SummaryStatusLine.swift
//  Kurn
//
//  The one status line under a summary being generated: what the model is
//  doing, which model it is, how long the request has taken and, once text
//  arrives, how much of it there is. The time is stated here and nowhere else
//  on the screen.
//

import Foundation

enum SummaryStatusLine {
    /// "Thinking… · <model> · 0:12" before the first word, then
    /// "<model> · 0:48 · 348 words". A staged run already names its step
    /// ("Condensing part n of m…"), so it does not also say "Thinking…".
    static func text(model: String, elapsed: TimeInterval, words: Int, isStaged: Bool) -> String {
        var parts: [String] = []
        if words == 0, !isStaged {
            parts.append(NSLocalizedString("chat.thinking", comment: "Assistant thinking"))
        }
        if !model.isEmpty { parts.append(model) }
        parts.append(max(0, elapsed).rounded(.down).clockDisplay)
        if words > 0 {
            parts.append(String(
                format: NSLocalizedString("detail.summary.generating.words", comment: "Words received so far"),
                words
            ))
        }
        return parts.joined(separator: " · ")
    }
}
