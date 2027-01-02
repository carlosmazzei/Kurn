# Interface

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). The visual system, navigation chrome and accessibility.

## Visual system

Review the current app in its actual task context. Check the relevant SwiftUI
views, shared components, tests and current product decisions. The November 2026
HTML prototype in `docs/design/` provides historical context. The implementation
evolved independently. Preserve useful later changes and justify proposed changes
by their effect on the task, accessibility or a current product requirement.

- **Colour roles, not raw colours** (`Theme+Color.swift`, top-of-file table). `ink`
  (the label colour) fills primary buttons, selected chips and segments, the
  active toolbar control and progress; `onInk` is the text on it. `link`
  (blue; also the asset-catalog `AccentColor`) is for inline text actions
  ("Add…", "New"), ✓ checkmarks and selection circles, a search field's
  Cancel. **Red appears only as `Theme.record`** (the Record button, the live
  recording state) **and `Theme.destructive`** (delete/remove/reset and
  failure badges). `indicator` is the grey of list-row glyphs and stays at
  `textTertiary` (the prototype's lighter grey fails 3:1). `favorite` is the
  amber star. `Theme.accent` is kept only as the red both roles alias; add no
  new call site. Dark mode is pure black (`background`) with `#1C1C1E` groups
  and opaque `#2C2C2E` fills, and a sheet raises each one step (`#1C1C1E`, `#2C2C2E`, `#3A3A3C`) as iOS does
  with its own colours; a sheet that opens at half height is `kurnHalfSheet()`, translucent there and opaque when
  pulled up; reading screens (summary, transcript, wiki,
  documents) sit on `Theme.readingBackground` (system background), lists and
  settings on the grouped background. `Theme.Spacing`/`Theme.Radius` hold the
  spacing and radius tokens (card 18, sheet 26), `Theme.Corner` the same radii as shapes.
- **A View takes its look from tokens and components, and CI enforces it.** `Tools/check_static_policy.py` fails on a
  literal corner radius, a system font, a raw colour, a hand-drawn chip capsule, a glass or bordered button style, glass
  or a material, a hand-written 44 pt target, a padding or stack spacing of 1–24 or an animation that is not a `Theme.Motion` token in `Kurn/Views/`,
  `KurnWatch/` or `KurnLiveActivityExtension/` (`design-corner`, `design-font`, `design-color`, `design-chip`, `design-button`, `design-surface`, `design-touch`,
  `design-spacing`, `design-motion`; no baseline). An exception carries `// static-policy:allow <check> - reason`.
  `Tools/tests/test_design_system.py` fails when a shared component is missing from the guide or from
  `DesignSystemGallery`, or a colour role from the guide. The rule for every UI change is in "Conventions".
- **Primary action** = `inkProminent()` (glass prominent in `Theme.ink`, label in
  `Theme.onInk`); Record is `recordProminent()`, the one red one;
  `kurnDialog` primaries are ink capsules, destructive ones red. Sheets: Cancel
  leading, the one primary action trailing in ink; short pickers at
  `.medium/.large`.
- **Lists are inset-grouped** (`Theme.surface` rows, hairline separators), not
  cards. The meetings list groups by day (`DaySections`, KurnCore) under
  Today/Yesterday/date headers for date sorts, shows time · duration, folder
  and tag dots, and grey indicators (favourite, transcript, summary count) on
  the right; status appears in words only when it needs attention. Quick chips
  are All / Favorites / No summary; the period moved into Filters
  (`MeetingDateFilter` gained last 7/30 days).
- **One word per idea.** *Knowledge* for every knowledge surface (destination,
  tab, settings, reader, update action; in each language the one term of the
  naming note — *Conhecimento* in Portuguese — and never "Wiki" in a visible
  string); *Ask* for
  every conversation (never "Chat"); *Summary* and *summary template*; *AI
  model* for a provider's model; *Attachments* for a meeting's PDFs,
  *Documents* only for generated documents. One glyph per concept: `sparkles`
  summary, `text.alignleft` transcript, `waveform` audio, `book` knowledge,
  `books.vertical` library, `bubble.left.and.bubble.right` ask, `doc.text`
  document. Menus are named by their content ("Meeting actions", "Knowledge
  actions"), never "More"; destructive items last, in red.
- **Settings** hub rows carry a grey icon well and the current value
  (providers configured, transcription preset, Knowledge on/off, storage used).
  Transcription has a Simple mode of four measured presets
  (`TranscriptionPreset`; numbers from `docs/pipeline-evaluation.md`, November
  2026) applied one consent at a time through the existing audio-upload and
  model-download dialogs, and an Advanced mode with every control. Knowledge
  has one settings screen (`KnowledgeSettingsView`).
- **Meeting header** is the same full form (title, date · time · duration,
  language, participant/folder/tag chips) on every mode — the prototype's
  collapsed header for non-summary modes was dropped by user decision.
- **Recorder** keeps Discard and the title field (user decision), with a
  provisional "Meeting at HH:mm" placeholder, status in
  words with the microphone name, Stop as the only red control; stopping opens
  the meeting on Audio. The Watch can ask the phone to start
  (`WatchCommand.start`; the phone queues it when backgrounded and replies
  `.queued`).

## Navigation chrome (Liquid Glass)

The app used to hide the navigation bar on every main screen and hand-draw its
own header, bottom bar and floating record button. It no longer does — the rule
now is **use the system's toolbar, and only fall back to custom content when a
toolbar would be the wrong control**:

- `MeetingsListView` uses `.navigationTitle` + `.searchable` and a single
  `.toolbar { listToolbar }`. The toolbar content lives in
  `Views/MeetingsList/MeetingsListToolbar.swift` as an extension, which is why several of
  `MeetingsListView`'s members are non-private — a `private` member is invisible
  to an extension in another file.
  The view only draws: `MeetingsListScope` decides which meetings the selection, the chip and the filters leave and what that
  place is called, `MeetingsListSearch` the search, `MeetingListSelection` the multi-selection, and the sheets a person
  opens are one `MeetingsListSheet?`, so add a case there, not a new `@State`.
- **`ToolbarSpacer` is how glass groups are split.** In `listToolbar`, the
  bottom items (library/filter/Ask/Documents, or with Knowledge on the four
  places) share one glass capsule and
  `ToolbarSpacer(.flexible, placement: .bottomBar)` gives the record button
  (`recordProminent()`) a capsule of its own.
  `MeetingDetailView`'s `toolbarContent` uses `ToolbarSpacer(.fixed,
  placement: .topBarTrailing)` the same way to separate the favorite toggle from
  the overflow menu.
- Three places deliberately stay custom content: `RecorderView`'s transport
  controls (full-width, thumb-sized targets mid-recording — they take
  `.buttonStyle(.glass)`/`.glassProminent` but are not toolbar items), the
  minimized recorder's mini bar (`RecordingMiniBar`, a `.glassEffect` capsule in
  a root `.safeAreaInset`, since it has to float over every screen's own
  toolbar rather than belong to one),
  `MeetingChatView`'s composer (an input surface: an inset glass card laid
  over the transcript with `.overlay(alignment: .bottom)` rather than a
  `.safeAreaBar`, so the conversation keeps scrolling beneath both the card
  and the keyboard instead of stopping above them).
- `MeetingDetailView` uses three sections — Summary, Transcript, Audio
  (`MeetingDetailMode`, in that order) — plus Knowledge when the independent
  `knowledgeEnabled` flag is on, in an icon-only segmented `Picker`, not a
  bottom bar: they're view modes of one meeting rather than top-level
  destinations. Chat is not a mode any more: a floating "Ask about this
  meeting" bar (`MeetingAskSheet`, identifier `detail.ask`) at the bottom of
  every mode opens the conversation as a full-height sheet, and the library's
  Ask uses the same sheet with `meeting: nil`. The detail opens on Summary when
  one exists, else Transcript, else Audio, and remembers the last mode per
  meeting for the process lifetime (`MeetingDetailTabMemory`). The view only draws: times and photos come from
  `MeetingTimeline`, what an empty Transcript tab says from `MeetingTranscriptState`, and the sheets a person opens are one
  `MeetingDetailSheet?` rather than a flag each, so add a case there, not a new `@State`.
- Do not reintroduce `.background(.bar)`, hand-drawn `Divider` bar tops, or
  `.toolbar(.hidden, for: .navigationBar)` on a main screen. The lock screen
  used to be the one exception; it no longer needs to be, because it is not in
  the navigation hierarchy at all — it renders in the cover window above it
  (see "Secure local storage for recordings"), so there is no toolbar to hide.
- Accessibility identifiers used by `KurnUITests/ScreenshotUITests.swift`
  (`nav.settings`, `meetingCard`) must survive any further chrome rework.
- Empty states use `ContentUnavailableView`, not a hand-rolled `VStack` of an
  icon and two `Text`s — `DocumentsListView` was first; `MeetingsListView` and
  `ChatSessionListView` were migrated to match. Follow the existing pattern for
  a new empty state rather than reinventing it.
- On regular-width layouts (iPad, Mac Catalyst), `ContentView` presents
  `FolderSidebarView` as a `NavigationSplitView` sidebar column instead of a
  sheet — see "Organization" above for the binding it shares with
  `MeetingsListView`.
- **Button language** — `Theme.swift`'s "Button language" table is the one
  decision per situation: `inkProminent()` for a screen's
  primary action, `inkSecondary()` (`.bordered` in ink) for a secondary action beside it, `kurnDialog`
  for a confirmation/destructive decision, and `.plain` for list/menu rows and
  chips (correct there, not an oversight). `.borderedProminent` is not used.
- **Modal weight** — `Theme.swift`'s "Modal weight" section: a quick binary
  decision is a `kurnDialog` (or `.confirmationDialog` for a contextual choice
  among several options); a decision carrying real content is a `.sheet` with
  `NavigationStack`, a `.cancellationAction` and `.presentationDetents`
  (`CrossMeetingSpeakerMatchView` is the reference). Short utility pickers open
  at `.medium` / `[.medium, .large]`, and every sheet has an explicit
  Cancel/Done independent of the swipe. One rule per destination type: a *place* you
  go deeper into (a meeting, a document, folder analytics) is pushed; a *task* that
  returns you to where you were (Library, Filters, the Knowledge reader, Ask, the Documents library, Settings, the
  recorder, every picker) is a sheet. Ask is the one full-height sheet.
- **`kurnDialog` is the app's alert component, deliberately.** The shared
  `errorAlert(_:)` modifier wraps it and the UI flows drive it through
  `dialog.title`/`dialog.primary`/`dialog.secondary`, which a native `.alert`
  does not expose — so do not migrate it to native alerts, and add a native
  `.alert` only where the OS must own the control. Its destructive button is
  `Theme.accent`, which *is* system red (`#FF3B30`); its primary label is bold
  `.subheadline` because white
  on `Theme.accent`/`Theme.info` measures ~3.55:1 / ~3.65:1 — under AA for
  normal text, above the 3:1 large-text floor that ≥14 pt bold qualifies for.
- **Every screen is built from the shared components** (`Views/Shared/Components/`; `docs/design/design-system.md` says
  which one to take): content on `Theme.background` (`kurnPageBackground()`) with `Spacing.screen` insets, `SectionLabel`
  titles, `kurnCard()` content, `kurnGroup()` rows as `LinkRow` with an `IconWell` and `RowSeparator`s, `QuoteBlock`
  quotes, and secondary actions as `ActionChip`. No action is a bare tinted text link; a screen's one decision (merging
  two identities, choosing sources) takes `inkProminent()`, and confirmations use `kurnDialog`. Settings keep the native
  `Form`. A feature gets no style file of its own.
- **Error dialogs offer the error's recovery action.** `errorAlert` reads
  `AppError.recoveryAction` (through `Application/ErrorRecovery.swift`) and
  makes it the primary button beside OK: Try Again only when the caller passes
  `onRetry`; Open Settings, Manage Storage, Change Model, Recover Audio and
  Export Diagnostics open Providers, Transcription, Summary, Storage, Health
  or Diagnostics in a sheet, and a passcode error opens the app's page in the
  Settings app. `permissionDenied` opens Transcription (cloud consent), while a
  refused iOS speech recognition permission is its own case,
  `speechRecognitionDenied`, and opens the app's page in the Settings app, the
  only place it can be granted again. The Wi-Fi-only error is offered only
  through `onOpenNetworkSettings`. The
  decision lives in `Application/ErrorRecovery.swift` so coverage measures it.
  A screen that is itself the destination passes `offersRecovery: false`.
- **Fixed font sizes need a reason.** `.font(.system(size:))` appears only on
  icons constrained by a small fixed well or grid cell, each with an inline
  comment saying so; everything else uses a `Theme` font or a scalable
  `.system(.textStyle, weight:)`.
- The iPad split view has not had a hands-on device pass yet; see
  `docs/roadmap.md`.

## Accessibility

VoiceOver, Dynamic Type, and Reduce Motion are supported throughout the app,
the Watch companion, and the Lock Screen/Dynamic Island Live Activity —
enforced by lint and by a CI audit test, not just convention:

- **`Kurn/DesignSystem/`** — `ColorAccessibility.swift` gives
  `FolderColorPalette`/`TagColorPalette` (closed, curated hex sets) a static
  `accessibleName(for hex:)` lookup into localized names, so a color swatch
  reads as "Red"/"Blue" rather than a hex string or nothing at all.
  `MotionSafeAnimation.swift`'s `View.kurnAnimation(_:value:)` wraps
  `@Environment(\.accessibilityReduceMotion)` so call sites don't each
  re-implement the check; a `repeatForever` loop (e.g. `RecorderView`'s
  `PulsingDot`) instead gates its own start on that environment value and
  renders the final static state when Reduce Motion is on, since wrapping a
  looping animation in `kurnAnimation` alone doesn't stop it from starting.
- **Dynamic Type** — `Theme.swift`'s "Typography" section provides semantic,
  Dynamic-Type-aware `Font` constants (`Font.system(_:design:weight:)`, never
  `Font.system(size:)`) that all real reading text should use. Fixed-geometry
  UI (icon glyphs, a circular avatar) stays a fixed size via
  `@ScaledMetric(relativeTo:)`, where needed with a capped
  `.dynamicTypeSize(...DynamicTypeSize.accessibility2)` on that subtree,
  rather than scaling unbounded and breaking a fixed-dimension layout — this
  is a deliberate, narrow exception, not the app-wide default. The recorder's
  mini bar is one, as a bar over every screen; the full recorder is not: at the
  accessibility sizes its text scrolls above the transport controls.
- **Lint guardrail** — `.swiftlint.yml`'s opt-in `accessibility_label_for_image`
  and `accessibility_trait_for_button` rules are `severity: error`, so a new
  unlabeled icon-only control or untraited tappable view fails CI, not just a
  warning. Note the rule attributes a violation to the *enclosing view's
  declaration line*, not the modifier call site — a misplaced
  `// swiftlint:disable:next` comment a few lines below the real declaration
  silently does nothing. When violations need triage beyond what the console
  log shows (SwiftLint lints in parallel, so log-line adjacency to a
  "Linting 'X'" message is not a reliable attribution signal), the CI job
  also uploads `swiftlint-report.json` (`--reporter json`, exact file/line)
  as a build artifact.
- **`KurnUITests/AccessibilityAuditUITests.swift`** — runs
  `XCUIApplication.performAccessibilityAudit(for: [.sufficientElementDescription,
  .trait])` over six screens in three tests: the meetings list
  (`testMeetingsList`), the Meeting Detail Summary, Transcript and Audio modes
  plus the Ask sheet opened through `detail.ask` (`testMeetingDetailTabs`, one
  launch with one activity per mode —
  each UI test relaunches the app, and that launch was most of each audit's
  CI time), and the Settings root (`testSettings`). It reuses the same seeded
  `"UI-Testing-Screenshots"` launch state and identifiers as the screenshot
  tests. It's wired into the `Kurn.xcscheme`'s default `TestAction` alongside
  `KurnTests` (`KurnUITests` wasn't in the scheme before this was added, so it
  never ran in CI), with `ScreenshotUITests` explicitly skipped there since it
  depends on fastlane's snapshot setup.
- **`KurnUITests/Flows/`** — user flows over the same seeded launch, driven
  only through `accessibilityIdentifier`s (`settings.link.*`,
  `settings.providers.*`, `settings.transcription.engine`, `health.*`,
  `tags.*`, `folders.*`, `folder.*`, `detail.more`/`detail.share`, `share.*`,
  `chat.*`, and `dialog.title`/`dialog.primary`/`dialog.secondary` on the
  shared `kurnDialog`): `SettingsFlowUITests` (Providers, declining a model
  download keeps the engine, Storage, Health & Recovery),
  `LibraryFlowUITests` (tag and folder create/delete),
  `ShareAndChatFlowUITests` (share sheet up to the Obsidian format, Ask with
  no provider → empty state, composer disabled) and
  `BulkSelectionFlowUITests` (selection mode: pick count, bulk export with one
  file per meeting or one file, bulk delete cancelled then confirmed). Every
  flow launches with UIKit animations off (`UITestLaunchOptions`, DEBUG only)
  and the language pinned to English, never sleeps, and confirms a tap that
  starts a transition by its outcome, repeating it once if UIKit dropped it
  (`FlowUITestCase.tapUntilCovered` / `tap(_:until:)`); CI runs them with test
  timeouts so a hang fails in minutes. The open stability and speed work is in
  `docs/roadmap.md` ("UI test stability and speed"). They run in the required
  `ui-accessibility-tests` job (promoted after 5/5 green attempts in
  `reliability-hardening.yml`'s `ui-flake-rate` lane); a suite that starts
  flaking is demoted with a `-skip-testing` line in `swift.yml` and
  re-measured there before coming back.
- **Contrast, display settings and touch targets are tokens, not per-screen fixes.** `Theme.textTertiary` is at least
  4.5:1 on `background` and `surface` in both appearances (dark white at 0.68, 0.82 with Increase Contrast; light
  `#56565C`, `#3A3A3E` increased), so it may carry text; `Theme.decorationTertiary` is for non-text decoration (disabled
  chevrons, dashed borders) and `Theme.indicator` stays at `textTertiary`. `Theme.accent`, `success`, `info` and
  `warning` have light-mode variants that reach 4.5:1 for text and 3:1 for glyphs; views route status colours through
  them rather than `.green`/`.red`/`.orange`. The shared components in `Views/Shared/Components/` read the display
  settings once so a screen need not: Reduce Transparency and Increase Contrast swap every `kurnFloatingSurface`
  (`RecordingMiniBar`, `AskBar`, `OperationFeedbackBanner`) and `.kurnComposerSurface` to the opaque `Theme.surface`; Increase Contrast (`colorSchemeContrast`) strengthens strokes on `kurnCard`, `StatusBadge`,
  `FilterChip`, `kurnChip`, the mini bar and the composer; Differentiate Without Color gives `StatusBadge` a
  symbol instead of a colour-only dot; Button Shapes outlines `FilterChip` and every interactive `kurnChip` in a capsule.
  `.accessibilityIgnoresInvertColors(true)` is on meeting photos, the photo viewer, the camera thumbnail and speaker
  avatars. Every interactive icon-only control and chip is at least 44 × 44 pt
  (`frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())`), the recorder's and the mini bar's transport controls
  carry `accessibilityShowsLargeContentViewer`, and `MeetingDetailTabs` heights are `@ScaledMetric` minimums; rows and chips were moved off fixed
  fonts and fixed heights, but fixed sizes and `lineLimit(1)` still exist (every `.font(.system(size:))` carries a `design-font` allow comment
  with its reason; 24 `lineLimit(1)`, counted 2026-12-15) and only the AX5 audit says which of them clip. `FolderIconCatalog.accessibleName(for:)` gives the folder form's
  icon picker localized names in the seven languages, never a raw SF Symbol identifier. A destructive action says what
  is lost (and what regenerating costs) in a `kurnDialog`: attached PDFs, "Delete Knowledge", "Clear index" and the rest.
- **A wider audit measures, a narrower one gates.** `AccessibilityBaselineUITests` audits seeded screens (the list with
  Knowledge off and on, the folder form, Settings, every meeting-detail mode, the Knowledge entity page and reader toolbar,
  the recorder, the Ask sheet) over `.contrast`, `.dynamicType`, `.hitRegion`, `.sufficientElementDescription`,
  `.textClipped` and `.trait` at the default size and at AX5 (the DEBUG launch argument `UI-Testing-AX5`,
  `UITestLaunchOptions`). It continues after a failure so one run lists every finding, is skipped in `swift.yml` and in
  the `ui-flake-rate` lane (known findings are not flakes), and runs on demand and weekly from
  `reliability-hardening.yml`; `Tools/classify_accessibility_baseline.py` tells a complete measurement from a partial one
  in the job summary. Its history is in `docs/design/README.md`.
- **Speaker identity, not color, carries meaning** everywhere it matters: the
  Live Activity says "Recording"/"Paused" in words — under "Kurn" on the Lock
  Screen, beside the dot in the expanded Dynamic Island — rather than with a
  colored dot alone, and status text is never color-only.
- **Locale parity** — `KurnWatch/` and `KurnLiveActivityExtension/` each carry
  the same 7 locales as the main app (`en`, `pt-BR`, `es`, `fr`, `it`, `de`,
  `zh-Hans`), not just `en`/`pt-BR` — a VoiceOver user on the Watch or reading
  the widget in one of the other 5 languages would otherwise hear/read
  English. CI checks all three targets' `.strings` tables and literal code
  keys, plus the app's `InfoPlist.strings` and `AppShortcuts.strings`.
- **Known gaps, left out of scope deliberately**: `ScreenshotUITests` and the
  accessibility audit both run at the system's default text size, so neither
  catches a layout break at large accessibility text sizes — that needs
  manual testing (Accessibility Inspector / Simulator) per screen.
  `KurnWatchUITests` doesn't run in `iOS CI` today (the watchOS runtime is
  downloaded so the scheme *builds*, but `test` runs only against
  `$IOS_DESTINATION`), so Watch VoiceOver is verified manually, not by CI.
  **`RecorderView` and `FolderFormView` are not audited either** — worth
  knowing before trusting the audit as a safety net, since the recorder is the
  screen with the most icon-only controls. `testMeetingDetailTabs` audits the
  Ask sheet's structural chrome only: seeded data carries no provider, so
  the run never leaves the no-provider empty state (the composer is hidden) — the actual
  conversation UI (the "thinking" reasoning row, a streaming reply, the retry
  affordance, citation and timestamp chips) only renders once a configured
  provider returns a real answer, so it stays a manual/on-device check. Adding
  a test for a new screen is the cheap part; the audit's coverage is exactly
  the six screens listed above and nothing more.
