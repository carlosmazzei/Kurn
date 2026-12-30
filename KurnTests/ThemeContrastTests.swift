//
//  ThemeContrastTests.swift
//  KurnTests
//
//  Verifies that `Theme` tokens resolve across light/dark appearances and
//  normal/increased contrast, and that readable text/status/button tokens
//  meet WCAG AA (>= 4.5:1) contrast (U2 / G3).
//

import SwiftUI
import Testing
import UIKit
@testable import Kurn

struct ThemeContrastTests {
    private struct RGBA: Equatable {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let alpha: CGFloat
    }

    /// The main screens, and a sheet above them.
    private static let levels: [UIUserInterfaceLevel] = [.base, .elevated]

    private func traits(
        style: UIUserInterfaceStyle,
        contrast: UIAccessibilityContrast = .normal,
        level: UIUserInterfaceLevel = .base
    ) -> UITraitCollection {
        UITraitCollection(mutations: { mutable in
            mutable.userInterfaceStyle = style
            mutable.userInterfaceLevel = level
            mutable.accessibilityContrast = contrast
        })
    }

    private func rgba(_ color: Color, traits: UITraitCollection) -> RGBA {
        let resolved = UIColor(color).resolvedColor(with: traits)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGBA(red: r, green: g, blue: b, alpha: a)
    }

    private func composite(_ fg: RGBA, over bg: RGBA) -> RGBA {
        let alpha = fg.alpha
        return RGBA(
            red: fg.red * alpha + bg.red * (1 - alpha),
            green: fg.green * alpha + bg.green * (1 - alpha),
            blue: fg.blue * alpha + bg.blue * (1 - alpha),
            alpha: 1
        )
    }

    private func relativeLuminance(_ color: RGBA) -> Double {
        func linear(_ channel: CGFloat) -> Double {
            let value = Double(channel)
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }

    private func contrastRatio(foreground: Color, background: Color, traits: UITraitCollection) -> Double {
        contrastRatio(foreground: foreground, background: rgba(background, traits: traits), traits: traits)
    }

    private func contrastRatio(foreground: Color, background bg: RGBA, traits: UITraitCollection) -> Double {
        let fg = composite(rgba(foreground, traits: traits), over: bg)
        let l1 = relativeLuminance(fg)
        let l2 = relativeLuminance(bg)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    @Test(arguments: levels)
    func readableTextTokensMeetWCAGAAAcrossAppearancesAndContrastLevels(level: UIUserInterfaceLevel) {
        for style in [UIUserInterfaceStyle.light, .dark] {
            for contrast in [UIAccessibilityContrast.normal, .high] {
                let collection = traits(style: style, contrast: contrast, level: level)
                for background in [Theme.surface, Theme.background] {
                    let secondaryRatio = contrastRatio(foreground: Theme.textSecondary, background: background, traits: collection)
                    let tertiaryRatio = contrastRatio(foreground: Theme.textTertiary, background: background, traits: collection)
                    #expect(secondaryRatio >= 4.5, "textSecondary contrast \(secondaryRatio) < 4.5 for \(style)/\(contrast)")
                    #expect(tertiaryRatio >= 4.5, "textTertiary contrast \(tertiaryRatio) < 4.5 for \(style)/\(contrast)")
                }
            }
        }
    }

    @Test(arguments: levels)
    func statusAndButtonFillTokensMeetWCAGAAContrast(level: UIUserInterfaceLevel) {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let collection = traits(style: style, level: level)
            for token in [Theme.accent, Theme.success, Theme.info, Theme.warning] {
                let ratio = contrastRatio(foreground: token, background: Theme.surface, traits: collection)
                #expect(ratio >= 4.5, "status token contrast \(ratio) < 4.5 for \(style)")
            }
            for fill in [Theme.accentFill] {
                #expect(contrastRatio(foreground: .white, background: fill, traits: collection) >= 4.5)
                #expect(contrastRatio(foreground: fill, background: Theme.surface, traits: collection) >= 3.0)
            }
        }
    }

    /// A notice writes its colour on a wash of the same colour, which sits on a
    /// card or a page.
    @Test(arguments: levels)
    func statusTextStaysReadableOnItsOwnWash(level: UIUserInterfaceLevel) {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let collection = traits(style: style, level: level)
            for token in [Theme.warning, Theme.accent, Theme.success, Theme.info] {
                for base in [Theme.surface, Theme.background, Theme.readingBackground] {
                    let washed = composite(rgba(Theme.wash(token), traits: collection), over: rgba(base, traits: collection))
                    let ratio = contrastRatio(foreground: token, background: washed, traits: collection)
                    #expect(ratio >= 4.5, "washed status contrast \(ratio) < 4.5 for \(style)")
                }
            }
        }
    }

    @Test(arguments: levels)
    func labelsOnRedFillsMeetWCAGAA(level: UIUserInterfaceLevel) {
        for style in [UIUserInterfaceStyle.light, .dark] {
            #expect(contrastRatio(foreground: Theme.onAccent, background: Theme.accentFill, traits: traits(style: style, level: level)) >= 4.5)
        }
    }

    /// The recorder and camera are dark in both appearances, so their text
    /// colours must not depend on the system one.
    @Test func stageTextIsReadableAndIgnoresTheAppearance() {
        let light = traits(style: .light)
        let dark = traits(style: .dark)
        for token in [Theme.Stage.primary, Theme.Stage.secondary, Theme.Stage.tertiary] {
            #expect(contrastRatio(foreground: token, background: Theme.Stage.backdrop, traits: dark) >= 4.5)
            #expect(rgba(token, traits: light) == rgba(token, traits: dark))
        }
        for token in [Theme.Stage.record, Theme.Stage.warning] {
            #expect(contrastRatio(foreground: token, background: Theme.Stage.backdrop, traits: dark) >= 4.5)
        }
        #expect(contrastRatio(foreground: Theme.Stage.primary, background: Theme.Stage.recordFill, traits: dark) >= 4.5)
        #expect(contrastRatio(foreground: Theme.Stage.primary, background: Theme.Stage.record, traits: dark) >= 3)
        // The status colours are the adaptive ones as they look in dark.
        for (stage, adaptive) in [
            (Theme.Stage.record, Theme.record), (Theme.Stage.recordFill, Theme.accentFill), (Theme.Stage.warning, Theme.warning)
        ] {
            #expect(contrastRatio(foreground: stage, background: adaptive, traits: dark) < 1.01)
        }
        #expect(rgba(Theme.Stage.backdrop, traits: light) == rgba(Theme.Stage.backdrop, traits: dark))
    }

    /// A sheet of cards must match a native `Form` in the same sheet.
    @Test(arguments: levels)
    func pagesAndCardsMatchTheNativeGroupedColours(level: UIUserInterfaceLevel) {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let collection = traits(style: style, level: level)
            let pairs = [(Theme.background, UIColor.systemGroupedBackground), (Theme.surface, .secondarySystemGroupedBackground)]
            for (token, native) in pairs {
                let ratio = contrastRatio(foreground: token, background: Color(uiColor: native), traits: collection)
                #expect(ratio < 1.01, "\(ratio) for \(style)")
            }
            #expect(rgba(Theme.fill, traits: collection) != rgba(Theme.surface, traits: collection))
        }
    }

    @Test func scrollMotionStopsUnderReduceMotion() {
        #expect(Theme.Motion.scroll(reduceMotion: true) == nil)
        #expect(Theme.Motion.scroll(reduceMotion: false) == Theme.Motion.standard)
    }

    @Test func cornersUseTheRadiusTokens() {
        let pairs: [(RoundedRectangle, CGFloat)] = [
            (Theme.Corner.small, Theme.Radius.small),
            (Theme.Corner.control, Theme.Radius.control),
            (Theme.Corner.card, Theme.Radius.card),
            (Theme.Corner.sheet, Theme.Radius.sheet)
        ]
        for (shape, radius) in pairs {
            #expect(shape.cornerSize == CGSize(width: radius, height: radius))
            #expect(shape.style == .continuous)
        }
    }

    @Test(arguments: levels)
    func chromeTokensBoostUnderIncreaseContrastInBothAppearances(level: UIUserInterfaceLevel) {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let normal = traits(style: style, contrast: .normal, level: level)
            let high = traits(style: style, contrast: .high, level: level)

            let fillNormal = rgba(Theme.fill, traits: normal)
            let fillHigh = rgba(Theme.fill, traits: high)
            let sepNormal = rgba(Theme.separator, traits: normal)
            let sepHigh = rgba(Theme.separator, traits: high)
            let sepContrastNormal = contrastRatio(foreground: Theme.separator, background: Theme.surface, traits: normal)
            let sepContrastHigh = contrastRatio(foreground: Theme.separator, background: Theme.surface, traits: high)
            let decoNormal = rgba(Theme.decorationTertiary, traits: normal)

            #expect(fillHigh != fillNormal)
            #expect(sepHigh != sepNormal)
            #expect(sepContrastHigh > sepContrastNormal)
            #expect(decoNormal.alpha > 0)
            if style == .dark {
                // Opaque chrome tokens boost under Increase Contrast by going
                // lighter, not by raising alpha.
                #expect(relativeLuminance(fillHigh) > relativeLuminance(fillNormal))
                #expect(relativeLuminance(sepHigh) > relativeLuminance(sepNormal))
            }
        }
    }
}
