import AgentHarness
import Foundation
import KurnCore

/// Counts only authorized on-device content. It never reads remote sources or logs their text.
enum ChatWorkloadEstimator {
    static func estimate(_ sources: [ChatSourceSnapshot.Source]) -> AgentWorkload {
        var units = 0
        var pages = 0
        // UTF-8 bytes conservatively bound scalar count, while transcript item limits
        // can require more pages even when the text itself is short.
        func textPages(_ text: String) -> Int { max(1, (text.utf8.count + 7_999) / 8_000) }
        for source in sources {
            if source.parts.contains(.transcript) {
                units += 1
                let bytes = source.passages.reduce(0) { $0 + $1.text.utf8.count }
                pages += max(1, max((bytes + 7_999) / 8_000, (source.passages.count + 49) / 50))
            }
            if let summary = source.summary {
                units += 1
                pages += textPages(summary)
            }
            if !source.attachments.isEmpty {
                units += 1
                pages += (source.attachments.count + 49) / 50
                for text in source.attachmentText.values { pages += textPages(text) }
            }
        }
        return AgentWorkload(sourceCount: sources.count, readableParts: units, estimatedReadPages: pages)
    }
}
