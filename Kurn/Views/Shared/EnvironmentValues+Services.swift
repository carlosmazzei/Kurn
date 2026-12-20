//
//  EnvironmentValues+Services.swift
//  Kurn
//
//  Process-wide services a screen needs, reached through the environment
//  rather than a `.shared` singleton named in the view, so a preview or a test
//  host can put another one in place.
//

import SwiftUI

extension EnvironmentValues {
    /// The breaker that pauses automatic cloud work for a failing provider;
    /// Settings shows and resets it.
    @Entry var providerCircuitBreaker: ProviderCircuitBreaker = .shared
}
