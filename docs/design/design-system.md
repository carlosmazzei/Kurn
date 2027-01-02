# Design system

Kurn looks simple because few things vary: one ink for actions, one grey for what is quiet, red only for recording and
for loss, four corners, one chip. This page says which token or component to take, so a new feature looks like the rest
without deciding it again. `CLAUDE.md` ("Visual system", "Navigation chrome", "Accessibility") holds the product rules
behind it.

- **Tokens** are in `Kurn/DesignSystem/` (`Theme` and its `Theme+*.swift` files) and are unit tested.
- **Components** are in `Kurn/Views/Shared/Components/`.
- **The gallery**, `Kurn/DebugSupport/DesignSystemGallery.swift`, previews the components in light, dark and a large
  text size.

## Tokens

| Need | Take |
| --- | --- |
| Text | `textPrimary`, `textSecondary`, `textTertiary` (all readable; `decorationTertiary` never carries text) |
| A page, a reading page, a card | `background`, `readingBackground`, `surface` |
| A quiet fill; a hairline or outline | `fill`; `separator` |
| An action or a selection | `ink`, with `onInk` on top |
| An inline text action, a check mark | `link` |
| Recording; delete, remove, failure | `record`; `destructive` (text and glyphs) |
| A red button that is not Record | `accentFill`, with `onAccent` on top of either red fill. `accent` is only the red they share: no new use |
| A grey glyph in a list row; the favourite star | `indicator`; `favorite` |
| A state | `success`, `warning`, `info`; `wash(_:)` for a surface tinted with the state's own colour |
| The recorder, the camera, the Watch app, the Live Activity and the widget, dark in both appearances | `Theme.Stage`, with `Stage.record`, `Stage.recordFill` (a red button with words) and `Stage.warning` for its states; `cameraAccent` for the active lens |
| Type | the `Theme` fonts (`display` … `caption2`, `…Emphasized`, `…Monospaced`, `timer`); each follows Dynamic Type |
| Corners | `Corner.small` wells and code, `.control` boxes inside something, `.card` cards and bubbles, `.sheet` floating surfaces |
| Spacing | `Spacing.xxs xs s m l xl xxl` (2 4 8 12 16 20 24); by role: `.screen` page margin, `.card` card padding, `.row` row or compact bar inset (14), `.label` a glyph and its word (6), `.group` the parts of one control (10) |
| Fixed sizes | `Metrics.touchTarget iconWell avatar stroke`; long text takes `Reading` through its components |
| Motion | `Motion.quick` in place, `.standard` layout, `.surface` arriving or leaving, through `kurnAnimation`; `Motion.scroll(reduceMotion:)` for a scroll |

In dark mode the page, card, fill, separator and status colours are lighter in a sheet, as iOS does with its own. Use
the token and it follows; a raw or fixed dark value stays black there.

No spacing up to 24 is written as a number. A larger one is an offset of one screen (room for a floating bar, the
recorder's layout) and may stay a number.

## Components

| Need | Take |
| --- | --- |
| Generated text to be read (summary, document, answer, note) | `MarkdownText` inside `kurnReadingColumn()`; plain paragraphs take the column alone. Reading is the default style: only a preview in a card or box sets `markdownStyle` to `.compact` |
| The backdrop of a page of cards | `kurnPageBackground()` |
| A box on a page | `kurnCard()` |
| A list of rows on a page | `kurnGroup()` with `RowSeparator` between rows |
| Card rows of a plain `List` that swipe | `swipeableCardRow(position:)`, with `cardSectionHeader()` and `cardSectionFooter()` |
| Free content as a `List` row | `clearListRow()` |
| A box inside a card | `kurnInset()` |
| A bar, a result or a wait that floats over a page | `kurnFloatingSurface(_:)` in the shape it has; the chat composer takes `kurnComposerSurface()` |
| A sheet that opens at half height | `kurnHalfSheet()`, and `kurnHalfSheetPage()` on the list inside it: glass at half height, `background` at full height |
| A problem with the content below it, and what settles it | `NoticeBanner` |
| The result of an operation the person waited for | `OperationFeedbackBanner` |
| The progress of a long operation with its own cancel | `kurnFeedbackSurface()`, `ProgressView` in `ink`, `GenerationCancelButton` |
| A question before something happens | `kurnDialog`, attached to the screen: on a row, card or button it covers only that |
| The one action of a screen | `inkProminent()`; `recordProminent()` for Record alone |
| The action beside it, or inside a `NoticeBanner` | `inkSecondary()` |
| A secondary action on a page | `ActionChip` (`ActionChipLabel` inside a `NavigationLink` or `Menu`; `opensMenu` when it offers a choice) |
| A filter, or a way of showing the page that turns on and off | `FilterChip` |
| A cited moment | `TimestampChip` |
| Any other capsule | `kurnChip(_:)`; `isInteractive: true` when it is a button's label |
| A meeting's transcription status | `StatusBadge` |
| Chips or metadata that wrap | `FlowLayout` |
| A round icon button | `kurnRoundControl(diameter:fill:)` |
| Any other icon-only button | `kurnTouchTarget()` on its label |
| Close, remove or cancel one row | `DismissButton` |
| Copy, beside a sheet's primary action | `CopyButton` |
| Cancel a running generation or download | `GenerationCancelButton` |
| A section title on a page of cards | `SectionLabel` (a `Form` keeps its native header) |
| A row that opens something | `LinkRow`, or `DisclosureChevron` at the end of a custom row; `DisclosureButton` when only the chevron opens it |
| A row's leading glyph | `IconWell`; tinted only to report a state |
| Pick one, pick many | `SelectionCheckmark` at the end, `SelectionCircle` at the start |
| A person; a colour to pick; a tag's or a series' colour beside its name | `SpeakerAvatar`; `ColorSwatch`; `ColorDot` |
| Quoted words, a bullet | `QuoteBlock` (`QuoteBar` beside text of your own), `BulletDot` |
| A line saying a model is working; text still being written | `WorkingSparkle`; `StreamingCursor` |
| A settings row with its explanation | `SettingsRowLabel` |

Lists and settings stay native (`List`, `Form`), toolbars are the system's, and empty states are
`ContentUnavailableView`. A component exists only for what the system does not offer.

## Adding to it

1. Compose the screen from the tables above. Most features need nothing new.
2. A value used by one screen stays there. The second use makes it a token.
3. A shape drawn a second time becomes a component. Extend an existing one with a parameter before adding another, and
   keep the parameters about meaning (`isInteractive`, `opensMenu`), not about appearance.
4. A component owns its accessibility: a 44 pt target when tappable, `accessibilityHidden` decoration, Reduce Motion,
   Increase Contrast, Reduce Transparency and Button Shapes. Its callers should not have to remember them.
5. Add it to the gallery and to the table above; CI fails when a shared component is missing from either. A new colour pair that carries text also goes into
   `ThemeContrastTests`.

## What CI checks

`Tools/check_static_policy.py` fails on a literal look in `Kurn/Views/`, `KurnWatch/` and
`KurnLiveActivityExtension/`: `design-corner` (a numeric radius),
`design-font` (a system font or size), `design-color` (a raw colour), `design-chip` (a capsule background outside the
components), `design-button` (a glass or bordered style by hand), `design-surface` (glass, a material or a bar by hand),
`design-touch` (a hand-written 44 pt target), `design-spacing` (a padding or stack spacing of 1–24 as a number) and `design-motion` (an animation that is not a `Theme.Motion` token).
`Tools/tests/test_design_system.py` checks that this page names every colour role and that this page and the gallery
hold every component. There is no baseline. A real exception
says why on the line above it:

```swift
// static-policy:allow design-font - glyph in a fixed 36pt circle
.font(.system(size: 14, weight: .bold))
```

## The Watch app and the Live Activity

Both are separate targets that compile the same `Theme.swift` (type), `Theme+Layout.swift` and `Theme+Stage.swift`, so
those three files use SwiftUI only. The adaptive colours (`Theme+Color.swift`) and the shared components need UIKit or
the app and stay out: these surfaces are always dark, take `Theme.Stage`, and keep their few shapes beside the view that
draws them (`watchRoundControl`, `KurnLogo`, the Live Activity's command button). Text inside the Dynamic Island has a
fixed size because its height is fixed.
