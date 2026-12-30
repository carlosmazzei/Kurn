//
//  Theme.swift
//  Kurn
//
//  The design system's namespace, its type scale and its button and modal
//  language. This file, `Theme+Layout.swift` and `Theme+Stage.swift` are also
//  compiled into KurnWatch and KurnLiveActivityExtension, so they use SwiftUI
//  only: no UIKit and nothing declared elsewhere in the app.
//

import SwiftUI

/// Colour roles are in `Theme+Color.swift`; layout, motion and dark-stage
/// tokens are in `Theme+Layout.swift`, `Theme+Motion.swift` and
/// `Theme+Stage.swift`; the components built from all of them are in
/// `Views/Shared/Components/`. `docs/design/design-system.md` is the guide, and `Tools/check_static_policy.py` keeps screens on it.
enum Theme {
    // MARK: - Typography

    /// Dynamic-Type-aware replacements for the fixed `.font(.system(size:))` call
    /// sites throughout the app. `Font.system(_:design:weight:)` (unlike
    /// `Font.system(size:weight:)`) scales with the user's text size setting, so
    /// migrating a call site to one of these (see Views for the largest offenders)
    /// restores Dynamic Type support without hand-picking a new point size.
    /// Fixed-size geometry (e.g. the recorder's timer digits) is a deliberate
    /// exception — see `RecorderView`'s use of `@ScaledMetric` with a capped
    /// `dynamicTypeSize` instead of these tokens.
    static let display = Font.system(.title, design: .default, weight: .bold)
    static let title = Font.system(.title2, design: .default, weight: .bold)
    static let title3 = Font.system(.title3, design: .default, weight: .semibold)
    static let headline = Font.system(.headline, design: .default, weight: .semibold)
    static let body = Font.system(.body, design: .default)
    static let bodyEmphasized = Font.system(.body, design: .default, weight: .semibold)
    static let callout = Font.system(.callout, design: .default)
    static let calloutEmphasized = Font.system(.callout, design: .default, weight: .semibold)
    static let subheadline = Font.system(.subheadline, design: .default)
    static let subheadlineEmphasized = Font.system(.subheadline, design: .default, weight: .semibold)
    static let footnote = Font.system(.footnote, design: .default)
    static let footnoteEmphasized = Font.system(.footnote, design: .default, weight: .semibold)
    static let caption = Font.system(.caption, design: .default)
    static let captionEmphasized = Font.system(.caption, design: .default, weight: .semibold)
    static let caption2 = Font.system(.caption2, design: .default)
    static let caption2Emphasized = Font.system(.caption2, design: .default, weight: .semibold)
    /// Code, tool output and event codes.
    static let footnoteMonospaced = Font.system(.footnote, design: .monospaced)
    static let captionMonospaced = Font.system(.caption, design: .monospaced)
    /// Elapsed time outside the recorder: the Watch and the Live Activity.
    static let timer = Font.system(.title2, design: .default, weight: .regular).monospacedDigit()
    /// The single glyph above a full-screen state (locked, recovery, permission).
    static let heroGlyph = Font.system(.largeTitle)

    // MARK: - Button language
    //
    // Which `.buttonStyle` a control gets is a decision, not a per-file
    // judgment call. Four visual languages once coexisted: pick from this
    // table instead of adding a fifth.
    //
    // - **Primary action of a screen** (the one thing this screen exists to
    //   let you do — Stop recording, download a model, confirm a share):
    //   `.buttonStyle(.glassProminent)` with `.tint(Theme.ink)` and the label
    //   in `Theme.onInk`. The Record button and destructive primaries use
    //   `Theme.record` / `Theme.destructive` instead (white label). Apply it
    //   as `inkProminent()` or `recordProminent()`, never by hand; it is the
    //   Liquid Glass default, and `.borderedProminent` is not used.
    // - **Secondary action alongside a primary one** (Cancel next to
    //   Generate, a form's secondary button): `inkSecondary()`, which is
    //   `.bordered` tinted `Theme.ink`.
    // - **One of several buttons in a single `Form` or `List` row**:
    //   `.buttonStyle(.borderless)`, without which a tap anywhere in the row
    //   triggers all of them.
    // - **Confirmation/destructive decision** (delete, reset, restore):
    //   `kurnDialog` (`KurnDialog.swift`), not a bespoke button — the
    //   deliberate app-wide convention (`errorAlert` wraps it), required
    //   as-is by `KurnUITests/Flows/LibraryFlowUITests`/`SettingsFlowUITests`
    //   (CLAUDE.md, "Navigation chrome").
    // - **List/menu row, chip, or other incidental tap target** that is not
    //   "the action this screen is for": `.buttonStyle(.plain)` with custom
    //   content remains correct — most of the app's `.plain` buttons are
    //   this case and do not need migrating.

    // MARK: - Modal weight
    //
    // Two confirmation shapes exist on purpose — pick by content, not by
    // habit or by which one looks nicer for a given screen.
    //
    // - **A quick binary decision with no illustration or extra context**
    //   ("Delete this tag?", "Restore this backup?"): `kurnDialog` (or a
    //   native `.alert`/`.confirmationDialog` where the OS must own the
    //   control). Reserve this for exactly what HIG reserves alerts for —
    //   essential, short, low-effort decisions that shouldn't cost more than
    //   a glance and a tap.
    // - **A decision that carries genuine extra content** — an illustration,
    //   an explanation the user should actually read, more than one line of
    //   context (`CrossMeetingSpeakerMatchView`'s voice-match confirmation is
    //   the reference example): a real `.sheet` with `NavigationStack`, an
    //   inline title, a `.cancellationAction` toolbar button, and full-width
    //   `.glassProminent`/`.glass` buttons, sized with
    //   `.presentationDetents([.medium])` (or `[.medium, .large]` if the
    //   content can grow). This is the same "content sheet" shape
    //   `MeetingShareSelectionView`/`SummaryTemplatePicker`/`MeetingFormView`
    //   already use — reuse it rather than inventing a third shape.
    //
    // Do not promote the sheet shape to a house style for every confirmation:
    // wrapping a one-line "Delete this tag?" in a `NavigationStack` sheet asks
    // for more attention and more steps (an extra transition, a swipe-down or
    // Cancel tap) than that task needs, which is the same "simplicity" failure
    // a plain alert avoids by design.
}
