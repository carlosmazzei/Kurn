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
    /// "Thinking · <model> · 0:12" before the first word, then
    /// "<model> · 0:48 · 348 words". A staged run already names its step
    /// ("Condensing part n of m…"), so it does not also say "Thinking".
    /// An empty `model` gives the shorter line for when the full one does not fit.
    static func text(model: String, elapsed: TimeInterval, words: Int, isStaged: Bool) -> String {
        var parts: [String] = []
        if words == 0, !isStaged {
            parts.append(NSLocalizedString("chat.thinking", comment: "Assistant thinking"))
        }
        let name = shortName(of: model)
        if !name.isEmpty { parts.append(name) }
        parts.append(max(0, elapsed).rounded(.down).clockDisplay)
        if words > 0 {
            parts.append(String(
                format: NSLocalizedString("detail.summary.generating.words", comment: "Words received so far"),
                words
            ))
        }
        return parts.joined(separator: " · ")
    }

    /// The step of a staged run. Its last stage is not another part: it writes
    /// the summary from the parts' notes, so it is named and not counted.
    static func stageText(stage: Int, total: Int) -> String {
        guard stage < total else {
            return NSLocalizedString("detail.summary.stage.final", comment: "Writing the summary from the condensed parts")
        }
        return String(
            format: NSLocalizedString("detail.summary.stage", comment: "Condensing part n of m"),
            stage, total - 1
        )
    }

    /// How full the bar is while part `stage` of `total` is being worked on:
    /// only the parts before it are done, so the bar never reads as finished
    /// during the last one.
    static func completedFraction(stage: Int, total: Int) -> Double? {
        guard total > 0 else { return nil }
        return Double(min(max(stage - 1, 0), total)) / Double(total)
    }

    /// An aggregator's ID is "vendor/model"; the line has room for the model only.
    private static func shortName(of model: String) -> String {
        model.split(separator: "/").last.map(String.init) ?? ""
    }
}
