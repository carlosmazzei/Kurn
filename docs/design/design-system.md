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
| A quiet fill | `fill` |
| An action or a selection | `ink`, with `onInk` on top |
| An inline text action, a check mark | `link` |
| Recording; delete, remove, failure | `record`; `destructive` (`onAccent` on a red fill) |
| A state | `success`, `warning`, `info`; `wash(_:)` for a surface tinted with the state's own colour |
| The recorder and the camera, dark in both appearances | `Theme.Stage` |
| Type | the `Theme` fonts (`display` … `caption2`, `…Emphasized`, `…Monospaced`); each follows Dynamic Type |
| Corners | `Corner.small` wells and code, `.control` boxes inside something, `.card` cards and bubbles, `.sheet` floating surfaces |
| Spacing | `Spacing.xs s m l xl` (4 8 12 16 20); `.screen` page margin, `.card` card padding, `.row` row inset |
| Motion | `Motion.quick` in place, `.standard` layout, `.surface` arriving or leaving, through `kurnAnimation`; `Motion.scroll(reduceMotion:)` for a scroll |

In dark mode the page, card, fill, separator and status colours are lighter in a sheet, as iOS does with its own. Use
the token and it follows; a raw or fixed dark value stays black there.

Most existing padding is still written as a number. Use the spacing tokens in new code, and move old values when you
touch the layout they belong to.

## Components

| Need | Take |
| --- | --- |
| Generated text to be read (summary, document, answer, note) | `MarkdownText` inside `kurnReadingColumn()`; plain paragraphs take the column alone. Reading is the default style: only a preview in a card or box sets `markdownStyle` to `.compact` |
| A box on a page | `kurnCard()` |
| A list of rows on a page | `kurnGroup()` with `RowSeparator` between rows |
| A box inside a card | `kurnInset()` |
| A sheet that opens at half height | `kurnHalfSheet()`, and `kurnHalfSheetPage()` on the list inside it: glass at half height, `background` at full height |
| A problem with the content below it, and what settles it | `NoticeBanner` |
| The result of an operation the person waited for | `OperationFeedbackBanner` |
| The progress of a long operation with its own cancel | `kurnFeedbackSurface()`, `ProgressView` in `ink`, `GenerationCancelButton` |
| A question before something happens | `kurnDialog`, attached to the screen: on a row, card or button it covers only that |
| The one action of a screen | `inkProminent()` |
| The action beside it, or inside a `NoticeBanner` | `inkSecondary()` |
| A secondary action on a page | `ActionChip` (`ActionChipLabel` inside a `NavigationLink` or `Menu`; `opensMenu` when it offers a choice) |
| A filter | `FilterChip` |
| A cited moment | `TimestampChip` |
| Any other capsule | `kurnChip(_:)`; `isInteractive: true` when it is a button's label |
| A round icon button | `kurnRoundControl(diameter:fill:)` |
| Cancel a running generation or download | `GenerationCancelButton` |
| A section title on a page of cards | `SectionLabel` (a `Form` keeps its native header) |
| A row that opens something | `LinkRow`, or `DisclosureChevron` at the end of a custom row |
| A row's leading glyph | `IconWell`; tinted only to report a state |
| Pick one, pick many | `SelectionCheckmark` at the end, `SelectionCircle` at the start |
| A person, a palette colour | `SpeakerAvatar`, `ColorSwatch` |
| Quoted words, a bullet | `QuoteBlock`, `BulletDot` |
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
5. Add it to the gallery and to the table above. A new colour pair that carries text also goes into
   `ThemeContrastTests`.

## What CI checks

`Tools/check_static_policy.py` fails on a literal look in `Kurn/Views/`: `design-corner` (a numeric radius),
`design-font` (a system font or size), `design-color` (a raw colour), `design-chip` (a capsule background outside the
components) and `design-motion` (an animation that is not a `Theme.Motion` token). There is no baseline. A real exception
says why on the line above it:

```swift
// static-policy:allow design-font - glyph in a fixed 36pt circle
.font(.system(size: 14, weight: .bold))
```

The Watch app and the Live Activity are separate targets with their own small styles and are not covered.
