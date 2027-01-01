# Design

[The design system](design-system.md) says which token or component a screen takes and how to add one. The rest of this
page is about the historical prototypes.

The [UI/UX review plan](ui-ux-review-plan.md) proposes the next review of the shipped interface and defines how to validate it.

Start a review with the running app. Record the build, device, settings and task,
then check the SwiftUI implementation and tests for other states and entry points.
The HTML captures design intent at a point in time. Implementation choices and
later product changes have taken the app beyond that initial design. Treat a
difference as a finding only when there is evidence of a usability problem,
an accessibility barrier, a regression or a conflict with a current requirement.

| Revision | File | Related work | Notes |
| --- | --- | --- | --- |
| 10 (2026-11-21) | `kurn-interface-review-r10.html` | `feature/ui-design-review` (PR #465) | Includes the later "Descartar" addition to the recorder (separate glass capsule, red label, confirmation). |

## How to use it

Open the file in a browser (`open docs/design/kurn-interface-review-r10.html`).
It has four views: **Protótipo** (every screen, sheet, menu and dialog, light
and dark, with the interactions listed beside the phone — tap the phone to
follow them), **Fluxos** (eleven end-to-end flows), **Mapa de telas** (which
`Views/*.swift` file each screen maps to) and **Sistema visual** (colours,
typography, components, glyphs, names, accessibility rules). Each screen is
tagged *novo* / *muda* / *igual* against the app before the review.

The published copy has the "Hoje" screenshots (captures of the pre-review app)
removed to keep the file small; the "before" state is the base commit of the
review branch (`5cdd2cf9` on `feature/knowledge-compiler`), and the per-screen
captures taken during implementation live in the PR.

## Decisions around revision 10

These selected examples describe the review at the time. Check current behavior
before relying on any row, including features that were deferred.

| Where | Prototype | App during review | Why |
| --- | --- | --- | --- |
| Recorder | No title field; a provisional "Reunião de 19:30" title the AI replaces later | Keeps the editable title field (empty, with the provisional title as placeholder) | User decision: typing a title while recording stays possible. |
| Recorder | "Parar só para e salva", no Discard in the first draft | Discard kept, in its own capsule with a confirmation dialog | User decision; the prototype was then updated to show it this way. |
| Knowledge naming | "Wiki" everywhere | "Knowledge" in every visible string (*Conhecimento* in Portuguese, one term per language), since 2026-12-21; identifiers and localization keys were already `knowledge` | User decision: with the per-meeting article removed, "Wiki" named nothing, and "Update Knowledge" says what the button reprocesses. Until 2026-12-21 the app followed the prototype's "Wiki". |
| Filters → Período | "Escolher…" (custom date range) | Not offered yet | `MeetingDateFilter` is a string-backed enum persisted in smart folders; a range needs a model change. Deferred in the roadmap. |
| Watch | "Gravar" complication on the watch face | Not built | Needs a watchOS widget target. Deferred. |
| Audio → recording menu | "Renomear" | Not offered | `Recording` has no user-visible name. Deferred. |
| Settings hub | Search, Usage, Health, Diagnostics as separate rows | Same as the prototype | Listed because the roadmap's U1.4 wanted them merged; the prototype's choice won. |
| List indicators | Grey `#a5a5aa` | `Theme.indicator` = `textTertiary` (darker grey) | The prototype's grey fails the 3:1 contrast floor for glyphs. |
| Transcript speaker name | Dark tone of the speaker colour | Primary label colour; the colour is on the avatar only | Speaker colours are not all 4.5:1 on paper. |
| Meeting detail header | Collapsed (title only) outside the Summary tab | Full header on every tab | User decision: the context should not disappear when switching tabs. |
| Summary tab | Swipe left/right over the text switches summaries | Page dots are tappable; the pill menu lists them | A drag gesture on the summary body competed with the ScrollView and blocked vertical scrolling. |
| Mentioned in (Knowledge page) | Row opens the meeting | Row is informational (count only) | The Knowledge reader is a sheet and cannot push the meeting detail safely. |

## Adding a revision

Create a prototype when it helps compare alternatives. Use the current app as
the starting point and identify which interactions the prototype covers.
For direct fixes, capture the before/after behavior in the PR and update tests.
When publishing a new HTML revision:

1. Export the new HTML next to the previous one (`kurn-interface-review-rNN.html`),
   stripping embedded screenshots of the current app the same way (search for
   `const TODAY=`).
2. Add a row to the first table and document the decisions for that revision.
3. Record the decisions it changes in `CLAUDE.md` → "Visual system" and the
   status in `docs/roadmap.md` before implementing.

## Accessibility audit history

`KurnUITests/AccessibilityBaselineUITests` runs `performAccessibilityAudit` over
`[.contrast, .dynamicType, .hitRegion, .sufficientElementDescription, .textClipped, .trait]` on seeded
screens at the default text size and at AX5 (`UI-Testing-AX5`, `UITestLaunchOptions`). It is a
measurement, not a gate: it is skipped in `swift.yml` and in the flake lane, run on demand and weekly
from `reliability-hardening.yml`, and `Tools/classify_accessibility_baseline.py` separates a complete
measurement from a partial or unmeasured run in the job summary. The required
`AccessibilityAuditUITests` keeps the narrower `[.sufficientElementDescription, .trait]` audit.

| Date | Screen-states | Findings | What it showed |
| --- | --- | --- | --- |
| 2026-11-21 (before the design review, iPhone 17 simulator) | 12 | 351 (0 `.trait`) | Contrast on tertiary text and chips (meetings list 27, transcript 25), 18 hit-region failures on transcript speaker badges and timestamps, 17 raw SF Symbol names read as labels in the folder form, clipped single-line labels, the recorder's deliberate Dynamic Type cap |
| 2026-11-22 (after it, iPhone 17 Pro simulator) | 24, adding the Ask sheet | 85 (0 `.sufficientElementDescription`, 0 `.trait`) | Meetings list contrast 27 → 1, transcript 25/14/18/2 → 7/5/0/1, folder form symbol labels 17 → 0, Settings clipping 5 → 0; 4 new `.hitRegion` findings on the Audio tab's recording-row controls; remaining Ask sheet subtitle contrast and clipping, recorder 2/4/0/0 (its Dynamic Type cap), summary at AX5 2/3/0/3 |

### December 21 UI review

On iPhone 17 Pro (iOS 26.5 simulator, English US, default and AX5) the initial run at `704a0533`
passed 18 flow tests and all three required accessibility tests. The extended audit was **partial**.
It reached 24 screen states and logged 144 findings, but two assertions looked for Export outside
the Wiki actions menu. The updated test opens that menu and verifies Export before leaving the reader.
Counts refer to occurrences across screen states, including repeated controls.

The follow-up on the same simulator completed **24/24 states with 136 findings** according to
`Tools/classify_accessibility_baseline.py`. The four extended tests report findings as failures.
The required three tests passed again. Use this complete run as the reference for the next pass.

| Audit category | Initial run (partial) | Follow-up (complete) |
| --- | ---: | ---: |
| Dynamic Type | 61 | 61 |
| Clipped text | 43 | 33 |
| Contrast failed | 27 | 30 |
| Contrast nearly passed | 10 | 10 |
| Hit region | 3 | 2 |

The follow-up no longer flagged clipping on No summary or the meeting Ask bar, or the hit region of
Listen in Summary. Check contrast separately, including No summary at default size. Two hit-region
findings remain on Audio at default size, both without an element identifier. Inspect those on device.

The separate `LibraryAccessibilityUITests` use isolated defaults and an in-memory store. On iPhone 17e
(iOS 26.5, AX5), the first recording action extended beyond the screen and the No summary chip
triggered a clipping finding. Both checks passed after the layout changes. A centre tap on the last
row opened the intended meeting before and after the changes, with 24 older meetings added to the seed.
All three regression tests also passed on iPhone 17 Pro.

### December 22 serial run after the rebase

On iPhone 17 Pro (iOS 26.5 simulator, English US), build `0ec372dc` completed all
24 extended audit states. The audit reported 133 findings. The previous complete
run reported 136. Clipping findings changed from 33 to 29 and contrast failures
from 30 to 31. Dynamic Type (61), near-threshold contrast (10) and hit-region
findings (2) had the same counts. Use the individual findings for follow-up
since the comparison spans the rebase onto `bbad1b44`. The three required
accessibility tests passed.

The follow-up measured the eight Knowledge states in English US on the same
simulator. In the entity page, the Ask label and the update-date chip cleared
all four clipping findings. The entity-page total went from seven to three,
with two Dynamic Type findings on section headings and one AX5 contrast
finding remaining. A separate dark-mode run passed the three required
accessibility tests, the older-meeting preview and the folder creation flow.

At AX5 a centre tap on a meeting row can be swallowed (the test taps the row's upper area); whether a
floating or bottom bar overlaps the last row is a device check in the roadmap. A simulator audit
cannot run VoiceOver, so no accessibility claim rests on these numbers alone (see
`docs/release-physical-checklist.md`, "Common-task accessibility certification").

### PR 7 · Library return experiment

**Settled on 2026-12-31:** Knowledge, Ask and Documents are all sheets closed with Done, the way every other sheet of
the app closes. The named Library exit was not kept: it looked like a back button but closed a sheet. The Debug variant
and its launch argument are removed; what follows records the comparison.

The comparison starts from the shipped SwiftUI library. The current bar opens Knowledge and Ask
as sheets with Done, and pushes Documents onto the library stack. The alternate uses a leading
Library action on the three destination roots and presents Documents as a sheet with its own
navigation stack. The Library action returns to the underlying list. The Knowledge source picker,
conversation controls, document actions and the library's folder control are available in both.
The alternate moves Choose Sources to the trailing side on the Whole Library screen.

`LibraryNavigationReviewUITests` runs both paths on the same fictional dataset. The alternate
requires a Debug build with `UI-Testing-LibraryReturnExperiment`, `UI-Testing-Screenshots` and
`UI-Testing-ResetDefaults`. The test attaches the destination screens and logs the exit label,
whether the search term is retained and whether the prior row is still reachable. Its settings
walkthrough counts gestures to the current Knowledge scope, export and deletion controls and
checks the engine after opening Advanced in Transcription.

Use the same starting query and fictional meetings in the participant sessions. Alternate the
order of the two versions. Ask separately to find evidence across meetings, ask about a meeting,
and reopen a generated document, returning to the same search each time. Record the first
destination selected and any backtracks. Repeat with an active folder and the iPad sidebar both
visible and collapsed. Use the tasks and measures in the [review plan](ui-ux-review-plan.md#5-validação).
Choose a return path after the participant sessions. Measure access to scope and export before
trying collapsed settings sections.

The simulator comparison used the worktree based on `6f43ba14`, with iOS 26.5, English US,
default text size and the same seeded library on both devices. All six test cases passed.

| Observation | iPhone 17 Pro | iPad Pro 13-inch (M5) |
| --- | --- | --- |
| Search and previous row reachable after all three destinations | 3/3 in each version | 3/3 in each version |
| Return from each destination | One tap in either version | One tap in either version |
| Opening Knowledge or Transcription from the Settings hub | No swipe | No swipe |
| Knowledge controls from the top of the normal screen | Scope 0, export 1, delete 1 swipe | Scope 0, export 1, delete 1 swipe |
| Engine after selecting Advanced | No swipe | No swipe |

The current exits read Done, Done and Kurn in that order. The alternate reads Library in all three
places. The row used for the check required one swipe to reach on iPhone and was already reachable
on iPad. These are scripted reachability results. They give no preference signal for the exit wording
and no reason to collapse the current settings groups before observing people use them. Carry the
named exit into the participant round and retain the current settings grouping for that round.
In the normal Knowledge form the destructive control deletes the corpus. Reset belongs to the
unreadable-settings state, which this walkthrough did not simulate.
