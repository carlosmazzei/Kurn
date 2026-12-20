//
//  ReadAloudController+Settings.swift
//  Kurn
//
//  The views start reading with the voice chosen in Settings → Read Aloud.
//  The controller in Services/ takes the provider and preferences as values
//  and never names the Settings layer (`lower-layer-dependency`).
//

import Foundation
import KurnCore

extension ReadAloudController {
    /// Start `item` with the configured voice, or pause/resume it when it is already reading.
    func toggle(_ item: ReadAloudItem, settings: AppSettings) {
        toggle(item, provider: settings.speechProvider, preferences: settings.readAloud)
    }

    /// Start `item` with the configured voice.
    func start(_ item: ReadAloudItem, settings: AppSettings) {
        start(item, provider: settings.speechProvider, preferences: settings.readAloud)
    }
}
