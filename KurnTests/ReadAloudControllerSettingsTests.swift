//
//  ReadAloudControllerSettingsTests.swift
//  KurnTests
//
//  The views start reading through the Settings-layer overloads, which hand
//  the controller the configured voice. Text with nothing to say fails before
//  any engine or audio session exists, so this never builds a synthesizer
//  (see ReadAloudEngineTests for why that must not happen in a test).
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct ReadAloudControllerSettingsTests {
    private func item(_ text: String) -> ReadAloudItem {
        ReadAloudItem(id: "item-\(UUID().uuidString)", ownerID: UUID(), title: "Title",
                      subtitle: "Subtitle", spokenText: text)
    }

    @Test func toggleWithNothingToSayRecordsTheFailureOnThatItem() {
        let controller = ReadAloudController()
        let settings = MeetingFixtures.isolatedSettings()
        let empty = item("")
        controller.toggle(empty, settings: settings)
        #expect(controller.phase == .idle)
        #expect(controller.item == nil)
        #expect(controller.error(for: empty.id) != nil)
        #expect(controller.error(for: "another") == nil)
    }

    @Test func startWithNothingToSayStaysIdle() {
        let controller = ReadAloudController()
        let settings = MeetingFixtures.isolatedSettings()
        let empty = item("   ")
        controller.start(empty, settings: settings)
        #expect(!controller.isActive)
        #expect(controller.phase(for: empty.id) == .idle)
        #expect(controller.error(for: empty.id) != nil)
        controller.clearError(for: empty.id)
        #expect(controller.error(for: empty.id) == nil)
    }
}
