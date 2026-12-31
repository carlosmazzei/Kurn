//
//  SummaryStatusLineTests.swift
//  KurnTests
//

import Foundation
import Testing
@testable import Kurn

struct SummaryStatusLineTests {
    private let thinking = NSLocalizedString("chat.thinking", comment: "")

    private func words(_ count: Int) -> String {
        String(format: NSLocalizedString("detail.summary.generating.words", comment: ""), count)
    }

    @Test func beforeTheFirstWordItSaysThinkingAndNoWordCount() {
        let line = SummaryStatusLine.text(model: "kimi", elapsed: 2.9, words: 0, isStaged: false)
        #expect(line == "\(thinking) · kimi · 0:02")
    }

    @Test func anAggregatorModelLosesItsVendor() {
        let line = SummaryStatusLine.text(
            model: "~moonshotai/kimi-pro-latest", elapsed: 2, words: 0, isStaged: false
        )
        #expect(line == "\(thinking) · kimi-pro-latest · 0:02")
    }

    @Test func aStagedRunLeavesTheStepToItsOwnLine() {
        let line = SummaryStatusLine.text(model: "on-device", elapsed: 180, words: 0, isStaged: true)
        #expect(line == "on-device · 3:00")
    }

    @Test func onceTextArrivesItCountsWords() {
        let line = SummaryStatusLine.text(model: "kimi", elapsed: 48, words: 348, isStaged: false)
        #expect(line == "kimi · 0:48 · \(words(348))")
    }

    @Test func anUnnamedModelAndAClockSetBackAreLeftOut() {
        let line = SummaryStatusLine.text(model: "", elapsed: -1, words: 5, isStaged: false)
        #expect(line == "0:00 · \(words(5))")
    }

    @Test func theBarCountsOnlyFinishedParts() {
        #expect(SummaryStatusLine.completedFraction(stage: 1, total: 5) == 0)
        #expect(SummaryStatusLine.completedFraction(stage: 5, total: 5) == 0.8)
        #expect(SummaryStatusLine.completedFraction(stage: 1, total: 0) == nil)
    }

    @Test func theLastStageIsNamedAndNotCountedAsAPart() {
        let part = String(format: NSLocalizedString("detail.summary.stage", comment: ""), 4, 4)
        #expect(SummaryStatusLine.stageText(stage: 4, total: 5) == part)
        #expect(SummaryStatusLine.stageText(stage: 5, total: 5)
            == NSLocalizedString("detail.summary.stage.final", comment: ""))
    }
}
