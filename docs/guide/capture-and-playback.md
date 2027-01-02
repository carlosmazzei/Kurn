# Capture and playback

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). Recording, the Watch and Live Activity, playback, enhanced copies and read aloud.

## Cross-device control (Watch + Live Activity)

`RecordingCommandRouter` (main-actor singleton) is the single dispatcher: the live
`RecorderViewModel` registers `onPause/onResume/onStop/onTogglePause` closures while
recording. Both the Lock Screen Live Activity (via `RecordingControlIntent`, a
`LiveActivityIntent` hidden from Shortcuts — the app declares no URL scheme, since
any app could open one and stop a meeting being recorded)
and the Apple Watch (via `PhoneSessionController` over WatchConnectivity) route
through it. The recorder pushes state to the Watch with `updateApplicationContext`
(survives disconnects). There is deliberately no continuous audio-level stream to
the Watch: the recorder screen used to animate a decorative, already
`.accessibilityHidden` level meter fed by a 0.2s-throttled `sendMessage` push on
every audio buffer, which cost real battery/radio on both devices for a purely
cosmetic element — the title and ticking timer already communicate that
recording is active, which is what watchOS HIG glanceability calls for on a
single-screen remote control. `Services/RecordingControl/LockScreenRecordingController.swift` owns the
ActivityKit (`Activity<RecordingActivityAttributes>`) lifecycle — `start`/
`update`/`end` mirror `AudioRecorderService.State` into the activity's
`ContentState`; the actual Live Activity UI is rendered separately by the
`KurnLiveActivityExtension` widget target. The Live Activity's Stop and
Pause buttons also end or update the activity inside
`RecordingControlIntent.perform()` and await it: once capture stops or pauses,
nothing may keep a backgrounded app alive, so the controller's own unstructured
tasks could be suspended before they ran, leaving the Lock Screen timer
counting over a stopped or paused recording. Pause applies
`ContentState.togglingPause(at:)` to the state read *before* the recorder acts,
and only when `RecordingCommandRouter.handle` reports a live session handled it.

A surface never claims what the phone did not confirm. `RecordingSurfaceState` is what the recorder tells both of them,
including whether the system, not the person, paused it ("Interrupted"). The router reads `isRecording` after a pause,
a resume or a toggle: a resume fails without an error while a call holds the microphone, and then the Watch gets
`notApplied` and the Live Activity keeps its state instead of drawing a recording that is not running. Every command
reply carries the recorder's state (`PhoneSessionController.answer`), so the answer itself updates the Watch.

`WatchRemoteSession` holds the Watch's rules as plain values, tested in `KurnTests`: one command at a time, shown as
pending until the phone answers; a reply never overwrites a state that arrived while it was on its way; and no answer
puts the state in doubt (`isOutOfDate`) rather than changing it. While a recording is on the Watch's screen it sends
`.status` every 15 seconds and when reachability changes, never with the wrist down. That message wakes an app the
system ended on the phone, whose answer is that nothing is recording. The Live Activity does not get such a warning:
iOS can ignore an app's updates while it records in the background, so silence there proves nothing.

The watchOS target compiles a few app files by explicit reference in `project.pbxproj`, never a copy:
`Kurn/Services/WatchSessionProtocol.swift` (`WatchCommand` and the `WCSession` dictionary keys and state strings),
`Kurn/Services/RecordingControl/WatchRemoteSession.swift` and
the design tokens `Theme.swift`, `Theme+Layout.swift` and `Theme+Stage.swift`, which the Live Activity extension
compiles too. Those files must build on watchOS (SwiftUI or Foundation only).

`AppSettings.capture.hideLiveActivityMeetingTitle` (**default on**) is applied in
`RecorderViewModel.displayTitle`, which substitutes a generic localized string
for `meeting.title`. That one property feeds **both** the Live Activity and the
paired Watch, because both are glanceable surfaces someone other than the owner
can read — the Lock Screen and Dynamic Island on one side, a wrist on the other
— and a title like "Performance review — Ana" would otherwise leak from the
locked device the rest of the app is careful to protect. Anything else pushed to
those surfaces should honor the same setting through the same property rather
than reading `meeting.title` directly.

`RecordingActivityAttributes` (`Infrastructure/RecordingActivityAttributes.swift`)
is likewise a single file compiled into both the `Kurn` and
`KurnLiveActivityExtension` targets.

## Minimizable recorder (`ViewModels/Recording/RecordingSessionController.swift`)

The live recording is an app-wide session, not a property of the screen that
shows it. `RecordingSessionController` (built by `AppComposition`, one per
store) owns the session's `RecorderViewModel` and the task that starts it;
`RecorderView` only presents it. `RecordingSessionPresenter`, attached once in
`ContentView` above both layouts, shows the recorder as a sheet while the
session is expanded and, once minimized (the chevron, or swiping the sheet
down), a floating Liquid Glass mini bar — status, title, elapsed time,
pause/resume, stop — in the bottom safe area of every screen; tapping it
expands the recorder again. Capture, the Live Activity, the Watch and
`RecordingCommandRouter` never depended on the view, so none of them changed.

Rules that keep it safe:

- **Only a running capture minimizes** (`canMinimize`): while the mic is being
  chosen, permission was denied or the engine is still starting there is
  nothing to collapse into, so dismissal stays disabled.
- **Attention brings it back.** An error or permission denial is presented by
  the full recorder, so `surfaceIfNeeded` re-expands a minimized session.
  Every stop path (recorder, mini bar, Live Activity, Watch) lands on
  `didSaveRecording`, which the presenter turns into `finishIfSaved()`.
- **One session.** `begin(meeting:)` while one exists re-opens it rather than
  starting a second capture; the list's record button and a meeting's "Add
  segment" both go through it.
- **Both surfaces say the same thing.** `RecorderCaptureStatus` maps the capture to the words of the full recorder and
  the mini bar. A pause the person did not ask for reads "Interrupted", and `statusDetail` puts the reason and the next
  step right below it. The two Stop buttons go through `finishFromScreen()`, which draws "Saving…" before
  `stopAndSave()` closes the file on the main actor; the Watch, the Live Activity and the continuity guard call
  `stopAndSave()` directly, because they need its result at once.
- **Allowing the microphone in Settings is enough.** When the scene becomes active again,
  `resumeAfterMicrophoneAccess()` reads the permission without prompting and starts the denied session.
  iOS may instead end the app when the permission changes; it then reopens on the meetings list.
- **The meeting being recorded stays reachable, so its live row is
  protected.** `Recording.isCaptureInProgress` (`.preparing`/`.recording`/
  `.finalizing` — launch recovery moves a dead process's leftovers to
  `.recoveryNeeded`, so at runtime these mean a live capture) makes
  `RecordingSegmentRow` show "recording in progress" instead of the recovery
  affordance, and `MeetingLibrary` refuses to delete a meeting or recording
  in that state; "Delete all data" is refused while
  `RecordingCommandRouter.hasActiveSession`.

## Frictionless capture (`AppIntents/`, `Services/RecordingControl/RecordingLauncher.swift`)

`StartRecordingIntent` (Siri / Shortcuts via `KurnShortcuts`) and
`StartRecordingControl` in `KurnLiveActivityExtension` (Control Center, Lock
Screen, Action Button) and that target's `StartRecordingWidget` (Home Screen,
Lock Screen accessory and StandBy on iPhone and iPad) all open the app and post a process-local start request;
`RecordingLauncher` creates and queues the meeting, which
`RecordingSessionPresenter` starts through the same session a tap uses, and the existing pause/resume/stop commands still
converge on `RecordingCommandRouter`. The launcher is not a singleton: `AppComposition` builds one per store (in
`AppEnvironment`, with its meeting factory) and `startListening()` connects it to the intent's notification and to the
router, which keeps a weak reference for a Watch `.start`; a replaced store's launcher stops listening. A request posted
before any launcher listens gets no reply and the intent reports it as not accepted after its timeout. Capture deliberately starts **without**
waiting for `RecordingAccessGate` — a control that first demanded Face ID would
miss the moment it exists for — while `SecurityCoverWindow` keeps meeting content
hidden. External commands are idempotent (a duplicate start/stop is a no-op, not
a second meeting), and the intent distinguishes "request accepted" from
microphone permission and actual capture.

`StartRecordingWidget` is static on purpose: one timeline entry with
`.never` refresh, no App Group, nothing read from the app. A widget is
visible on a locked device and in StandBy, so it must never show a meeting
title, count or last recording — the same reasoning as
`hideLiveActivityMeetingTitle`.

## Capture continuity (`Services/Capture/CaptureContinuityGuard.swift`)

A capture must not die silently once the app leaves the foreground. `RecorderViewModel` builds one
`CaptureContinuityGuard` per recorder: `begin()` when capture starts, `end()` on every way it ends. The decisions
live in KurnCore's pure `CaptureContinuityPolicy` (tested on Linux); the guard and the recorder only apply them.

- **A background window held for the whole capture** (`BackgroundActivity`, through the `BackgroundExecutionWindow`
  seam of the chat). Its wind-down callback fires while time remains, not at the system's own expiration:
  `windDown` decides by `CaptureContinuityPolicy.windDown(isRecording:isPaused:engineRunning:pausedBySystem:)`. A
  recording whose engine is not delivering audio, or one the system (not the person) paused, is closed now through
  the normal stop-and-save path, so the file is complete instead of waiting for the capture journal's rebuild; a
  running engine is never ended on a wrong reading of "time is short"; a pause the person asked for is theirs to
  resume.
- **Automatic restart of an engine the system stopped** (`AudioRecorderService+Continuity`). Only pauses whose
  `AudioRecorderPauseReason.restartsAutomatically` is true (`engineRecoveryFailed`, `engineRestartFailed`,
  `captureStalled`) schedule attempts after 1, 3, 8 and 20 s (`CaptureContinuityPolicy.restartDelays`), each
  reactivating the audio session first, since a restart from the background fails on a deactivated one. A user
  toggle, a Watch command, an audio interruption, a lost route and a sink failure are never resumed here (they need
  a decision). The app returning to the foreground, or protected data becoming readable again, makes one more
  attempt (`appBecameActive`).
- **A refused tap is an error, not a crash.** AVFAudio raises an `NSException` when the tap's format no longer
  matches the hardware (a route still changing), which Swift cannot catch, so the tap is installed only through
  `AudioTapInstaller.m` (`Kurn-Bridging-Header.h`). The recorder then stays paused with no tap, rebuilds it on the
  next resume whatever the format says, and the automatic restart activates the session before reading the format,
  which is the input hardware's.
- **A trace a killed process leaves.** A heartbeat line goes to the operation log every 15 s in the background and
  60 s in the foreground (state, engine running, app state, remaining background time, elapsed, frames written),
  next to capture start/stop notes. Every beat also sends the Live Activity its state again, and
  `LiveActivityUpdateAudit` logs whether the previous update was applied (`live activity update applied=`), because
  iOS is reported to ignore, without an error, updates from an app using audio in the background. For the same reason
  the activity has no `staleDate`: a missing update is not evidence that the recorder stopped, and a healthy locked
  recording must not read as stopped. A killed app's activity keeps counting until the next launch ends it
  (`RecordingRecovery`). `AppComposition` also repairs capture journals right
  at launch (`RecordingRecovery.repairFromCaptureJournals`), so a launch the person never opens still leaves the audio
  readable.
- **The person is told once.** A local notification (`CaptureAlert`: paused by the system, saved before suspension;
  `UserNotificationCaptureAlerts`, the only capture file that touches `UNUserNotificationCenter`, an excluded adapter) is posted
  when the system paused the capture while the app is out of sight, once per pause. Authorization is provisional
  (`.provisional`), so it arrives quietly and a capture started from the lock screen is never interrupted by a prompt.

`CaptureContinuityGuardTests` and `AudioRecorderContinuityTests` drive it with a fake window, poster and clock; a
suspension on a physical device (lock, background, a call, another app taking the microphone) remains a release check.

## Playback

`AudioPlayerService` (`@MainActor @Observable`, one per `MeetingDetailView`)
wraps a single `AVAudioPlayer`, and owns two things beyond it. The screen reaches it
through `MeetingPlaybackViewModel`, which decides what to open (the original or the
enhanced copy, never a file being rendered) and holds the error.

`Services/Playback/NowPlayingController.swift` publishes to
`MPNowPlayingInfoCenter` and accepts `MPRemoteCommandCenter` commands
(play/pause/toggle, ±15 s, scrub). This is not optional polish: the app declares
`UIBackgroundModes: audio`, so without it playback continues when the screen
locks with **no controls and no metadata** anywhere — Lock Screen, Control
Centre, Dynamic Island, AirPods stem, CarPlay, Watch. Two rules hold it
together: commands are registered on `load` and *removed* on `stop`, because the
command centre is process-wide and a torn-down player must not keep answering
it; and metadata is published only on state changes, never on the player's 0.1 s
tick, because Now Playing extrapolates position from the rate.
`NowPlayingController.info(...)` is split out as a pure builder so the metadata
contract is testable without a Lock Screen.

Audio-session events are handled the same way the recorder handles them — the
player had none of this, so an incoming call left `isPlaying` true over a
stopped player: interruption `.began` pauses and `.ended`+`.shouldResume`
resumes, `.oldDeviceUnavailable` pauses (unplugging headphones must not dump a
meeting into the speaker), the category mode is `.spokenAudio` rather than
`.default`, and `stop()` deactivates the session with
`.notifyOthersOnDeactivation` so whatever was playing before can resume.

## Enhanced playback copies

Playback can use a second, derived `.m4a` per recording — loudness-normalized,
equalized and gently compressed — rendered offline by
`Services/Enhancement/PlaybackEnhancementRenderer.swift` and generated **on
demand**, the first time the user turns enhancement on for that recording.
Doing it offline is what keeps `AudioPlayerService` on `AVAudioPlayer`: the
player only picks which URL to open, so there is no realtime graph and no
reimplemented seek.

Two passes, because loudness cannot be known in advance. The first measures
integrated loudness to ITU-R BS.1770-4 (`Services/Enhancement/LoudnessMeter.swift`)
**at 48 kHz** — the only rate the standard's coefficients are valid at, so the
measurement pass renders there rather than re-deriving them. The second applies
the resulting gain *at the input*, ahead of the EQ and compressor, which is what
makes the compressor's fixed threshold mean the same thing for every recording
in the library. Tuning lives in `Packages/KurnCore/Sources/KurnCore/Playback/PlaybackTuning.swift` as a
pure value type so tests can assert it stays gentler than the ASR chain in
`AudioPreprocessor` — different job, different ears.

**Copies live in `Documents/Recordings/Enhanced/` under the same file name as
the original, never beside it with a suffix.** Every existing sweep over the
recordings directory is shallow, so a nested directory is invisible to all of
them by construction. A suffixed copy would be worse than deleted:
`RecordingRecovery` parses the meeting ID from the name prefix, so it would be
adopted as a second `Recording` and shown in the library as a duplicate. The
same choice means adding the directory to `AudioFileStore.delete(fileName:)`'s
search list makes every existing deletion path drop the copy with the original,
without any caller knowing the copy exists. `AudioFileStore.enhancedDirectoryPath`
only computes a URL; `ensureEnhancedDirectory()` is the creating variant and is
called only by the writer, because `delete` runs in a loop and creating plus
re-stamping a directory on every iteration is filesystem work for nothing.
The derived copies can also be reclaimed together from Settings → Storage;
the original recordings and their transcripts remain untouched.

`Recording.enhancedAudioVersion` (`0` = none) doubles as an existence and a
staleness check against `PlaybackEnhancementRenderer.currentVersion`; bump that
constant when the tuning changes and existing copies regenerate instead of being
served. `AudioPlayerService.load(fileName:enhanced:)` keeps `loadedFileName`
reporting the **logical** recording name — the whole UI keys row-to-player
identity off `player.loadedFileName == recording.fileName`, so the variant must
stay an internal detail of which URL to open.

The chain is preceded by a neural denoise pass
(`Services/Enhancement/PlaybackEnhancementNeuralPass.swift`) running streaming
GTCRN, converted from its official PyTorch checkpoint by `Tools/gtcrn/` (macOS +
`coremltools`) and driven frame by frame by `SpeechEnhancer` over the existing
`Pipeline/STFT.swift`. GTCRN is small enough to run over complete meetings, so
there is no duration cutoff.

**Running with no model installed stays a supported configuration**, not a
degraded one: `SpeechEnhancer` returns `nil`, `renderNeuralMix` returns `nil`,
and the DSP chain renders the source directly. Denoising is the smaller half of
making a far-table voice audible — it removes the noise *around* a quiet talker
without making the talker louder, which is the compressor's and the loudness
normalization's job.

The model is 16 kHz, so the pass is **decode → enhance → resample → mix**, file
backed at every step (Float32 `.caf` in the temp directory) so memory stays
bounded by one 4096-frame block rather than the whole meeting. Four things about
it are load bearing:

- **The dry/wet sum** (`PlaybackTuning.wetMix`, 0.85) is not a hedge against the
  model. It restores the 8–12 kHz band a 16 kHz model cannot represent, which is
  otherwise simply gone from the enhanced copy.
- **`latencyFrames` is the number a mistake in is audible.** GTCRN's online
  overlap-add retains its first hop and flushes its final hop, so its file output
  is already aligned and reports zero. `SpeechEnhancerTests` still substitutes
  an enhancer that inverts its input and cross-correlates the rendered result
  against the source, so an alignment regression fails end to end.
- **A short wet tail is tolerated, not fatal.** Three stages each round their
  frame count, so the wet stream can end a few frames before the dry. Those
  frames are left dry and logged; throwing would discard the entire neural pass
  and silently revert to DSP-only over a rounding difference.
- **`STFT` uses GTCRN's exact framing:** a 512-sample square-root Hann analysis
  and synthesis window with a 256-sample hop. The squared windows overlap-add to
  one; using the diarization path's analysis-only Hann would amplitude-modulate
  the enhanced stream.

`ModelStoreProtection` (`Persistence/ModelStoreProtection.swift`) applies
the same `.completeUnlessOpen` file protection to the SwiftData store itself
(`default.store` plus its `-shm`/`-wal` sidecars in Application Support),
since transcripts and summaries live there as JSON `Data`. It must run before
the `ModelContainer` is created and is a no-op on a fresh install with no
store file yet. Despite the similar name, it is unrelated to `ModelStore`
(below), which manages downloaded FluidAudio model files, not app data.

**All meeting-derived persisted data is encrypted at rest by this same
mechanism.** The semantic-search index (`SemanticChunk` — passage text plus its
embedding `vectorData`) and any future chat-history model are `@Model`s in the
one app store, so they inherit `.completeUnlessOpen` automatically. The rule
this imposes: never write vectors, transcript-derived text, or chat content to a
loose file, a cache directory, or `UserDefaults` — keep it in the SwiftData
store. Embedding vectors are stored in-store as raw `Float32` `Data`
(`Infrastructure/Extensions/VectorData.swift`), deliberately not in a separate
on-disk vector file, precisely so no unprotected sidecar is introduced.

## Read aloud (text-to-speech)

Summaries and generated documents can be read aloud from an
inline `ReadAloudControl` above each (`Views/MeetingDetail/ReadAloudControl.swift`: play/pause,
previous/next paragraph, stop, progress, and the failure shown inline under the
control whose text failed — an alert could land behind a sheet).

- **The on-device voice is the default.** `ReadAloudPreferences`
  (`Models/SpeechSynthesisCatalog.swift`, one JSON blob in
  `AppSettings.readAloud`) starts on `.appleOnDevice`, which here means
  `AVSpeechSynthesizer` — not FoundationModels, so `isUsableForSpeech`, unlike
  `isUsable`, is true on every device. Picking a cloud voice in Settings → Read
  Aloud is the opt-in for sending the text being read to that provider.
  `AppSettings.speechProvider` falls back to on-device when the stored choice
  loses its key.
- **Which providers speak is keyed off `AIProviderKind`**
  (`AIProvider.speechSynthesisAPI`): OpenAI-compatible `/audio/speech`,
  ElevenLabs `/text-to-speech/{voice_id}`, Gemini `generateContent` with an
  `AUDIO` modality; Anthropic has none. Groq is special-cased by id like
  `defaultTranscriptionModel`: Orpheus models, WAV only, 200 characters per
  request. Voices and models are suggestions — Settings also accepts free text.
- **`SpeechSynthesisProvider` is a separate protocol from `LLMProvider` and
  `TranscriptionProvider`** (`Providers/SpeechSynthesisProvider.swift`,
  conformers in `CloudSpeechProviders.swift`), one per capability, so a
  speaking vendor gains no text-generation route it cannot serve. Request builders are `static` for tests; speech requests are
  marked idempotent (a replay only costs money) and a 2xx body that is not audio
  is rejected before `AVAudioPlayer` sees it. Gemini's bare PCM is wrapped by
  KurnCore's `PCMWaveFile`.
- **What is said comes from KurnCore's `SpokenText`**, not the raw Markdown:
  headings and bullets become sentences, `[mm:ss]` citations, links, emphasis,
  code fences and URLs are dropped, tables read row by row. It also chunks the
  text to `maxSpeechCharacters` at paragraph → sentence → word boundaries,
  never dropping a word. Pure Foundation, tested on Linux.
- **The floating bar (`ReadAloudBar`) states only what is known.** A status word with elapsed seconds under it while a chunk is
  being prepared (a provider answers with the whole audio, so there is no percentage, only an unmeasured bar), then
  time listened and the share of the text read, weighted by chunk length (KurnCore's `ReadAloudProgress`/`ReadAloudClock`; each engine
  reports `chunkFraction`). It is opaque.
- **Audio never touches disk.** `CloudSpeechEngine` plays each chunk with
  `AVAudioPlayer(data:)` and prefetches the next one; the audio is as
  meeting-derived as the text it speaks.
- **One reader for the app.** `ReadAloudController.shared` (a singleton like
  `RecordingCommandRouter`, which also keeps it reachable from Settings in the
  security cover window) owns the `.playback`/`.spokenAudio` session, Now
  Playing (skip = paragraph) and interruption/route-change pauses. It shares
  the route with `AudioPlayerService` through `readAloudCoordination`
  (`Views/MeetingDetail/MeetingDetailReadAloud.swift`): starting to read calls
  `player.yieldToOtherAudio()` (pause, keep position, release Lock Screen
  controls), playing a recording stops reading *without* deactivating the
  session under the player, and leaving a meeting or document stops what it
  owns. This is also why `NowPlayingController` removes only the command
  targets it added — `removeTarget(nil)` would detach the other owner.
