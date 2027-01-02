# Providers, consent and settings

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). Vendor clients, summaries, context budgets, cloud consent and keys.

## Providers (`Providers/`)

`LLMProvider` (`Sendable`) abstracts text generation — `summarize`, `streamSummary`,
`chat` — for every backend, cloud or local. Cloud speech-to-text is the
separate `TranscriptionProvider` (`transcribe`), so each vendor conforms to
what it actually serves: OpenAI-compatible endpoints to both, ElevenLabs only
to `TranscriptionProvider`, Anthropic, Gemini and on-device only to
`LLMProvider`. They used to be one protocol with each vendor's missing half
stubbed as a throw; routing a vendor to a capability it lacks is now a compile
error, not a runtime one. `ProviderFactory` is the single place that resolves a provider from `AppSettings`
+ Keychain and throws `AppError.noAPIKey` when a cloud key is missing or
`AppError.onDeviceModelUnavailable` when the on-device model can't run. Vendor
API shapes are modeled by `AIProviderKind` (`openAICompatible`, `anthropic`,
`googleGemini`, `elevenLabs`, `appleOnDevice`); Groq and OpenRouter reuse the OpenAI-compatible
client. What a service behind that shape does differently (default transcription and speech models,
voices and limits, JSON mode, listing query and unrequestable variants) is one `CompatibleVendor`
(`Models/CompatibleVendor.swift`), resolved from the endpoint's host: add a service there, not an
`id` check elsewhere. Aggregator IDs are `vendor/model` (the catalogs and `supportsVerboseJSON` match
the last component).
OpenRouter's `reasoning_details` are merged from the Chat Completions stream (`AgentChatReasoning`),
kept in the message's replay metadata with the model that was asked for, and sent back to that model
only, with tool-call IDs renamed like the calls. `.elevenLabs` (`Providers/ElevenLabsProvider.swift`) is its own shape
(`xi-api-key` auth, Scribe speech-to-text) and is **transcription-only** — it
has no chat/summarize route, so `AIProvider.supportsSummarization` is false only
for this kind (true for every other kind, including on-device), and it's
excluded from the summary/chat provider pickers the same way Anthropic/Gemini
are excluded from the transcription picker.
`.appleOnDevice` is `FoundationModelsProvider`
(`Providers/FoundationModelsProvider.swift`, Apple's `FoundationModels`, no
`#available` guard because the floor is iOS 26): no key, no network, and the
default `aiProviderID` for new installs — an existing user's stored selection is
left alone. `AIProvider.isUsable` (key present, or on-device) is the single
"can this provider be selected" check the pickers and services share. Cloud
calls go through `ProviderHTTPTransport`/`ProviderHTTPPolicy` (timeouts, bounded
retries, redirect limits), `ProviderURLPolicy` (HTTPS-only base-URL validation)
and `Infrastructure/ProviderCircuitBreaker.swift` (a per-provider breaker that
opens after repeated failures so a failing vendor is not hammered on every
retry, and emits a reliability event when it trips; a request whose own content
outgrew the output limit (`summaryTruncated`, `generationTruncated`) is the `contentLimit`
failure, which never counts against the circuit — the provider works, so one very long
meeting must not block titles and other meetings). **Cloud (`.whisperAPI`) transcription is not pinned to
OpenAI** — `AIProvider.supportsTranscription` is true for any `openAICompatible`
provider (OpenAI, Groq, or a custom OpenAI-compatible endpoint the user adds)
plus `.elevenLabs`, since between them they're the only kinds exposing a
transcription route (a Whisper-shaped `/audio/transcriptions` for the former,
Scribe for the latter); Anthropic/Gemini are excluded. OpenAI itself now offers
three transcription models — `whisper-1`, `gpt-4o-transcribe`,
`gpt-4o-mini-transcribe` — kept in `AIProvider.fallbackModels` regardless of
what the live `/models` fetch returns, since that endpoint is dominated by chat
models and can otherwise leave the transcription picker with nothing to show.
`AppSettings.transcriptionProviderID`
picks which one to use, independently of the summary provider, surfaced as a
"Transcription provider" picker in Settings shown only when the Whisper engine
is selected. `ProviderFactory.whisperProvider(for:model:)` resolves the chosen
provider + model (Groq defaults to `whisper-large-v3`, ElevenLabs to
`scribe_v1`, everything else to `whisper-1`). ElevenLabs exposes no listing of its speech-to-text
models, so `fallbackModels` is the whole picker for it: `scribe_v1`, `scribe_v2` and `scribe_v3` (the
batch models; the realtime and medical variants are left out on purpose). `scribe_v3` is selectable but
nothing defaults to it: measured on 2026-12-25 it ties `scribe_v2` on meetings and is worse in Portuguese.

**Native diarization is a provider capability, not an ElevenLabs special
case.** `AIProvider.supportsNativeDiarization` (true only for `.elevenLabs`
today) is the whole seam for a transcription provider whose response already
carries speaker turns (ElevenLabs Scribe's `diarize` parameter): flip that flag
for a future provider's `kind` and have its `TranscriptionProvider.transcribe` populate
`RawTranscript.speakerTurns` however its API shapes that data — nothing else
needs to know the wire format. `DiarizationEngine.transcriptionProviderNative`
is the matching diarizer choice; `PipelineConfiguration.effectiveDiarization`
honors it only when the transcription engine is `.whisperAPI` *and* the
selected provider supports it, otherwise stepping back to `.heuristic` like the
other diarizer fallbacks — no download and no consent flag either, since it
fetches nothing. Transcription and diarization otherwise stay fully independent
axes: choosing `.heuristic`/`.fluidAudio` always runs that exact
engine regardless of which transcription engine or provider is configured, so
e.g. ElevenLabs for transcription with FluidAudio for diarization is an
ordinary, unremarkable combination.

`Providers/ProviderModelsService.swift` separately lists a provider's available
summary models by querying its own `/models` endpoint (auth style branches on
`AIProviderKind`), falling back to `AIProvider.fallbackModels` on a 403 or an
empty response (some vendors, e.g. Groq, reject otherwise-valid keys) — this
backs the model picker in Settings and is distinct from the
completion-calling `LLMProvider` clients above.

Summaries are template-driven: `SummaryPrompt.system(for:)` builds the system prompt
from the chosen `SummaryTemplate` (`Models/SummaryTemplate.swift` — a name and
instructions, which also name the sections the template wants; built-ins are
`.general`, `.standup`, `.interview`, and `.outline`, collected in
`defaultTemplates`). **The reply is plain Markdown in which each `## ` heading
opens a section**, parsed by KurnCore's `SummaryMarkdown` into
`[SummarySection]` (title, Markdown body, plus bullet items and photo
timestamps) — the stored, rendered, exported, translated and read-aloud shape is
unchanged. It replaced a `{ "sections": [...] }` JSON contract: prose inside JSON
strings was where models failed (double-escaped `\n`, fences, prose around the
braces) and needed per-vendor JSON modes, so no vendor is asked for JSON mode or
a response schema any more, and the on-device model generates text rather than
a guided struct. The parser is tolerant: `#### ` stays inside a section, headings
inside code fences never split, a lone `# ` document title is dropped, `# `
headings serve as sections when there are no `## ` ones, a reply with no heading
becomes one untitled section, a fence around the whole reply is removed, and a
reply in the old JSON shape is still accepted (`SummaryJSON`). A line made only
of `📷` and `[mm:ss]` stamps lists the photos a section drew on
(`photoTimestamps`) and leaves the body; translation writes those lines back
(`SummaryService.markdownText(from:includingPhotoReferences:)`) so they survive.
A truncated Markdown reply still parses, so the vendor's finish/stop reason is
what raises `AppError.summaryTruncated`. Templates used to carry a separate list
of suggested section headings; it was folded into the instructions, and a stored
or iCloud-synced template that still has one is migrated on decode
(`SummaryTemplate.instructions(_:foldingIn:)`), while encoding always writes an
empty `sections` key so an older app version can still decode a synced
template. The line under a template's name in the picker and in Settings is
`summaryDescription`: the one-line `details` the user wrote, else a built-in's
localized purpose (`template.<id>.desc`), else the first sentence of the
instructions — never a list of sections. Templates
(built-in presets + user-defined, created/edited via `Views/Settings/TemplateEditorView.swift`
— built-ins can't be renamed or deleted) live in `AppSettings.summaryTemplates`; the user
picks one per summarization via `SummaryTemplatePicker`. `Summary.sections` holds the
template-driven body that the views and export render. `SummaryView` renders inline
Markdown in titles, body text, and item text, with lightweight block handling for
headings and lists.

**A meeting accumulates summaries; it does not have one.** `Meeting.summaries`
is `[Summary]`, one per generation run, and each `Summary` records the
`templateName`, provider and model it came from. Running the same transcript
through General and then Standup keeps both, so templates can be compared
side by side instead of overwriting each other — which is why the summary
provenance is stored per summary rather than read from current settings.

The consequences show up across the UI, and new code should follow the same
convention rather than reaching for a singular summary:

- `Meeting.latestSummary` (max by `createdAt`) is the **default selection**,
  not the meeting's summary. `MeetingDetailView` holds `selectedSummaryID` and
  re-points it at the latest whenever `meeting.summaries.count` changes, so a
  freshly generated summary is the one shown.
- `MeetingDetailTabs` renders a switcher over `summaries` sorted newest-first,
  with per-summary delete. `MeetingsListComponents` shows a count badge, and
  `MeetingShareSelectionView` lets the user pick which summaries to export.
- `MeetingFilter`'s `hasSummary` tests `summaries.isEmpty`, not a nil check.
- Single-summary consumers pick deliberately: `MeetingExport` and the chat's
  context builder both take `latestSummary`, because "the newest one" is the
  sensible default when only one can be used.
- **Summaries can be compared.** The summary pill menu's "Compare side by side" (`SummaryCompareView`) lays the summary on
  screen against another of the same meeting: "Only differences" lists the lines unique to each side grouped by section
  title (KurnCore's `SummaryDiff`, which runs locally with no AI call), "Everything" shows both in full. The compared
  units are Markdown snippets (`SummaryDiff.input(for:)`), so both modes draw them with `MarkdownText`.

Every provider HTTP call funnels through `LLMHTTP.sendValidated`, which retries
transient transport errors and `429/500/502/503/504` with exponential
backoff + jitter (honoring `Retry-After`), instead of failing outright on a
momentary blip. `SummaryService` sends the whole transcript in one request
whenever it fits the model's `ContextBudget`, and only otherwise takes a
map-reduce pass (condense each block, then summarize the combined notes); it
raises the output budget/timeout (8192 tokens, 300s) so long transcripts don't
truncate mid-JSON or time out; a truncated response surfaces as
`AppError.summaryTruncated` instead of a confusing decode error.

**What a text request asks of a model is decided once, for every provider**, in `TextModelProfile` (Providers/): how
much it may write and the reasoning effort sent. The vendor clients, `ContextBudget.resolve` and Knowledge extraction read
it; none has a rule of its own. **What the provider's API reported within the last day comes first; the catalog fills in
what it leaves out**, and an older report counts only where the catalog has nothing. The same order gives the price of an
estimated cost (`ModelContextWindowStore.price`). A reported output limit is capped at 32,768 for a model the catalog does
not know. A compatible listing that says a model thinks by default and takes a low effort, or quotes its price
(OpenRouter), is kept as `ListedModelFacts`; the first sends `reasoning_effort: low`, as OpenAI's GPT-5 and later always
get. Thinking counts against the output budget, so without this an OpenRouter model could spend all 8,192 tokens before
answering. A router that quotes no price of its own stays unpriced, and OpenRouter's higher rates past a prompt size or at
some hours are not applied. The facts are refreshed, at most once a day per model, on activation for the models in use
(`ProviderModelMetadataService.modelsInUse`), in the pickers, before a chat run and before a meeting's Knowledge
extraction. Summaries never carry an effort, and Anthropic and Gemini are sent none.

**The single-pass budget is per model, in tokens** (`ContextBudget`, KurnProviders; its per-provider
`resolve` lives beside `ModelContextWindowStore` in Providers/).
It used to be a fixed 80k characters for every cloud model — sized for the
smallest window any vendor had, so a two-hour meeting always went through lossy
staged notes, and wrong by a factor of four for Chinese, where a character is
about a token. `ContextBudget.resolve(provider:model:)` takes the window the
provider's `/models` listing reported (Gemini `inputTokenLimit`, Groq
`context_window`, OpenRouter `context_length`, remembered by
`ModelContextWindowStore`), else AgentHarness's `ModelContextWindows` table by
model family, else `ContextBudget.conservative` (the old thresholds); Apple's
on-device model always gets `ContextBudget.onDevice`. From a window it reserves
the output budget, prompt overhead and a 20% margin, and caps any single
request at 100k tokens. `TokenEstimate` counts per script (3.5 characters per
token for alphabetic text, 1 for CJK/Thai/Hangul), deliberately pessimistic.
A wrong window is safe by construction: a provider rejecting the input as too
long (`AppError.isContextOverflow` — 413, or a 400/422 whose message names
the context) sends the same work down the staged path with the conservative
budget, or rethrows when that would not split anything. The same budget and
fallback drive Knowledge extraction's full-context decision; the services take a
`ContextBudget.Resolver` at construction so tests can force either path. The
agent chat plans against the model's window instead (see "Agent harness").

**Summary requests stream.** `SummaryService` calls `LLMProvider.streamSummary`
for the single pass, every map block and the reduce: the same Markdown contract
as `summarize`, received over SSE (OpenAI and Anthropic `"stream": true`,
Gemini `streamGenerateContent?alt=sse`). That swaps the buffered request's
fixed 300 s total timeout for `HTTPPolicy.streamingSummary` — 300 s of
*silence* (`idleTimeout`, applied as the request's `timeoutInterval`, which
URLSession enforces as inactivity) within a 900 s total — so a long
generation that keeps writing is no longer cut off. Truncation is read from
the stream's final finish/stop reason, exactly as the buffered parse did.
`streamSSE(retriesBeforeFirstPayload:)` retries a 429/5xx or an unopened
connection by `sendValidated`'s rules (Retry-After honoured, ambiguous
timeouts not replayed) but never after the first payload; chat does not opt
in. While it streams, the Summary tab shows a live, unformatted draft the way
the chat shows its reply. One status line (`SummaryStatusLine`) is the only place that shows the time:
"Thinking · model · 0:12" until the first fragment, then model, time and word count (the model without its vendor, and left out when the line does not fit), below
the text growing in a bounded window with a trailing cursor, replaced by the
formatted summary when generation finishes. The raw stream is Markdown, and
KurnCore's `SummaryDraftPreview` passes it through character by character with
the syntax a reader should not see removed — `#` markers (the title stays, after
a blank line), photo-reference lines and fence lines — holding back only the
start of a line while it could still be one of those; plus a word count
(`StreamedWordCount`). `SummaryService` reports it as numbered
`SummaryDraftSnapshot`s — empty at the start of every map block and the
reduce — and `SummaryViewModel.recordSummaryDraft` ignores one that lands
after a newer snapshot or after the run ended. The on-device model and test
doubles fall back to the extension default, which is just `summarize`, so
they show only the status line. Summary generation is
owned by `SummaryViewModel.startSummary`, which keeps the Summary tab in a
non-reentrant progress state and supports cooperative cancellation.

## Cloud consent

One rule covers every feature that sends content to a cloud provider: content
leaves the device only under a grant for that provider's destination
(`provider.id|baseURLString`) and purpose. KurnCore's `CloudConsentLedger`
(`Consent/CloudConsentLedger.swift`, stored by `AppSettings+CloudConsent.swift`
under `settings.cloudConsents.v1`) holds the grants. There are two purposes:
`onRequest` (summaries, chat, documents, regenerating a title) and `automatic`
(per-recording: cloud transcription, automatic titles, correction, Knowledge
extraction). An automatic grant also covers on-request use. A changed endpoint is
a new destination, and the on-device provider never needs a grant. Feature
toggles still choose which features run, and `correctionEnabled`
and `aiTitleCloudEnabled` mean "send to my summary provider": turning one on, or
choosing a summary provider while one is on, records that provider's automatic
grant, so the ledger always shows where they send. A toggle is not a grant: titles
and the correction pass call `allowsCloudSend(to:trigger:)` or `allowsCloud` where
the send starts, and Knowledge extraction checks its provider's grant itself. Audio keeps its own
per-destination upload consent (`hasCloudTranscriptionConsent`, the cloud-upload
dialog): audio and text consent never authorize each other.
`revokeAutomaticCloudConsent` withdraws the grant, clears the legacy transcription
consent key and turns off the per-recording features sending to that destination
(correction and titles for the summary provider). Choosing a cloud summary provider
records its on-request grant, and `revokeAllCloudConsent` (Privacy & Cloud's "Remove
all permissions") also moves the summary and Knowledge providers on that
destination, and Read Aloud on it, to on-device. A summary-provider fallback
(`ensureProviderSelectionsAreUsable`, `removeProvider`) never picks a destination marked withdrawn
(`CloudConsentLedger.withdrawn`, set by removing all permissions, cleared by a new grant). The
first launch with no stored ledger migrates what was already allowed (a keyed
cloud summary provider and its enabled per-recording features; audio consent is
kept as it was), so an upgrade asks nothing again. Settings → Privacy & Cloud
(`PrivacyCloudSettingsView`) lists each destination's grants, its audio upload
consent and the features using it, plus the non-AI sharing (template sync, diagnostic reports).
Consent is enforced when work starts: work already running (a multi-chunk upload,
a staged summary, a conversation's earlier tool results) finishes under the
consent it started with.
Knowledge uses the same grants: Settings → Knowledge lists on-device and every
keyed cloud provider, and choosing a cloud provider without the automatic grant
asks first (`knowledge.settings.cloud_message`). Extraction needs the automatic
grant and Ask the on-request one.
Live transcription by a cloud provider has a third audio permission of its own ("Live transcription").
On-device model downloads keep their own per-model consent because none of
the user's content is sent.

## Settings & secrets

`AppSettings` (`@MainActor @Observable`) holds non-secret preferences in
`UserDefaults`, persisting on `didSet`. **API keys never go here** — they live in the
Keychain via `KeychainManager`, keyed by `AIProvider.keychainAccount`. Built-in
providers keep a `legacyKeychainAccount` for backward compatibility; custom providers
use `provider_<id>_api_key`. A few preferences also mirror to non-persistent global
state in their `didSet` — e.g. `logLevel` pushes to `AppLog.minimumLevel` so the
logging gate reflects the user's choice immediately (also synced once on init).

Settings is a **hub, not one long form**. `SettingsView` is a short list of
`NavigationLink` rows grouped into Intelligence / Capture / Library / System,
each pushing a focused screen in `Views/Settings/` (`ProvidersSettingsView`,
`SummarySettingsView`, `SearchAndTagsSettingsView`, `RecordingSettingsView`,
`LiveTranscriptionSettingsView` (opened from a row above Transcription's modes),
`TranscriptionSettingsView`, `KnowledgeSettingsView` (the
one Knowledge screen; the former `WikiSettingsView` merged into it),
`StorageSettingsView`, `SupportSettingsView`, `AboutSettingsView`). Only
the destructive "Delete all data" reset stays on the root. Support holds Health & Recovery, Diagnostics and Usage;
because recovery is a level down, the Support row warns while a recording waits to be recovered
(`HealthRecoveryAggregation.hasAudioToRecover`), and never for past failures or warnings.

**Key status is observable through `AppSettings.credentials`**
(`Settings/CredentialStore.swift`). The Keychain is not observable, so
the screens used to pass a `keyRevision` counter down by hand and read
`SecItemCopyMatching` on every render — and the transcription settings opened
from Recording or from a meeting got a constant `0` and never refreshed. Every
UI key read and write now goes through the store: `hasKey(for:)`,
`isUsable(_:)` and `isUsableForSpeech(_:)` cache definitive answers (never a
failed, e.g. locked, read) until the next `saveKey`/`invalidate`, which bumps
an observable `revision`. Keychain items outlive the app, so the first launch of a new installation removes the keys it
finds (`removeKeysOfPreviousInstallation`). `ModelStoreBootCoordinator` decides what a first launch is, right before it
creates the store: no store and no `StoreRecovery/` folder, with protected data available. An update always has one of the
two, so its keys stay. A restored backup that left meetings out has neither and counts as a new installation. Views never call `KeychainManager` directly;
non-UI code (`ProviderFactory`, services off the main actor) still does,
through `AIProvider.isUsable`, because it needs the value at call time — each
of those takes the keychain as a parameter or property defaulting to
`KeychainManager.shared` (`keychain:`, `isUsable(in:)`), never a `.shared`
inside its body. Each
write also runs `AppSettings.ensureProviderSelectionsAreUsable()`
(`AppSettings+ProviderSelection.swift`, alongside `configuredProviders` and
its summary/transcription subsets): a key removed anywhere must never leave
the summary or transcription provider pointing at one without a key. The
Settings root re-runs it on appear for what no write announces, such as the
on-device model becoming unavailable.

`ModelDownloadController` (`ViewModels/`, `@MainActor @Observable`) owns the
FluidAudio download machinery — which `ModelSet` is in flight, the per-feature
consent dialogs, the engine choices deferred until a download succeeds, and the
installed-model list. It is created in `KurnApp` and injected app-wide: the
Transcription, Live transcription and Storage screens all read `isDownloading` and can
all start a download, and so can the diarization prompt on a meeting's
transcript — two controllers would each track a download the other knew nothing
about. Screens that can trigger one attach `.modelDownloadAlerts(_:settings:)`.

**Three settings are off by default, for two different reasons.**
`correctionEnabled` makes paid cloud LLM calls on *every* transcription, so it
cannot be a default; `aiTitleCloudEnabled` likewise gates the automatic
post-transcription title when the summary provider is a cloud vendor, since it
sends the whole transcript (on-device titles and an explicit regenerate are
never gated — `AITitleCoordinator.allowsGeneration`). `templatesSyncEnabled` costs nothing per
transcription and involves no LLM at all, but it is the first setting that
sends anything off the device — which is reason enough here.

**Template sync is iCloud key-value, deliberately not CloudKit.**
`CloudSettingsSync` (`Settings/`) is a thin wrapper over
`NSUbiquitousKeyValueStore`, in the same spirit as `KeychainManager`: no
business logic, just get/set/observe. Adopting SwiftData+CloudKit instead would
pull the app's whole model container — meetings, transcripts, summaries —
toward iCloud, which is exactly what the local-first design rules out. Only
`AppSettings` decides what gets written; the `CloudKeyValueStore` protocol is
the seam that keeps this testable on CI, which has no signed-in iCloud account.
`TemplateSyncMerger` is the pure merge: per id, whichever side has the later
`updatedAt` wins. Built-ins never sync — `AppSettings.mergedTemplates` already
re-seeds them locally — so only user-created templates are reconciled. Deletions
deliberately do **not** propagate in this v1: an id reappearing after a delete
just means the other device hasn't synced its own delete yet.

`UsageStats` (`Models/UsageStats.swift`) holds local-only counters — recordings
completed, per-`TranscriptionEngine` and per-`SummaryTemplate` tallies —
persisted as a JSON blob in `AppSettings` the same way `summaryTemplates` is,
and rendered by `UsageInsightsView`. Pure on-device self-observability; it is
never transmitted anywhere.
