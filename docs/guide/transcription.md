# Transcription

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). The pipeline stages, diarization, on-device models, resuming and live transcription.

## Transcription pipeline (`Services/Transcription/TranscriptionService.swift`)

Each stage is a protocol seam (`Services/Pipeline/PipelineStages.swift`:
`AudioPreprocessing`, `VoiceActivityDetecting`, `LanguageDetecting`,
`Transcribing`, plus `Diarizing` in `TranscriptionTypes.swift`) so the engine per
stage is swappable without touching the orchestrator. `PipelineConfiguration`
(built from `AppSettings`) picks one engine per stage; all defaults except the
FluidAudio diarization preference are no-download engines. Unconsented neural
diarization falls back to the heuristic so a fresh install works offline.
`TranscriptionService` holds reusable engine/router instances; non-default
FluidAudio ASR managers and weights have per-chunk lifetimes. The concrete choices per
stage (enums in `Models/PipelineEngines.swift`; `TranscriptionEngine` in KurnCore) are:

| Stage              | `AppSettings.pipeline`    | Default preference                                                                                                                                                            | Alternative (model download)                                                                                                                                                                             |
| ------------------ | ------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Preprocessing      | `preprocessingEngine`     | `.standardDSP` (`AudioPreprocessor`)                                                                                                                                             | `.none` (passthrough — not FluidAudio, just skips cleanup)                                                                                                                                               |
| VAD                | `vadEngine`               | `.none` (`Pipeline/WholeClipVAD.swift`, the whole clip)                                                                                                                          | `.fluidAudio` (`Pipeline/FluidAudioVAD.swift`, Silero VAD)                                                                                                                                               |
| Language detection | `languageDetectionEngine` | `.byTranscriber` (no-op, defers to the transcriber)                                                                                                                              | `.fluidAudioLID` (`Pipeline/LanguageDetectors.swift`'s `FluidAudioLanguageDetector`, transcribes a 60s prefix with FluidAudio Parakeet and classifies it with `NLLanguageRecognizer`)                    |
| Diarization        | `diarizationEngine`       | **`.fluidAudio`** (`FluidAudioDiarizationRouter`; default `.pyannote` uses `FluidAudioDiarizer` / `OfflineDiarizerManager`) — the one stage whose default *does* need a download; see "Choosing the diarizer" below | `.heuristic` (`SpeakerDiarizer`, pitch/timbre clustering) or `.transcriptionProviderNative` (speaker turns from the `.whisperAPI` provider's own response, e.g. ElevenLabs Scribe) are the no-download alternatives. sherpa-onnx was removed (it trailed Pyannote on 7 of 8 files); a stored `sherpaOnnx` choice reads as the default and `RetiredModelFiles` deletes its downloads at launch |
| Transcription      | `transcriptionEngine`     | `.appleSpeech` (`OnDeviceTranscriber`, fixed device locale)                                                                                                                      | `.fluidAudioParakeet` (the stored engine ID for all six FluidAudio ASR choices; default Parakeet v3), `.whisperCpp` (`Pipeline/WhisperCppTranscriber.swift`, Whisper on device via whisper.cpp) or `.whisperAPI` (cloud, any provider whose `AIProvider.supportsTranscription` is true — OpenAI's `whisper-1`/`gpt-4o-transcribe`/`gpt-4o-mini-transcribe`, Groq, ElevenLabs Scribe, or a custom OpenAI-compatible endpoint) |
| Correction         | `correctionEnabled`       | `.none` (`NoOpTranscriptCorrector` — returns the input with no allocation or network work)                                                                                       | `.llm` (`Pipeline/LLMTranscriptCorrector.swift`, cloud LLM pass over the fused segments; off by default, see "LLM transcript correction" below), preceded by a topic/vocabulary critique, `Pipeline/TranscriptTopicAnalyzer.swift`)                                                          |

VAD options are `.none` and `.fluidAudio`. `.none` reports the whole clip, so no
audio is removed before transcription. The energy-threshold VAD was removed
because cutting on an energy threshold dropped quiet speech and gave no
consistent WER/DER gain on the AMI clips. Stored `energyThreshold` values decode
as `.none`. The heuristic `SpeakerDiarizer` keeps its own -40 dBFS silence-gap
segmentation (`SpeakerDiarizer.speechFrameRanges`).

**FluidAudio has a model axis, not new engine IDs.** The KurnCore catalogs
`FluidAudioASRModel`, `FluidAudioLiveModel`, `FluidAudioDiarizationModel`, and
`FluidAudioSegmentationBatchSize` are persisted by `AppSettings` as
`fluidAudioASRModel`, `fluidAudioLiveModel`, `fluidAudioDiarizationModel`, and
`fluidAudioSegmentationBatchSize` under the matching `settings.*` keys.
Missing/unknown selections default to `.parakeetV3`, `.automatic`, `.pyannote`,
and `.maximum` (32). Existing engine raw values and defaults are unchanged;
never migrate `.fluidAudioParakeet` to a model-specific engine string.

| ASR case | Runtime mapping | Language contract |
| --- | --- | --- |
| `.parakeetV3` (default) | Existing `FluidAudioTranscriber` / shared `FluidAudioModelStore`, `AsrModelVersion.v3` | 25 European languages + Auto |
| `.nemotronUnified` | `FluidAudioModelTranscriber` → `UnifiedAsrManager`, fp16 offline encoder | Same 25 + Auto; generic `pt`, no detected-language code returned in Auto |
| `.bark3`, `.bark3Clean`, `.phonon2` | `FluidAudioModelTranscriber` → versioned `AsrModels.loadLocal` / `AsrManager` | Explicit English only; Auto unsupported |
| `.nemotronTranscribeLite` | `FluidAudioModelTranscriber` → `NemotronTranscribeLiteModels` / manager, CPU + ANE | Explicit English only; Auto unsupported |

`FluidAudioRuntimePolicy` owns backend selection, language and installation
validation, and resource/error policy; `FluidAudioPipelineSelection` owns model
sets and checkpoint identity. Settings disables incompatible ASR choices and the
pipeline checks again before inference. An Auto recording is not an exception
for an English-only model. `TranscriptionLanguageSupport` uses the selected ASR
family, not the legacy engine name. The full language set is in
`docs/supported-languages.md`; `pt` does not imply validated Brazilian Portuguese
quality. Optional FluidAudio LID still uses Parakeet v3 independently of the
chosen batch/live model and requires the existing batch-v3 consent.

`TranscriptionService.transcribe` drives the stages in order:

1. **Preprocess** audio with the selected engine (`AudioPreprocessor` or a
   passthrough); on any failure it falls back to the original file so
   transcription never breaks. `AudioPreprocessor` runs **two passes**: the first
   renders the EQ'd signal into a `SpeechLevelMeter`
   (`Services/Pipeline/SpeechLevelMeter.swift`, O(1) memory) and the second applies
   the chain with the makeup gain that measurement implies. The chain used to lift
   every recording by a fixed +11 dB (a +8 dB makeup on top of the limiter's +3 dB
   pre-gain), which drives an already-healthy recording into near-constant limiting
   — and that distortion is the kind of artefact recent work finds *degrading*
   modern ASR rather than helping it. The gain decision itself
   (`SpeechLevel.makeupGainDB`) is pure and unit-tested: target speech at -20 dBFS
   RMS, never push the measured peak past -3 dBFS, clamp to 0…18 dB, never
   attenuate. Because the level is measured *before* the dynamics stage pulls peaks
   down, the peak bound is conservative by design — it errs quiet, and the limiter
   (now pre-gain 0, safety only) catches the rest.
2. **Detect language** (only surfaced as a phase when a real detector runs; the
   default no-op detector defers to the transcription engine).
3. **Detect speech** (VAD) — drives both silence-gating of the transcription
   input and the heuristic diarizer's segmentation.
4. **Transcribe + diarize** — concurrent (`async let`) for Whisper, since cloud
   transcription keeps almost nothing on-device; sequential for on-device
   engines, because running a large ASR model alongside the diarizer over a
   long recording can push peak memory past the jetsam limit. Diarization reads
   its own cleaned copy (`DiarizationPreprocessor`, minimal DSP preserving
   natural timbre) rather than the ASR-tuned one, unless
   `diarizationPreprocessingEnabled` is off. That cleanup intentionally remains
   limited to the fast high-pass, stationary spectral subtraction and peak
   normalization stages, so cleanup does not block speaker separation.
   See "Diarization accuracy" below for how the `.fluidAudio` engine's speaker
   count is controlled and repaired.
5. **Fuse** transcript spans with speaker turns into `[TranscriptSegment]`
   via the pure, unit-tested `Pipeline/TranscriptFusion.swift`. A span is
   attributed to the speaker holding the most of its *duration* (not the
   speaker whose turn contains its midpoint — a sub-second turn under the
   midpoint would otherwise take the whole utterance), then consecutive
   same-speaker spans are merged, capped at 30s. Group bounds are the earliest
   start and latest end, not the first and last word's times: providers can
   return slightly reordered word timings, and text must keep its original
   order. Malformed individual spans stay visible to the integrity gate rather
   than being hidden by merging. Same-speaker pauses of at least 1.5s start a
   new block. At the duration cap, fusion looks back for a sentence ending
   (including non-Latin punctuation and closing quotes), then a pause of at
   least 0.5s, in the latter half of the block; with no natural boundary it
   breaks at the span boundary. Speaker changes always take precedence.
   `splitCoarseSpan` distributes a long span's words across turns proportionally
   when it crosses a handover; with word timestamps now available (below) it is
   the fallback, not the normal path.
6. **Glossary** — the misheard forms the person registered are replaced by the right
   spelling ("Glossary" below), then the next step sees the result.
7. **Correct** (opt-in) — an LLM pass over the already-fused, speaker-attributed
   segments, fixing spelling, punctuation and homophones. Skipped entirely when
   `effectiveCorrection == .none`, which is the default.
8. **Validate** with `TranscriptIntegrityGate` before returning anything to the
   save path. `diagnose` preserves the existing failure codes and 30s bounds
   slack, adding a closed-vocabulary detail and segment index to local logs —
   never text, speaker identity or timestamps. Rejected output cannot replace
   an existing transcript.

### Glossary

The person's own list of names, acronyms and products (Settings → Transcription →
Glossary), for words the ASR gets wrong every time, which nothing inferred from the
meeting can repair.

- **The rule is deterministic.** KurnCore's `TranscriptGlossary` replaces only the
  misheard forms someone registered, as whole words, ignoring case but not accents,
  longest match first, in one pass whose output is not read again. Scripts written
  without spaces match at any position. A term with no forms replaces nothing. A form
  that is already another entry's is refused when saving (`conflict(adding:)`), so the
  result never depends on list order.
- **It runs inside `correctIfRequested`,** so "retry correction" applies it too: before
  the LLM pass, which also receives the terms at the head of its vocabulary
  (`CorrectionVocabulary.maxGlossaryTerms`, an allowance of their own), and again after
  it, because that pass may respell a word and the list has the last say. Only `.text`
  changes. It has no report entry: it cannot fail or degrade.
- **A run uses the list as it was at the start** (`PipelineConfiguration.glossary`).
  Older transcripts change only when transcribed again, when their correction is retried, or
  when the person corrects the meeting while adding an entry.
- **Adding from the transcript.** Touch and hold a line → Add to Glossary opens
  `GlossaryShortcutView`: the words of the line to tap (`GlossaryWords`; a stretch never
  crosses punctuation, because a form is matched as written), the right spelling, and the
  known names that resemble what was heard (`GlossarySuggestions`, over the glossary and the
  named speakers of every meeting). A spelling already listed gets the form added to its entry
  (`TranscriptGlossary.entry(correcting:to:)`).
- **"Also correct this meeting"** (on by default, in that sheet) is the one way an entry
  reaches a saved transcript without a new run: `TranscriptionCoordinator.applyGlossary(_:to:)`
  replaces that entry's forms in the meeting's transcripts and indexes its search passages
  again. Summaries and Knowledge are left alone, since redoing them can cost a cloud request.
- **It is not applied to the live preview,** and no engine receives it as a decoding
  hint yet (`docs/roadmap.md`, F2).
- **Storage** is one JSON file (`GlossaryFile`, `Application Support/Glossary/`), not a
  `@Model`, so it needs no migration. `GlossaryStore` (Settings/) shows a change only once
  it is on disk and never saves over a file it could not read. "Delete All Data" removes
  it and the device-backup choice covers it. Terms are never logged.

### Reading mode

The Transcript tab can show a transcript as paragraphs without hesitations
(`AppSettings.transcriptReadingMode`, off by default). KurnCore's `TranscriptReading`
does it with fixed rules, no model and no network:

- **It only changes what is shown.** The stored segments, and everything made from them
  (summaries, Ask, Knowledge, search, exports), keep the words as they were transcribed.
- **Paragraphs are `TranscriptSegment`s** with the id and start of their first line, so the
  rows, the playhead, the markers and the speaker filter need nothing of their own. One
  ends with its speaker, at a silence of 2 s, or at the end of a sentence past 500
  characters (1,000 in any case, for engines that write no punctuation).
- **The word lists are per language and short** (`ReadingWords`: six languages and Chinese).
  The language is read from the text (`ExportLanguage.code`, with the meeting's as the
  fallback), because "um" hesitates in English and counts in Portuguese. In any other
  language the lines are only joined. A word doubled on purpose stays: "não, não", numbers,
  "nous nous", and any hesitation that is a whole turn or a question ("Hm?").
- **Add to Glossary is offered only on the lines as transcribed**, where the form was heard.
- `TranscriptReader` keeps the result per recording, so redrawing the tab does not read the
  text again.

### LLM transcript correction

The only pipeline stage that runs *after* fusion, and the only one that can be
enabled without a model download but still needs the network. It is off by
default because it makes paid cloud LLM calls on every transcription.

`TranscriptCorrecting` (`Pipeline/PipelineStages.swift`) states the contract
every conformer must honor, and the contract is the feature: **never throw,
always return `segments.count` segments in the same order, and only ever touch
`.text`.** A correction stage that could drop, merge or reorder segments would
invalidate every timestamp, speaker attribution and `[mm:ss]` citation
downstream of it, so those properties are not left to the prompt.

Since H5 PR 11 it returns a `TranscriptCorrectionResult` rather than a bare
array: the segments plus a `PipelineStageOutcome`/`PipelineStageReason`, because
"no provider", "nothing eligible" and "ran clean" used to be the same value
(the input, unchanged) and therefore indistinguishable in the stored
transcript.

- **Enablement is a pair**, like `effectiveDiarization`: `effectiveCorrection`
  returns `.llm` only when `correction == .llm` *and* `correctionConsented`. The
  gate differs though — here it means "is this usable right now" (the correction
  provider has a key in the Keychain), not "has the user agreed to a download".
  This stage has no local model.
- **A critic reads the transcript first.** Before any batch,
  `TranscriptTopicAnalyzer` makes one LLM call acting as a critic: it reads a
  sample of the ASR result (KurnCore's `TopicAnalysisExcerpt` — whole segments
  from the start, middle and end, ≤ 8,000 characters, so cost does not scale
  with length), infers the topic and domain, and criticizes the vocabulary
  against them — domain `key_terms` spelled correctly, and
  `likely_mishearings` (`heard` → `intended`) for words that make no sense for
  the subject. KurnCore's `MeetingTopicProfile` bounds the reply (over-long
  strings dropped, not cut; lists deduplicated and capped) and **grounds** it:
  a finding whose `heard` form does not occur in the transcript is discarded
  as invented. This replaced a frequency-list-only corrector that did not move
  WER measurably: the frequency list (below) can only fix a term the ASR got
  right *somewhere*, while the critique can name one it got wrong every time.
  A failed critique still corrects with the meeting's own vocabulary and
  reports the stage `.degraded` / `.topicAnalysisFailed`; failing batches
  outrank it.
- **Which segments are sent combines confidence and the critique.**
  `isEligible` skips empty text, and marks a segment when it carries no
  confidence signal at all (Apple Speech and FluidAudio Parakeet expose no
  per-token probability, so "can't rule it out") or a Whisper confidence below
  `lowConfidenceThreshold` (0.85); outright hallucinations were already dropped
  by `TranscriptQualityFilter` before fusion. `candidates(in:flaggedBy:)`
  (`LLMTranscriptCorrector+Context.swift`) adds any confident segment
  containing a flagged form — a confident decode of the wrong word is what
  confidence alone cannot catch. Each segment is sent with its rounded
  confidence and ≤ 160 characters of the neighbouring segments' text
  (`before`/`after`, read-only), so a word is judged in the conversation it was
  said in.
- **Batching** greedy-packs segments
  bounded by both `maxBatchChars` (6,000) and `maxSegmentsPerBatch` (40), never
  splitting a segment.
- **Vocabulary.** After the glossary's terms, `MeetingVocabularyExtractor` (`Pipeline/`) collects the
  meeting's *own* recurring proper nouns, acronyms and terms with digits
  (`minOccurrences = 2`); `CorrectionVocabulary.merge` puts them ahead of the
  critic's inferred terms. The list is sent once per request and not counted
  against `maxBatchChars`; the critic's profile rides along as a `topic` object
  with `topicGuidance` appended to the prompt, which tells the model the
  findings are a reviewer's hypotheses to apply only where a segment sounds
  like them.
- **Faithfulness is enforced in code, not left to the prompt.** On top of the
  magnitude guardrail and id-based application below, KurnCore's
  `CorrectionFaithfulness` accepts a correction only if every word it
  introduces is a respelling of a word the ASR wrote (normalized edit distance
  ≤ 0.45, near-exact for words of ≤ 3 letters), of two adjacent words joined
  ("cuber netes" → "Kubernetes"), part of a word split apart, or one of the
  grounded terms. "by Friday" appended to a sentence is rejected even when the
  guardrail's 35% budget would allow it. Measured on 2026-11-05
  (`docs/pipeline-evaluation.md`) on Nemotron Unified, where no confidence
  means every segment is sent: no measurable gain over the corrector it
  replaced (English still +0.54pp worse than no correction, Portuguese
  −0.38pp), so make no accuracy claim for the stage.
- **`TranscriptCorrectionGuardrail`** bounds how far a proposed correction may
  drift before it is rejected: `maxWordChangeRatio` 0.35, `maxLengthRatio` 1.5,
  `minLengthRatio` 0.6 — a plausible spelling fix, not a paraphrase, invention,
  or emptied segment. It deliberately does **not** reuse
  `KurnEvaluation`'s `WordErrorRate`/`TextNormalizer`: that module is
  test-target-only, and `TextNormalizer` must never touch stored or displayed
  transcript text. The guardrail works on raw, unnormalized strings and only
  needs to bound the *magnitude* of a change, not produce a comparable metric.
- **Application is by id lookup.** `apply(corrections:to:faithfulTo:)` walks
  the original array and replaces `.text` only where the id matches and the
  guardrail (and, as `correct` always asks, the faithfulness check) accepts. A missing id, a rejected correction, or an id matching no segment all
  leave the original untouched — which is what makes the "can't drop, merge or
  reorder" guarantee structural rather than a prompt instruction.
- **It fails open at every level.** `parseCorrections` reuses `ModelJSON`'s
  tolerant fence/prose stripping (the same parser the auto-tagger uses);
  any JSON failure yields an empty map, so that whole batch silently leaves its
  segments unchanged rather than failing the transcription.

### Word timestamps

Three engines report per-word timings and used to discard them; all four now
feed `TimedWordSpanBuilder` (KurnCore's `TranscriptionTypes.swift`), which
FluidAudio already used. This is what lets `TranscriptFusion` place a speaker
handover *inside* a sentence instead of estimating the split from turn
durations (`splitCoarseSpan`, now the fallback).

| Engine       | Where the timings come from                                                                                                                                                |
| ------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Apple Speech | `audioTimeRange` per `AttributedString` run, which the `.timeIndexedProgressiveTranscription` preset attaches. `String(result.text.characters)` used to flatten it away    |
| whisper.cpp  | `params.token_timestamps`, then `whisper_full_get_token_data`'s `t0`/`t1`; SentencePiece pieces are aggregated into words (a piece beginning with a space opens a new one) |
| Cloud        | `timestamp_granularities[]` = `segment` + `word`, returned as a **flat top-level array** that `OpenAIProvider` regroups under the segment each word's midpoint falls in    |

FluidAudio TDT and Unified use their native token timings. Transcribe Lite
reports only word starts; `FluidAudioWordTiming` estimates each end from the
next start but caps it at 1.5s (40ms for a backward-start fallback), always within
the chunk. A pause or trailing silence must not become part of one word and
steal its speaker attribution. The end estimates are not exact word alignments.

Two rules hold across all of them. **Missing timings are never an error** —
each engine falls back to exactly the span it produced before. And Apple's
timings are checked against the result's own range before being trusted:
timings on a different timeline would read as a correct transcript with every
word near zero, which nothing downstream could detect.

`timestamp_granularities[]` is an OpenAI extension a compatible endpoint need
not implement, so a `400`/`422` retries the upload once without it — losing word
timings to an old endpoint is acceptable, losing the transcription is not.

**A model that only speaks plain `json` reports no timings at all, not
degraded ones.** `gpt-4o-transcribe`/`gpt-4o-mini-transcribe` don't support
`timestamp_granularities[]`, so `OpenAIProvider` used to return one
zero-length (`start: 0, end: 0`) span per chunk — every word of up to ten
minutes sitting on one instant, which `TranscriptFusion` then handed in its
entirety to whoever held the floor at that instant (measured as 100% fused DER
on AMI). `WhisperTranscriber.spreadingUntimedSpans` detects an
all-zero-duration result (`hasOnlyUntimedSpans`) and gives it the chunk's own
duration, split evenly across its spans in order, before fusion ever sees it —
still an estimate, like any engine without real word timings, but an
attribution rather than none. Text is never touched.

Zero-duration word timings are retained when the provider actually supplied a
finite, nonnegative instant; they still carry real text. Invalid sentinel tokens
and words entirely outside the supplied range do not become invented timings.
Cloud word indices are assigned to at most one segment, including shared or
overlapping segment boundaries, so expansion cannot duplicate the same word.

### Where chunks are cut

Before the shared chunk runner adds an offset or saves a checkpoint,
`ChunkTimestampNormalization` validates spans and native speaker turns against
that chunk's ownership duration. It repairs only bounded drift (at most 1s
before zero, a 0.1s inversion, or trailing padding within the existing integrity
gate's 30s slack); gross outliers and non-finite times fail explicitly through
the existing localized integrity error. Text, order, confidence and speaker
labels are preserved. Exported chunks use their planned lengths, not accumulated
AAC padding; unmodified chunks carry measured duration. Resumed checkpoint spans
are revalidated without another upload or a schema change when usable; an
unusable checkpoint is declined with a logged reason and the run starts fresh,
rather than failing on the same cached data on every retry. These policies run
in KurnCore tests without audio models or the network.

`ChunkBoundary` (bottom of `Services/Transcription/AudioChunker.swift`) moves each nominal
boundary to the nearest silence within 30 s, subject to a minimum chunk length,
and leaves it alone when there is none. A fixed grid cut wherever 5 or 10
minutes landed — mid-word far more often than not, and a boundary is also a
decoder restart, which is the condition Whisper invents text over.

The candidates come from `TranscriptionService`, because only it knows which
timeline the engine will see: **not** the original one when VAD compaction ran,
in which case the safe cuts are the gaps the compactor itself wrote
(`CompactionResult.map`), not the original speech regions. The chooser is pure
and must stay deterministic — a resumed transcription reuses its checkpoint only
when the chunk plan comes out identical, so a boundary that wandered between
runs would silently discard every completed chunk.

Remapping compacted-timeline spans back to the original timeline
(`TranscriptionService`) must remap the provider's own `speakerTurns` with
them, not just the text spans — rebuilding the transcript from spans alone
silently dropped `speakerTurns`, so `.transcriptionProviderNative` fell back to
one synthetic speaker for the whole meeting whenever VAD compaction ran
(measured on AMI with ElevenLabs: 64% raw DER instead of ~18%). The same
per-chunk loss applied across `ChunkedTranscriptionRunner`'s chunk boundaries
until it started accumulating `speakerTurns` alongside spans (offset per
chunk, kept out of the durable `Progress` checkpoint on purpose — a resumed
run then only carries native diarization for the chunks it actually
re-transcribes, which is a lesser degradation than losing every chunk's turns
outright).

### Choosing the diarizer

The default is `.fluidAudio`, and it is the only stage default that needs a
download. `.heuristic` — three scalars and one greedy nearest-centroid pass, one
speaker per VAD region — was what every user got who never opened Settings.

The selection is a **pair**: `PipelineConfiguration.effectiveDiarization`
reads `diarization` together with the selected model's `diarizationConsented`
and steps back to `.heuristic` until consent exists, with
`diarizationFellBack` saying that it did. Runtime loading is local-only; a
consent flag is not proof that the weights are still present or healthy.
Missing/corrupt diarization models produce visible model-preparation degradation
and a user download/repair action, not an automatic fetch.

That report is the other half. A user who never opens Settings never consents,
so without it "the default is now neural" would describe a setting rather than a
behaviour — which is why the transcript's diarization warning banner
(`MeetingDetailView`) carries the download action, and why
`ModelDownloadController` moved from `SettingsView` to `KurnApp`.

Within `.fluidAudio`, `FluidAudioDiarizationRouter` dispatches `.pyannote`
(the default) to the existing `FluidAudioDiarizer`, and `.nemotron3` to
`FluidAudioNemotronDiarizer`. Nemotron uses `Nemotron3Config.fast32`, supports
at most eight speakers, and has no exact-count constraint or compatible
speaker voiceprints. Its probabilities are accumulated by KurnCore's
`NemotronDiarizationTimeline` into bounded source-timeline turns. Do not infer
that its "fast32" profile is an iPhone speed benchmark.

Nemotron reads through `VADAudioChunkReader`, keeping decoded audio to one model
chunk plus the 4096-frame render buffer and the engine's converter buffers.
One continuous mono render at the model's sample rate preserves resampling state
and sample order across chunks; cancellation and the processing budget are checked
per chunk. Timeline/model state is separate from this decoded-audio bound.

Pyannote alone honors `fluidAudioSpeakerCount` as before. Its segmentation batch
size is user-selectable as 4/8/16/32 via `fluidAudioSegmentationBatchSize`;
32 remains the persisted default and 8 is the recommended memory-reduction
choice. `FluidAudioPyannoteConfiguration` applies this without changing the
existing exact-count/refinement semantics. This is a memory-control setting,
not measured evidence of improved throughput or diarization accuracy.

### Diarization accuracy

The Pyannote (`.fluidAudio` + `.pyannote`) diarizer's weak point is the speaker count, not the
segment boundaries — its VBx clustering step routinely drives every mixture
weight but one to ~1e-20 on far-field/single-mic audio, so the whole meeting
comes back as one speaker. Four things address that, all outside FluidAudio:

- **`AppSettings.pipeline.fluidAudioSpeakerCount`** pins an exact count
  (`clustering.numSpeakers`), which makes the library re-cluster the raw
  embeddings with KMeans. It deliberately does *not* set `minSpeakers`: FluidAudio
  decides whether to apply a constraint by comparing the bounds against the
  *pre-clustering* estimate (tens, on any real meeting), so a floor is always
  already satisfied and never engages. Only an upper bound trips.
- **`Pipeline/SpeakerClusterRefiner.swift`** is the automatic rescue used when
  the count is left on Auto. `OfflineDiarizerConfig.exposeChunkEmbeddings` hands
  back the per-window speaker embeddings VBx clustered, so a collapse can be
  undone with no CoreML re-run: re-cluster them (average-linkage AHC, speaker
  count chosen by silhouette), keep the diarizer's own segment boundaries, and
  re-attribute them by overlap-weighted vote. A split is only accepted when the
  cluster centroids are at least `minSpeakerSeparation` apart — the same
  same-speaker calibration FluidAudio's own agglomerative step uses — so a
  genuinely single-speaker recording is left alone.
- **`Pipeline/SpeakerTurnSmoothing.swift`** runs on every Pyannote result:
  merge same-speaker turns across short gaps, absorb sub-second turns into
  their neighbours (the mid-sentence flip), drop speakers with negligible total
  speech. It never returns an empty result for a non-empty input.
- **`FluidAudioDiarizer.processTimeout(forAudioDuration:)`** scales the
  processing budget to the recording. A flat timeout falls back to a single
  whole-clip turn, which reads as "diarization is inaccurate" rather than as
  the timeout it is.

### Speaker identity

`"Speaker 2"` identifies nobody: the diarizer hands those labels out in order of
first appearance, freshly on every run, so a re-transcription routinely renames
the same voice. `Speaker` rows carry a name the user typed, and keying them on
the label was wrong in both available directions — deleting a row whose label
stopped appearing threw the name away, and keeping it under the old label would
hand that name to whoever the diarizer now calls Speaker 2.

So identity is the voice. `FluidAudioDiarizer` returns a `DiarizationOutcome`
(turns **plus** `voiceprints`) rather than turns alone; `SpeakerVoiceprints`
averages the model's per-window embeddings into one L2-normalized vector per
speaker, computed *after* smoothing and any collapse rescue so it describes the
speaker as finally reported. `Speaker.voiceprintData` persists it through
`VectorData`, in the store, never in a sidecar file.

`TranscriptionCoordinator.syncSpeakers` then reconciles as a total assignment
rather than a diff, **one recording at a time, in `recordedAt` order**: labels
are produced per *recording* (the diarizer numbers them independently on every
run) while `Speaker` is per *meeting*, so a recording's own labels are matched,
via `SpeakerIdentityMatcher`, only against whichever stored rows an earlier
recording in the same sync pass hasn't already claimed. Within one recording's
pass, matching is total — every candidate row against every one of that
recording's labels (the common case is the label set staying the same while
the assignment permutes — matching only what appeared or disappeared misses
exactly that) — voice wins; when there is no compatible voice match, the existing
reconciliation can fall back to this recording's unclaimed labels. A numbered
label is not evidence of voice identity. A row already placed by an earlier
recording can still be *reconfirmed* by a later one's
matching voice rather than relabelled or duplicated. `Recording.speakerVoiceprints`
is what makes this possible: each recording persists its own diarization run's
voiceprints, not just the one that just finished, so a second recording's
"Speaker 1" is judged on its own voice instead of being merged, by label
string alone, into whatever "Speaker 1" a different recording already
produced. Two recordings' independently-numbered same label — or a canonical
label a collision would otherwise create — never collide, since an unmatched
label is assigned the next free `"Speaker N"` rather than overwriting a
row another recording already claimed. The whole mapping across every
recording is applied at once so a swap has no colliding intermediate state.
The same-voice threshold is `SpeakerClusterRefiner.minSpeakerSeparation`,
inherited rather than invented.

Where no compatible voiceprint exists — including Nemotron 3 diarization,
the heuristic engine, or older transcripts — identity cannot be recovered from
a numbered label. **Review speaker names after reprocessing or changing models:**
the legacy label-only fallback may retain a name without confirming the voice.
Nemotron returns turns without voiceprints, so it cannot perform Pyannote-compatible
voice matching or produce cross-meeting voice-match suggestions. Labels already
claimed in a sync pass are never handed to another recording's same-numbered
speaker. `MeetingDetailTabs` filters chips and the speaker list to labels present
in the transcript; typed names are not evidence of a compatible voice embedding.

**Across meetings, identity is suggested, never applied.**
`TranscriptionCoordinator+CrossMeetingSpeakerMatch` asks "have we heard this
voice before, under a name, elsewhere" exactly once per row: when `syncSpeakers`
creates a brand-new `Speaker` from nothing, it compares that row's voiceprint
with every *other* meeting's named, voiceprinted rows through
`SpeakerIdentityMatcher.closestMatch(to:among:)` — a nearest-candidate search
with no label-uniqueness assumption, since `"Speaker 1"` names countless people
store-wide. A hit is staged on `pendingCrossMeetingMatches` and presented by
`CrossMeetingSpeakerMatchView` for the user to confirm or dismiss, the same
"suggest, never apply silently" shape as `AutoTagConfirmView`. It is
self-limiting: later re-syncs find the row through intra-meeting voice
matching and never reach the creation step again, so a dismissal is final
rather than a repeated nag. Only names the user already typed somewhere are
candidates; calendar attendees as candidate names are an open roadmap item.

### Whisper hallucination filtering

Whisper's failure mode is not a wrong word, it is a fluent invention over
silence, music or noise — often the same sentence looped — with nothing in the
text to distinguish it from a real one. The decoder does report its doubt, so
both Whisper engines run their spans through
`Pipeline/TranscriptQualityFilter.swift` before returning:

- **silence** — `no_speech_prob > 0.6` **and** `avg_logprob < -1.0`. The
  conjunction is Whisper's own rule and matters in both directions: a confident
  decode overrides a high no-speech probability, and a low log-probability alone
  must not drop a quiet talker.
- **compression** — `compression_ratio > 2.4`. Cloud only; the field arrives in
  `verbose_json` (`WhisperVerboseResponse`, which modelled only start/end/text
  before) and whisper.cpp has no equivalent.
- **repetition** — found in the text instead, which is why the detector exists.
  It is deliberately blind to *what* repeats (a phrase blocklist would need
  maintaining in seven languages and still miss the next one): it looks for one
  cycle of tokens covering most of the segment. The coverage floor is what keeps
  a stutter inside a good sentence from taking the sentence with it, and scripts
  written without spaces fall back to per-character units.

Surviving spans are stamped with the confidence their log-probability implies
(`exp(avgLogProb)`), which is what finally fills `TranscribedSpan.confidence`. A
surviving segment carrying word timings is emitted **one span per word** rather
than one per segment (`TranscriptQualityFilter.ScoredSpan.words`); the words ride
with their segment through the filter rather than being judged separately,
because the quality signals are per segment and a hallucinated sentence's words
are exactly as invented as the sentence.
whisper.cpp's own temperature-fallback thresholds (`logprob_thold`,
`no_speech_thold`, `entropy_thold`) are set from the same constants, so its retry
and this post-filter judge a segment by one set of numbers.

VBx's warm-start priors are left at FluidAudio's community-1 defaults. Raising
them to fight the collapse (an earlier attempt) just trades it for the opposite
failure, since a diffuse prior makes VBx keep the agglomerative init's cluster
count.

Every stage call is preceded by `ResourceGuard.requireTranscriptionHeadroom()`
(`Infrastructure/ResourceGuard.swift`, 750MB disk floor), which throws
`AppError.resourceUnavailable` rather than let the pipeline run out of disk
mid-transcription; `TempFileCleaner.cleanupOrphanedTempFiles()` runs at the
start of every `transcribe` call to sweep temp files (`kurn_clean_`,
`kurn_vad_`, `kurn_diar_`, `kurn_chunk_`, `kurn_compact_`, `kurn_enh_`, `kurn_capture_` prefixes,
plus stale
Whisper upload spool files) older than an hour that earlier interrupted runs left
behind; the same cleaner backs the manual "Free up space" action in Settings.

Pipeline audio copies (`kurn_vad_`, `kurn_clean_`, `kurn_diar_`, `kurn_enh_`)
use `RecordingProtection.applyAndVerify` immediately after creation and fail closed
if protection cannot be applied. `kurn_chunk_` retains its in-flight class for locked background uploads.

Progress is reported via a `@Sendable` `PhaseHandler` (`TranscriptionPhase`); the
receiver must hop to the main actor itself.

### On-device Whisper (whisper.cpp)

`.whisperCpp` is Whisper's accuracy and language coverage with nothing leaving
the device. It is the one engine whose dependency is a **binary**: the app links
whisper.cpp's official prebuilt XCFramework through the local
`Packages/WhisperCpp` package (`.binaryTarget(url:checksum:)`, so nothing large
lands in git). Bumping the version means bumping the URL *and* the checksum
(`swift package compute-checksum` on the release zip). Everything that touches
the library is guarded by `#if canImport(whisper)` with a throwing `#else` stub —
the same pattern the FluidAudio files use, and required because `KurnTests`
doesn't link the package.

Three things are deliberately *not* parallel to the FluidAudio stack:

- **Its own downloader.** GGML weights come straight from HuggingFace
  (`Services/ModelDownload/WhisperCppModelDownloader.swift`), because whisper.cpp ships no
  downloader of its own. It is the app's only
  direct model download, delegating fetch → verify → atomic install to
  the shared `ModelFileDownloader`. The files land in
  `Application Support/WhisperCpp/Models/<variant>/`, excluded from iCloud
  backup, and `ModelStore.ModelGroup.whisperCpp.root` points there rather than at
  FluidAudio's cache — the snapshot-diff folder discovery is skipped for this
  group since the app names the folders itself.
- **A variant axis.** `WhisperCppModel` (`Models/WhisperCppModel.swift`) offers
  base/small/large-v3-turbo, all q5-quantized, defaulting to `.small`. Because
  the model set has to say *which* file to fetch, `ModelSet` gained a payload
  (`.whisperCppASR(WhisperCppModel)`) and `TranscriptionEngine.requiredModelSet`
  is a function rather than a property. Switching variants re-runs the consent +
  download flow, and the variant is folded into the transcription checkpoint's
  `providerID` so a resume can't splice two models' output together.

  The variant axis forces two departures from the FluidAudio consent UI, both in
  `ModelDownloadController`. First, selecting the engine can't use the plain
  yes/no consent dialog: the size picker only renders once whisper.cpp *is* the
  selected engine, i.e. after the download it would otherwise have picked for
  the user. `showingWhisperCppModelChoice` breaks that circle with a
  `confirmationDialog` listing every variant and its size, so choosing a size
  and consenting are one step. (`showingWhisperCppConsent` remains for the size
  picker's own path, where the variant is already chosen.) Second, the download
  gate keys on the file being present, not on `whisperCppModelsConsented` —
  each variant is a separate file and Storage deletes them individually, which a
  single consent flag can't express. That individual deletion is why Storage
  lists one row per installed variant
  (`ModelStore.ModelGroup.listsFoldersSeparately`, the only group that does), and
  why `deleteModel` clears consent and reverts the engine only when the *last*
  variant is gone, re-pointing `whisperCppModel` at a surviving one otherwise.
- **Chunked, not single-pass.** `whisper_full` takes the whole clip as one
  `[Float]`, so the transcriber reuses `AudioChunker` +
  `ChunkedTranscriptionRunner` at 5-minute chunks (the cloud engine uses 10).
  That caps resident samples at ~19 MB instead of ~460 MB for a two-hour meeting,
  and brings resumable checkpoints and per-chunk cancellation with it. Audio is
  decoded to whisper's required 16 kHz mono float by the existing
  `VADAudioLoader.monoSamples`. `whisper_full` blocks, so the context lives on a
  private serial `DispatchQueue` and never occupies a cooperative thread.

`AudioChunker` **slices, it does not re-encode**: the export runs with
`AVAssetExportPresetPassthrough`, so a chunk inherits the source's format —
16 kHz mono, since `AudioPreprocessor` has already rendered it there. The fixed
`AVAssetExportPresetAppleM4A` it used to use carries the preset's own sample rate
and bit rate, unrelated to the source, so it re-encoded that cleaned audio *up*,
inflating every cloud upload and temp file and spending a lossy generation for
detail nothing downstream reads back. `preferredPreset` asks
`AVAssetExportSession.determineCompatibility` rather than assuming, and keeps the
old preset as the fallback. Two consequences to preserve: a passthrough export
cuts on compressed-frame boundaries, so `Chunk.offset` stays the *requested*
start (a running sum of measured durations folds that slop in once per chunk and
drifts forward), and `AudioChunkerTests` asserts the chunks keep the source's
format and size — the older assertions only covered counts and offsets, which is
why the inflation went unnoticed.

Like the FluidAudio engines it can't run from the background (Metal is
unavailable there), so `TranscriptionScheduler.pipelineUsesCoreML` covers it too.

### FluidAudio on-device models and download consent

FluidAudio is pinned to 0.18.8. 0.18.2 made Pyannote's turns overlap by default (`exclusiveSegments` false); `FluidAudioPyannoteConfiguration` pins it back to true, so fusion keeps receiving one speaker per instant. Its `Diarizer`, `NemoTextProcessing` and `TTS`
traits are selected explicitly on the Xcode package reference, matching the
upstream defaults. Without explicit selection Xcode can compile 0.18 without
its diarization API, leaving `OfflineDiarizerManager` and related types missing.
The shared SPM cache restores only exact manifest/lockfile keys: Xcode validates
selected traits against a restored checkout before updating it, so falling back
to a 0.17 checkout makes a 0.18 trait selection fail before dependency resolution.
The selected `TTS` trait is not an implementation of the new model choices as
TTS, Canary translation, or voice cloning; this integration is transcription
and diarization only.

**Downloaded models are pinned.** FluidAudio checks a file's size, not its content, so every model it downloads goes
through `PinnedModel` (`Services/ModelDownload/`): a fixed revision, then the SHA-256 of every file before anything opens
it, then a local load, because the library's own "download and load" refetches a model that does not open and those files
would go unchecked. A wrong file removes its whole model. `PinnedModelCatalog.swift` is generated by
`Tools/pin_fluidaudio_models.py`; run it when a FluidAudio update changes the revision or the files (`PinnedModelTests`
fails then). Models already installed are not checked again. The multilingual live model is the odd one: the library takes
a folder with its `metadata.json` for complete, so an incomplete one loses that file first
(`removeIndexIfIncomplete`), and its encoder comes from another folder of the repository. Voice activity detection also
loads only the installed model: without it the pipeline uses the whole clip and downloads nothing.

**Runtime loading and downloading are separate boundaries.** ASR (including
legacy v3), Pyannote/Nemotron diarization, automatic live, and Unified live
load local files only. `FluidAudioASRModelRuntime`,
`FluidAudioDiarizationModelRuntime`, `FluidAudioAutomaticStreamingRuntime`, and
`FluidAudioModelAvailability` check the relevant artifacts rather than trusting
a consent flag or a folder's existence. The multilingual live model's encoder is `encoder_v2.mlmodelc`
since FluidAudio 0.18.7 (`encoder.mlmodelc` only in older caches; either counts): on every FluidAudio
bump, compare these hand-listed files with what its downloader fetches. Compiled-model contents and partial
artifacts are checked; Pyannote additionally validates its cached revision and
PLDA parameters locally (`PyannoteDiarizationCache`, `PyannotePLDAParameters`).
Missing/corrupt weights require a user download/repair, not a framework
`downloadAndLoad` recovery call. A missing new ASR variant surfaces the existing
ASR-model-required UI/error, not a cellular-network error. The legacy Silero
VAD framework loader is the exception: it remains gated by runtime network
policy because it can still download.

`ModelDownloadConsent.download` is the explicit network boundary. It validates
`LargeTransferPolicy` **on every explicit call, even if a cache appears installed**:
upstream download/recovery may access the network. Runtime preflight excludes
local-only model sets from download-network checks, retaining `.vad`; it must
not block installed local inference merely because the device is on cellular.
`ResourceGuard.requireModelDownloadHeadroom()` (2.5GB disk floor) and the model
loading resource reservation also gate downloads. Whisper sets remain
handled outside the FluidAudio import branch.

Every consent dialog names its own set's size (`ModelSet.approximateBytes`, measured from the
repositories' file listings), and a download asks for `ModelSet.requiredFreeBytes` of free space (twice the
size plus 300 MB, never above the 2.5 GB floor).
That is asked **once, before anything is fetched**: the download uses the space, so a check after it
would report an installed model as a failure and never apply its consent. Loading an installed model
downloads nothing and asks only for the pipeline's `requireTranscriptionHeadroom()`.

The model-to-consent mapping is explicit (`Models/FluidAudioModels+ModelSet.swift`,
`PipelineSettings+Selection.swift`):

| Choice | `ModelSet` | Persisted consent |
| --- | --- | --- |
| Parakeet v3 ASR / independent FluidAudio LID | `.onDeviceASR` | Existing `fluidAudioBatchASRModelsConsented` |
| Non-default ASR variant | `.fluidAudioASR(model)` | Its raw value in `fluidAudioASRModelConsents` |
| Pyannote | `.diarization` | Existing `fluidAudioDiarizationModelsConsented` |
| Nemotron 3 diarization | `.fluidAudioDiarization(.nemotron3)` | `fluidAudioNemotronModelsConsented` |
| Automatic live | `.liveTranscriptionASR` | Existing `fluidAudioASRModelsConsented` |
| Unified live | `.fluidAudioUnifiedStreaming` | `fluidAudioUnifiedStreamingConsented` |

`ModelDownloadController+FluidAudioSelection` stages a pending selection and
applies it only once installation succeeds (or when the required variant is
already installed). New variants may be selected from a valid existing cache
without a transfer; legacy default choices still require their legacy consent.
Cancel/failure does not silently switch engines, and ASR language compatibility
is rechecked before applying a pending choice. Settings exposes an explicit
missing-model download button even when the selected case has not changed.
Batch Unified and live Unified have separate consent/installation checks: a
shared folder does not mean the other encoder has been installed or consented.

`Services/FluidAudio/FluidAudioModelStore.swift` (`actor`, `.shared`) still caches **only
Parakeet v3** so `FluidAudioTranscriber` and `FluidAudioLanguageDetector` share
one loaded manager. `AppSettings.pipeline.usesFluidAudioModel` prewarms it in the
foreground only for v3 ASR or LID with batch-v3 consent. Other ASR managers and
weights are loaded locally and released per chunk; do not add them to this
process-wide cache and defeat the long-recording memory bound. The v3 decoding
path otherwise stays unchanged.

`Services/ModelDownload/ModelStore.swift` is the distinct on-disk manager under
`Application Support/FluidAudio/Models`. Storage shows one grouped row per
variant, not one per weight component. Non-default ASR folders are listed
separately in `.fluidAudioASR`; Nemotron diarization uses
`.nemotronDiarization`. Unified's offline and fp16 streaming encoders share
`nemotron-labs-unified-asr`, while their required file sets differ. Deleting
that row clears both the ASR-variant and Unified-live consent flags, resets the
selected ASR/live cases as needed, and disables affected live preview. Other
variant deletion invalidates only its matching consent/selection. If the
fallback v3/Pyannote model lacks cache or consent, the active engine falls back
to Apple Speech/heuristic rather than trying to run absent default weights.

Model licenses are not inherited from FluidAudio's Apache-2.0 framework:
Unified, Transcribe Lite, and Nemotron 3 diarization use NVIDIA's OpenMDW-1.1;
Bark 3.0/Clean (Conway Research) and Phonon-2 (Fermion Research) use CC-BY-4.0.
`THIRD_PARTY_NOTICES.md` retains attribution, and Settings → Acknowledgements
opens the bundled offline copies in `Kurn/Resources/FluidAudioModelLicenses.txt`
(full agreements and required origin notices, not just model-card links).

KurnCore tests cover the pure catalog, timeline, timing, and cache/PLDA
validation policies without model inference. The iOS 26 floor makes the APIs
available; it does not validate physical-device ANE behavior, fp16 memory or
speed. Accuracy on public audio has been measured since (2026-11-01,
`docs/pipeline-evaluation.md`); device speed and memory remain to be measured,
and upstream Mac/M5 benchmarks are not iPhone results.

### Resumable transcription

Long transcriptions survive backgrounding, app termination, and cancellation
instead of restarting from scratch:

- `Models/TranscriptionCheckpoint.swift` persists JSON (via
  `Recording.transcriptionCheckpointData`) after every completed chunk: engine,
  language, whether the VAD-compacted input was used, total/completed chunk
  counts, and spans transcribed so far. `Pipeline/ChunkedTranscriptionRunner.swift`
  is shared by cloud Whisper, whisper.cpp, chunked Apple Speech, and every
  **non-default FluidAudio ASR** model. `FluidAudioPipelineAdapters.swift` sends
  those five ASR choices through `AudioChunker(chunkDuration: 300)` with the
  existing deterministic silence-cut adjustment (±30 s); each chunk loads and
  releases its own model manager/weights. This bounds retained ASR input and
  model lifetime for long recordings (including 96-minute sessions), not a
  claim of measured device peak memory or speed. Parakeet v3 keeps its existing
  decoding path rather than adopting this outer chunk runner.
- A resume requires matching source/pipeline fingerprints and the re-derived
  chunk plan, including language, compaction, count, and boundary digest.
  `FluidAudioPipelineSelection.checkpointProviderID` records
  `fluidaudio:<model raw value>` separately from the unchanged
  `.fluidAudioParakeet` engine ID for non-default ASR (v3 retains `nil`).
  Switching FluidAudio models must invalidate a checkpoint, never splice two
  models' output; an incompatible/malformed checkpoint starts fresh.
- `Services/Transcription/WhisperBackgroundUploader.swift` uploads Whisper chunks over a
  background `URLSession` (file-based request bodies) so an in-flight upload
  survives the app suspending or the device locking.
- `Application/Background/TranscriptionScheduler.swift` registers the
  `ai.kurn.transcription.processing` `BGProcessingTask` and submits a request
  on backgrounding whenever pending/in-progress work remains (skipped for
  FluidAudio engines, which can't compile CoreML models in the background).
  The task resumes pending recordings and checkpoints cooperatively before its
  time window expires, on the app's own `TranscriptionCoordinator` (from
  `AppComposition`), so a run finished there gets the same indexing and Knowledge
  post-processing as a foreground one.
- `Services/Recovery/TranscriptionRecovery.swift` sweeps recordings stuck at
  `.inProgress` on launch and every foreground activation: recordings with a
  checkpoint reset to `.pending` (resumable), others to `.failed`.
- `Infrastructure/BackgroundActivity.swift` wraps
  `UIApplication.beginBackgroundTask`/`endBackgroundTask`, requesting a finite
  execution window so a long transcription isn't suspended the instant the app
  backgrounds; its `onExpiration` callback lets the checkpoint machinery pause
  cleanly instead of being frozen mid-chunk when the system reclaims the
  window.

## Live transcription (`Services/Transcription/LiveTranscriptionService.swift`)

An opt-in (`AppSettings.capture.liveTranscriptionEnabled`, off by default)
transcript shown while recording and, since 2026-12-25, saved as the recording's
first transcript when it stops (below). The pipeline's own run is still the full
result: it separates speakers and replaces the live text whenever it is asked for.
`RecorderViewModel` feeds it live audio buffers
through a `nonisolated append(_:)` entry point wired to
`AudioRecorderService.onAudioBuffer`. `AppSettings.pipeline.fluidAudioLiveModel` is
independent of the post-recording ASR model:

- **`.automatic` (default)** preserves the legacy language routing: English
  uses `StreamingModelVariant.parakeetEou160ms`; other supported languages and
  Auto use `FluidAudioMultilingualStreamingManager`, adapting
  `StreamingNemotronMultilingualAsrManager`. The explicit-language set is
  `en/es/fr/it/pt/de/zh/ja`, plus Auto. `FluidAudioAutomaticStreamingRuntime`
  validates the relevant local installation before creating either manager.
- **`.nemotronUnified`** uses `FluidAudioUnifiedStreamingManager` /
  `StreamingUnifiedAsrManager` with the **fp16 streaming encoder** and the same
  25-language + Auto contract as Unified batch. Batch's offline encoder is not
  sufficient; the streaming encoder needs its own consented download even
  though decoder/vocabulary files and the folder are shared.

Both paths load local models only and expose missing-model repair through the
shared download controller. `BoundedSessionQueue` keeps up to two minutes of
copied audio (what is said while the model loads included) behind one session pump; buffers are dropped oldest-first only
when that bound is exceeded. Session tokens prevent a stopped or stale load,
callback or pump from mutating a later recording. Appending from the render
thread creates no per-buffer task. Preview remains best-effort, not a measured
latency guarantee. Unified drains consumed token timings: saved times come from
the timeline below, not from tokens.

**The service drives a `LiveTranscriber`**, never an engine: `FluidAudioLiveTranscriber` adapts FluidAudio's
`StreamingAsrManager`s and `CloudLiveTranscriber` any cloud provider. `LiveTranscriptionSource` (on-device model or
`CloudLiveTranscription`) is the one place that builds one. The queue, the timeline, the coverage rule and saving are the
service's, the same for all.

**A cloud provider can transcribe live too**, over a WebSocket. What differs between providers is a `LiveSpeechWire`
(KurnProviders: address, headers, sample rate, messages, events, commit limits); `LiveSpeechSession` decides what to send,
commit, hold and show, and `CloudLiveTranscriber` connects, resends and gives up. Commits are the client's, in a pause
after 15 s and at 45 s at most, so the audio a settled text covers is always known and only unconfirmed audio is sent
again on a new connection. A drop never touches the recording; a permanent refusal, 12 failures without text or five
minutes of held audio end the live text (`LiveTranscriptionStopped`), and then nothing is saved. **To add a provider:**
a wire type with its tests, its models in `CloudLiveModel` and `CloudLiveModel.wire(language:)`, and
`AIProvider.liveTranscriptionModels` (through `CompatibleVendor` for one behind the OpenAI shape); settings, permission,
recorder and transcriber need no change. There are two: ElevenLabs Scribe (`ScribeLiveWire`, 16 kHz) and OpenAI's Realtime
API in a transcription session (`OpenAILiveWire`, `gpt-live-transcribe`, 24 kHz, `api.openai.com` only). OpenAI names each
commit's item and may answer out of order, so events carry an item ID and the session settles texts in spoken order. Both
wire shapes were read from the vendors' SDKs (2.86.0 and 7.82.1) and have not been run against the services in CI.

Choosing a cloud model is a permission of its own, for one destination (`capture.cloudLiveDestination`), apart from the
upload of finished recordings: `AppSettings.activeCloudLiveModel` is nil without the permission or the key, revoking audio
in Privacy & Cloud or losing the key turns live transcription off, and the recorder names the provider while audio leaves
the device.

**The live text becomes the first transcript.** `RecorderViewModel.stopAndSave` calls
`finishLiveTranscription` only for a recording that was kept: under its own background window it waits
for the model's load, `LiveTranscriptionService.finish(recorded:)` closes the queue, processes what it still holds and
returns a `LiveTranscript`; any other ending calls `stop`, which discards the text. KurnCore's
`LiveTranscriptTimeline` times it for any engine: it keeps the text length reached at each audio position and
cuts the final text there, so the text is the engine's own and only the times are approximate (within its chunk).
The recorder shows the same cuts as paragraphs while it records (`LiveTranscriptBox`), following the newest text until the
person scrolls back. The multilingual model is told the meeting's language (`setLanguage`, after its load, which resets it).
A pass that did not hear the recording whole (more than 5 s or 2% missing: dropped buffers, failed chunks) is never
saved. `TranscriptionCoordinator.saveLiveTranscript` only fills an absence — a transcript, a run in progress or a
status other than `.none` wins — and then runs the usual post-transcription work (title, index, Knowledge) under
its usual consents; re-transcribing runs it again. All text is `Speaker 1`; `PipelineReport.live` marks the transcript (`isLive`), which
the Transcript tab says with a re-transcribe button.
