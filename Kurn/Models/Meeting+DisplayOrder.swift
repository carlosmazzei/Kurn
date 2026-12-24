//
//  Meeting+DisplayOrder.swift
//  Kurn
//
//  SwiftData returns a relationship in no particular order, so anything that
//  lists a meeting's tags or speakers reads them through here and shows the
//  same order on every launch.
//

import Foundation

extension Meeting {
    /// Tags by name.
    var orderedTags: [Tag] {
        tags.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Speakers by label. The diarizer numbers labels in order of first
    /// appearance, so this is the order people enter the conversation.
    var orderedSpeakers: [Speaker] {
        speakers.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }
}
