//
//  Theme+Color.swift
//  Kurn
//
//  Adaptive colour roles, derived from the iOS design handoff. They follow the
//  system appearance, contrast and presentation level through UIKit traits, so
//  this file is in the app only: the Watch app and the Live Activity are dark
//  in both appearances and take `Theme.Stage`.
//

import SwiftUI

/// Semantic colour roles: pick a role, not a raw palette colour.
///
/// - `ink` — the label colour (black in light, white in dark): selected chips,
///   primary filled buttons, active toolbar controls, progress fills.
/// - `onInk` — text/glyph drawn on an `ink`-filled control.
/// - `link` — blue: inline text actions ("Add…"), checkmarks in selectable
///   lists, selection indicators, a search field's Cancel.
/// - `record` — red: the Record action and the live recording state only.
/// - `destructive` — red: delete/remove/reset actions and failure states only.
/// - `indicator` — grey glyphs in list rows (favourite, transcript, summary).
/// - `favorite` — amber: the favourited star in the meeting toolbar.
///
/// Red never appears outside `record`/`destructive`.
///
/// In dark mode a sheet is raised above the screen behind it, and iOS lightens
/// its own colours there. The page, card, fill, separator and status colours
/// do the same, so a sheet never shows the black of the main screens.
extension Theme {
    // MARK: - Palette

    /// App background (behind scroll content). Pure black in dark mode,
    /// #1C1C1E in a sheet.
    static let background = adaptive(dark: 0x000000, raised: 0x1C1C1E, light: nil, lightSystem: .systemGroupedBackground)
    /// "Paper" surface for long reading text (summary, transcript, wiki,
    /// documents).
    static let readingBackground = Color(uiColor: .systemBackground)
    /// Elevated surface for cards / grouped rows (#1C1C1E in dark,
    /// #2C2C2E in a sheet).
    static let surface = adaptive(dark: 0x1C1C1E, raised: 0x2C2C2E, light: nil, lightSystem: .secondarySystemGroupedBackground)
    /// Subtle fill (chips, icon wells) — opaque #2C2C2E in dark, #3A3A3C
    /// in a sheet.
    static let fill = Color(uiColor: UIColor { t in
        if t.userInterfaceStyle == .dark {
            let isHigh = t.accessibilityContrast == .high
            if t.userInterfaceLevel == .elevated { return UIColor(rgb: isHigh ? 0x48484A : 0x3A3A3C) }
            return UIColor(rgb: isHigh ? 0x3A3A3C : 0x2C2C2E)
        }
        return t.accessibilityContrast == .high ? UIColor.systemGray4 : UIColor.systemGray5
    })

    /// Brand / record / destructive accent. Light mode uses a deeper red
    /// (#B31912, 7.1:1 on white and >6.0:1 on tinted pills) so red text/glyphs
    /// on light cards and status badges meet WCAG AA 4.5:1 contrast.
    ///
    /// Deprecated in spirit: use `record` or `destructive`; no new call sites.
    static let accent = adaptive(dark: 0xFF453A, raised: 0xFF7066, light: 0xB31912, lightSystem: .systemRed)
    /// Filled button background for destructive primary actions with white text
    /// (#D92B21: 4.86:1 with white text and 3.50:1 against #1C1C1E; #DE3027 in a dark sheet, 3.02:1 against #2C2C2E).
    static let accentFill = adaptive(dark: 0xD92B21, raised: 0xDE3027, light: 0xD92B21, lightSystem: .systemRed)
    /// Status green: #32D74B in dark (8.9:1 on #1C1C1E), #116629 in light (7.07:1 on white, >6.0:1 on tinted pill).
    static let success = adaptive(dark: 0x32D74B, light: 0x116629, lightSystem: .systemGreen)
    /// Interactive / informational blue: #409CFF in dark (6.1:1 on #1C1C1E), #004A9F in light (8.4:1 on white).
    static let info = adaptive(dark: 0x409CFF, raised: 0x5AAAFF, light: 0x004A9F, lightSystem: .systemBlue)
    /// Status amber: #FF9F0A in dark (8.3:1 on #1C1C1E), #854600 in light (7.16:1 on white, >6.0:1 on tinted pill).
    static let warning = adaptive(dark: 0xFF9F0A, light: 0x854600, lightSystem: .systemOrange)
    /// Camera viewfinder focus/zoom accent over dark live preview.
    static let cameraAccent = Color(hex: "#FFD60A")

    /// Hairline separator matching the mock (#38383A opaque in dark; boosted under Increase Contrast).
    static let separator = Color(uiColor: UIColor { t in
        if t.userInterfaceStyle == .dark {
            let isHigh = t.accessibilityContrast == .high
            if t.userInterfaceLevel == .elevated { return UIColor(rgb: isHigh ? 0x636366 : 0x48484A) }
            return UIColor(rgb: isHigh ? 0x545458 : 0x38383A)
        }
        return t.accessibilityContrast == .high ? UIColor.opaqueSeparator : UIColor.separator
    })

    // MARK: - Colour roles

    /// Label colour (black in light, white in dark): selected chips, primary
    /// filled buttons, active toolbar controls, progress fills. Not
    /// `Color.primary`, which a translucent sheet blends into its glass.
    static let ink = Color(uiColor: .label)
    /// Text/glyph drawn on an `ink`-filled control.
    static let onInk = Color(uiColor: .systemBackground)
    /// Red: the Record action and the live recording state only. The same red
    /// in a sheet, because it fills the control.
    static let record = adaptive(dark: 0xFF453A, light: 0xB31912, lightSystem: .systemRed)
    /// Red: delete/remove/reset actions and failure states only.
    static let destructive = accent
    /// Blue: inline text actions ("Add…", checkmarks in selectable lists,
    /// selection indicators, a search field's Cancel).
    static let link = info
    /// Grey glyph indicators in list rows (favourite, transcript, summary).
    /// The prototype's lighter grey (#A5A5AA) fails 3:1 against the dark
    /// background, so this stays at `textTertiary`.
    static let indicator = textTertiary
    /// Amber star for the favourite toggle in the meeting toolbar.
    static let favorite = warning
    /// Text/glyph drawn on `record` or `accentFill`, which are the same red in
    /// both appearances.
    static let onAccent = Color.white

    /// The one tint strength for a coloured surface behind its own colour: a
    /// notice, a speaker avatar, a dialog's icon. Any stronger and the dark
    /// red written on its own wash over a card drops to 4.5:1 or below.
    static func wash(_ color: Color) -> Color { color.opacity(0.09) }

    // MARK: - Text

    static let textPrimary = Color.primary
    static let textSecondary = Color(uiColor: UIColor { t in
        if t.userInterfaceStyle == .dark {
            return UIColor.white.withAlphaComponent(t.accessibilityContrast == .high ? 0.88 : 0.74)
        }
        return t.accessibilityContrast == .high ? UIColor(rgb: 0x3A3A3E) : UIColor(rgb: 0x48484D)
    })
    /// Secondary/metadata text token guaranteed to meet >= 4.5:1 contrast on
    /// both `background` and `surface` in dark and light appearances.
    static let textTertiary = Color(uiColor: UIColor { t in
        if t.userInterfaceStyle == .dark {
            return UIColor.white.withAlphaComponent(t.accessibilityContrast == .high ? 0.82 : 0.68)
        }
        return t.accessibilityContrast == .high ? UIColor(rgb: 0x3A3A3E) : UIColor(rgb: 0x56565C)
    })
    /// Decorative-only tertiary token for non-text borders and inactive rules
    /// that do not carry readable information.
    static let decorationTertiary = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.3)
            : UIColor.tertiaryLabel
    })

    // MARK: - Helpers

    /// `raised` replaces `dark` in a sheet.
    private static func adaptive(dark: Int, raised: Int? = nil, light: Int?, lightSystem: UIColor) -> Color {
        Color(uiColor: UIColor { t in
            if t.userInterfaceStyle == .dark {
                return UIColor(rgb: t.userInterfaceLevel == .elevated ? raised ?? dark : dark)
            }
            if let light { return UIColor(rgb: light) }
            return lightSystem
        })
    }
}

private extension UIColor {
    convenience init(rgb: Int) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
