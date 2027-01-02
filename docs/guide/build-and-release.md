# Build, CI and release

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). Releasing, what CI runs, the coverage gate and the CI supply chain rules.

## Verifying without a local macOS/Xcode toolchain

Builds and tests require macOS + Xcode, so they can't run in Linux/CI agents or
any environment without the Apple toolchain. When you cannot build or test
locally, **do not claim a change compiles or passes — verify it through the
GitHub Actions `iOS CI` workflow** (`.github/workflows/swift.yml`). It is five
independently-reporting test/check jobs plus the `coverage-gate` that follows them: `lint-and-validate` (SwiftLint from its official Linux image, localization and
store-metadata checks; Linux, so it never waits for a macOS runner), `static-policy` (`Tools/check_static_policy.py`, Linux),
`unit-tests` (`KurnTests` + `KurnSwiftDataTests` on a macOS simulator),
`ui-accessibility-tests` (`KurnUITests` minus the screenshot suite) and `kurncore-linux` (a matrix running `swift test` and exporting
coverage separately for `Packages/KurnCore`, `Packages/KurnKnowledge`, `Packages/KurnProviders` and `Packages/AgentHarness`). `unit-tests` and `ui-accessibility-tests` are Linux checks that read the
step outcomes of `app-tests`, the only macOS job of a pull request: it builds once, then runs the unit suites and the UI
suites (also when the unit ones failed) with `test-without-building`, so compile errors and test logs are all in
`app-tests`. It is one job because each request for a hosted macOS runner can fail in the queue; keep it that way
(`Tools/tests/test_ci_changes.py` pins the macOS jobs). An `app-tests` that got no runner, was cancelled or timed out fails
both checks. A pull request that changes documentation or Linux-only tooling only (`Tools/ci_changes.py`: `docs/`,
Markdown outside the target and package source directories, tooling directories) skips `app-tests`, and `coverage-gate` measures nothing (no covered line changed); the Linux jobs still run. `coverage-gate` always runs and fails when a test job
it needs failed, package tests included, because GitHub counts a skipped required check as passed. The
macOS jobs are the scarce, queued resource ("The job was not acquired by Runner of type hosted" cancels
`app-tests` and fails everything behind it, which is infrastructure, not code: re-run the failed
jobs), so `changes` also skips them for a **push to `main`** (the merged PR already ran them) and for a PR whose
changed paths are all documentation or Linux-only tooling (`Tools/` except the coverage scripts the macOS jobs
call, `fastlane/`, `scripts/`, other workflows); a draft that touches app, package or `swift.yml` files runs them.
`Tools/tests/test_ci_changes.py` reads `swift.yml` and the composite actions and fails when the scripts the macOS-gated
jobs run (imports included) differ from `ci_changes.APP_JOB_FILES`, so that list cannot drift silently.
Never claim a change passes from a run that skipped them. Release tags, the weekly
schedule (which refreshes Codecov's `main` base) and a manual `workflow_dispatch` always run everything. The `release` job
needs all six. The weekly/on-demand `reliability-hardening.yml` adds a Thread
Sanitizer run over the concurrency-sensitive suites, a Release-configuration
test run and a UI-test flake measurement. Dispatch its Thread Sanitizer lane before merging a change to the seams of
`TranscriptionService` or `AudioRecorderService`. A type of `Kurn/DebugSupport/` used outside `#if DEBUG` would break that Release
build, so `static-policy` rejects it (`Tools/check_debug_only_types.py`). `codeql.yml` (`CodeQL`) replaces CodeQL's default
setup, which must stay off in the repository settings: it cancels the run of a superseded commit and, on a
pull request, runs only the fast Linux languages. Swift is analysed monthly and on demand by `codeql-swift.yml`, never on a pull request: its 55-minute build takes a macOS runner from `iOS CI`. The test jobs also upload
lcov coverage to Codecov (flags `unittests`/`uitests`/`kurncore`/`kurnknowledge`/`kurnproviders`/`agentharness`, via
`.github/actions/upload-xcode-coverage`, which converts the `.xcresult`
coverage archive with `Tools/xccov_to_lcov.py`, and `llvm-cov export` on
Linux; the README
badge reads the `main` total). Codecov itself stays informational
(`codecov.yml`) and excludes SwiftPM checkouts and test sources; do not make
the Codecov upload fatal — the gate below is ours, so a Codecov outage never
blocks a merge. `codecov.yml` declares one component per
layer (`Kurn/Infrastructure`, `Persistence`, `Settings`, `DesignSystem`, `Providers`, `Models`, `Services`, `Application`, `ViewModels`,
`Views`, KurnCore, KurnKnowledge, KurnProviders, AgentHarness) and ignores `KurnWatch`, `KurnLiveActivityExtension`,
`Kurn/AppIntents` and `Kurn/DebugSupport` until a job executes them;
`Tools/coverage_report.py` renders the per-layer table into the job summary.
Every in-scope layer is above the 80% target; the remaining file-level gaps
are listed in `docs/roadmap.md`.

**Coverage gate (target: 80%).** `coverage-gate` unions the lcov reports
(app unit tests, the UI tests and the Swift packages) with
`Tools/coverage_gate.py` and fails a PR on either of two checks,
both restricted to the files `Tools/coverage_scope.json` puts in scope — app
logic (`Kurn/` minus `Views/`, `ContentView.swift`, `DebugSupport/`,
`AppIntents/`) and the four Foundation-only packages' sources:

- **Patch:** the executable in-scope lines a PR adds must be ≥ 80% covered.
  Untested new logic is the failure this exists to catch; write the test in
  the same PR rather than moving the code somewhere unmeasured.
- **Floor:** the in-scope total and each layer may not drop more than 1pp
  below `Tools/coverage_floor.json`. The floor is a ratchet: a PR that raises
  coverage runs `python3 Tools/coverage_gate.py --write-floor <lcovs>` (the
  three reports are artifacts of the run; it never lowers a value) and commits
  the result. The simulator runs are not deterministic — `Services` and
  `Providers` measured 0.8–0.9pp apart on identical code — so raise only the
  layers the change moved, from the lower of two runs, never a whole table
  from one. Never lower a floor or add an exclusion to make a PR pass. The
  one exception: a PR that skips a whole flaky UI suite (whose lines are in the
  union) explains the drop and rewrites the floor in the same change.

An exclusion is legitimate only for code no test target can run: a SwiftUI
view body, or an **adapter** — a file that only wraps an API needing
hardware, a downloaded model, Metal/ANE or an entitlement, with every decision
it used to make already moved into a tested type. Each `exclude` entry states
that reason; new logic inside an excluded adapter is a review bug. An adapter
entry also records `maxLines`, its size when excluded, and `Scope.audit`
(`Tools/lcov.py`, run by `Tools/tests/` in `static-policy`) fails when an
adapter outgrows it or a pattern no longer matches any file: since excluded
code is unmeasured, its size is the signal, and raising a budget is a change
a reviewer sees. Pure
presentation logic does not belong in `Views/` (where it would be excluded);
put it beside the type it presents. `Tools/tests/` covers the gate itself and
runs in `static-policy`.

How coverage was raised to target, and how to keep it there:

- **Seams before tests, as constructor parameters with the production default**
  (`isProviderUsable`, `service`, `indexService`, `harnessService`, an injected
  `LLMProvider` exercised with `KurnTests/Support/ScriptedLLMProvider`) — never
  `#if DEBUG` inside logic, and no test that needs the network, a downloaded
  model or the microphone.
- **A test that only touches KurnCore types lives in `Packages/KurnCore/Tests`**,
  not `KurnTests`, so it runs on Linux next to the code it tests.
  Harness-only tests similarly live in `Packages/AgentHarness/Tests`, and tests of the provider layer's
  pure logic in `Packages/KurnProviders/Tests`.
- **Never construct `AVSpeechSynthesizer` or `AVAudioPlayer` in a test**: on the
  CI simulator they hang and take the whole test process down
  (`ReadAloudEngineTests` records why).
- Framework-bound files are split the same way every time: the decisions move
  into a tested type (in KurnCore when Apple-free), and what remains — e.g.
  `ModelDownloadConsent+FluidAudio`, `TranscriptionScheduler+BGTask` — is an
  excluded adapter.

To verify a change through CI:

- Push the change to its branch and open (or update) a PR. Every PR runs CI,
  whatever branch it targets (work stacked on an integration branch included),
  but its macOS jobs run only when the changed paths need them;
  pushing to a feature branch alone does not trigger CI.
- Read the run's outcome with the GitHub Actions tooling/API: fetch the
  `app-tests` job log and grep for `error:`
  (compile failures), `recorded an issue` / `** TEST FAILED **` (test
  failures), and the final result line. Treat a green run as the source of
  truth that it compiles and passes.
- Iterate against CI: each fix can surface the next latent error (the Swift
  build stops at the first error), so expect several rounds. State plainly that
  results are pending/observed from CI rather than asserting local success.

## Releasing

`fastlane/Fastfile` has nine public lanes.
`bump_version type:{patch,minor,major}` bumps
`MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` across all targets via direct text
substitution on `project.pbxproj` (not `increment_version_number`/`xcodeproj`,
which reorder unrelated parts of this file because it uses Xcode 16
file-system-synchronized groups), after an unsigned Release archive has succeeded
(CI's pull-request builds are Debug), then commits, tags `vX.Y.Z`, and pushes —
run locally by a maintainer. Pushing that tag starts the pipeline in
`.github/workflows/swift.yml` once all six CI jobs pass: `release` publishes the
GitHub Release; `beta` signs via readonly `fastlane match`, uploads to TestFlight,
and waits for Apple processing; and `store-assets` calls the reusable
`.github/workflows/screenshots.yml` to capture iPhone/iPad/Watch screenshots and
sync them with all localized metadata to the exact project `MARKETING_VERSION`.
Images go through the app's asset library (`fastlane/asset_library.rb`): a distinct file is uploaded once, known by its
digest, and placed in every store language that shows it, so languages and later releases reuse it. The device groups and
accepted sizes are read from Apple's reference data at run time. If that fails, deliver's beta `sync_screenshots` path
(enabled only there) uploads one copy per language. `store_assets` also places the header and search artwork of
`fastlane/creative/` (worded files for English, the wordless `universal.png` elsewhere) and, before and after the upload,
deletes unused screenshots from the library, which has a limit and keeps an image removed from a version: only files our
capture names, in no placement, not reviewed. A failure in any of these steps is a warning on the run.
`beta` and the assets upload each use the protected `release` GitHub Environment,
so every App Store Connect mutation waits for administrator approval. Once `beta`
succeeds and the assets are settled, the protected `submit` job runs; a failed screenshot capture does not hold it (the
version keeps the previous images and `submit` sends the text itself), while an image upload that failed does
(`screenshots.yml`'s `images` output: `replaced`, `untouched` or `unknown`). It runs `submit_review`; that lane
derives version/build from the tagged project, verifies the `vX.Y.Z` tag,
attaches the processed build, and submits it to App Review with
`automatic_release: false`. The standalone
`.github/workflows/app-store-submit.yml` remains a manual retry path. Both refuse a version with no device test recorded
in `docs/release-device-checks.json` on `main` (`Tools/check_release_device_checks.py`: eight checks, each passed or
waived with a reason).
`Tools/validate_store_metadata.py` checks locale/file completeness, text limits,
URLs and the App Store search rules the listing is written against (no keyword
that repeats the name, subtitle, brand or a category; no competitor names; no
price term such as "free" in the name, subtitle or screenshot captions, so that
the app is free and open source is said in the description and promotional
text) in the regular CI job. The store languages are not the UI languages: Apple shows
English (U.K.) or Spanish (Mexico) in most storefronts, so `fastlane/metadata/`
carries regional variants (`en-GB`, `es-MX`, …) of the 7 UI languages.
Screenshots are captured in English only, by one macOS job in `screenshots.yml` for iPhone, iPad and Watch: a job per
language and device was 21 requests for a hosted macOS runner, and many never got one. `scripts/screenshots/render.js`
frames every store language with its own captions over that capture, and the last caption card of the non-English
listings says the app is in their language. The workflow's `languages` input captures more (the seeded meetings follow
the launch language, `DebugSupport/ScreenshotSeedText`); a captured language is then used for its regional variants too
(`es-MX` over `es-ES`). The Snapfile turns off xcodebuild's parallel testing, whose simulator clones a 3-core runner
cannot boot in time. The app asks for a rating through
`ReviewPromptCoordinator` (`Application/`): a finished transcript or summary is
a moment of value, KurnCore's `ReviewPromptPolicy` decides when one is due
(three moments, once per version, 120 days apart), and nothing asks during a
recording, in the background or in a UI test run. No Apple ID password or 2FA prompt is required;
App Store Connect calls use its API key, while signing credentials come from the
private `kurn-certificates` repository. `store_assets` also calls the private
`sync_accessibility_labels` lane to upsert draft Accessibility Nutrition Labels
from `fastlane/accessibility.json` for iPhone, iPad, and Apple Watch through
Apple's `accessibilityDeclarations` API; Fastlane 2.238.0 has no native model for
that endpoint, so `fastlane/accessibility_labels.rb` uses Spaceship's
authenticated request client directly. The public `accessibility_labels` lane
supports `dry_run:true` and `publish:true`; publishing is separate because Apple
rejects publication until the app has a live App Store version. The protected
manual `.github/workflows/accessibility-labels.yml` workflow exposes that
operation for a `v*` tag after the first public release.

SwiftLint limits worth knowing before adding code: file length warns at 600 lines,
function body at 120, cyclomatic complexity at 15, type body at 400.

## CI supply chain

- **CI supply chain:** every `uses:` in `.github/` is pinned to a full commit
  SHA with the version in a trailing comment (Dependabot keeps both current),
  checkouts set `persist-credentials: false`, and workflow inputs reach `run:`
  scripts through `env:`, never `${{ }}` interpolation.
  Secrets that can spend money or ship the app live in protected GitHub
  environments, never at repository level: `paid-evals` (the OpenAI, Anthropic,
  Gemini, Groq, ElevenLabs and Hugging Face keys, read only by the on-demand
  `live-provider-smoke`, `pipeline-eval` and `knowledge-ask-eval` workflows) and
  `release` (App Store Connect and fastlane match). An environment releases its
  secrets only to a job that declares it, after its reviewer approves and only
  from the refs it allows (`paid-evals`: `main`; `release`: the `v*` release
  tags the App Store workflows run on), so a branch with an edited workflow gets
  none. `pipeline-eval` picks its environment by expression: a run that sends
  nothing to a provider (`cloud_providers: none`, `correction: off`) uses
  `evals-open`, which holds no secrets and allows any branch, so a pipeline
  change can be measured on its own branch; anything else uses `paid-evals`.
  That only holds while no paid key is left at repository level, because the
  repository's own secrets reach every environment. `Tools/check_workflow_security.py` (in `static-policy`, tested in
  `Tools/tests/test_workflow_security.py`) fails CI when a job reads a paid or
  release secret without its environment, when a secret is not classified there,
  when a paid workflow is anything but `workflow_dispatch`, when a workflow uses
  `pull_request_target`, `workflow_run`, comment/issue/review/discussion triggers,
  `secrets: inherit` (one documented exception: `swift.yml`'s `store-assets`) or
  `secrets[...]`, or when `.github/CODEOWNERS` loses its owner for `.github/` (the owner owns the whole tree: the paid workflows build and run all of it).
  The check reads the workflow text; that the environments exist with reviewers,
  that the ruleset asks for code-owner review and that provider keys have spend
  limits are repository and provider settings it cannot see. A new secret is
  classified in that script in the same change that uses it.
