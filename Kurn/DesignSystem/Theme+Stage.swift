//
//  Theme+Stage.swift
//  Kurn
//
//  Colours for what is dark in both appearances: the recorder, the camera, the
//  Watch app, the Live Activity and the widget. The adaptive roles in `Theme`
//  do not apply there, since the backdrop does not follow the system appearance.
//

import SwiftUI

extension Theme {
    enum Stage {
        static let backdrop = Color.black
        static let primary = Color.white
        /// Status lines and supporting text (10:1 on `backdrop`).
        static let secondary = Color.white.opacity(0.7)
        /// Placeholders and captions (6:1 on `backdrop`).
        static let tertiary = Color.white.opacity(0.55)
        /// Panels and round controls on the backdrop.
        static let fill = Color.white.opacity(0.14)
        static let stroke = Color.white.opacity(0.18)
        /// `Theme.record` in dark: the live recording state, a failure, and a
        /// red control that carries a large glyph.
        static let record = Color(red: 1, green: 69 / 255, blue: 58 / 255)
        /// `Theme.accentFill` in dark: a red button with words on it.
        static let recordFill = Color(red: 217 / 255, green: 43 / 255, blue: 33 / 255)
        /// `Theme.warning` in dark: paused, and what the person highlighted.
        static let warning = Color(red: 1, green: 159 / 255, blue: 10 / 255)
        /// Behind controls that sit on the live camera image.
        static let scrim = Color.black.opacity(0.4)
        /// Groups several scrimmed controls without darkening them twice.
        static let scrimSoft = Color.black.opacity(0.25)
    }
}
