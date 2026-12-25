//
//  Theme+Stage.swift
//  Kurn
//
//  Colours for the two screens that are dark in both appearances: the recorder
//  and the camera. The adaptive roles in `Theme` do not apply there, since the
//  backdrop does not follow the system appearance.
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
        /// Behind controls that sit on the live camera image.
        static let scrim = Color.black.opacity(0.4)
        /// Groups several scrimmed controls without darkening them twice.
        static let scrimSoft = Color.black.opacity(0.25)
    }
}
