//
//  Theme+Motion.swift
//  Kurn
//
//  Motion tokens. Apply them with `kurnAnimation(_:value:)`, or through
//  `Theme.Motion.scroll(reduceMotion:)` for an imperative scroll, so Reduce
//  Motion is always honoured.
//

import SwiftUI

extension Theme {
    enum Motion {
        /// A state change in place: a label, a selection, a dialog.
        static let quick = Animation.easeInOut(duration: 0.2)
        /// A layout change the eye has to follow.
        static let standard = Animation.easeInOut(duration: 0.25)
        /// A surface arriving or leaving.
        static let surface = Animation.spring(duration: 0.35)

        /// For `withAnimation` around `ScrollViewProxy.scrollTo`.
        static func scroll(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : standard
        }
    }
}
