# Public-dataset pipeline evaluation

`Tools/evaluation/README.md` covers measuring accuracy on your own recordings,
which cannot leave your machine. This directory is the other half: fetching
public benchmark audio (no privacy restriction, but still not committed --
see below) to run through the app's actual pipeline,
`PipelineEvaluationMatrix`'s full sweep of cleanup/VAD/diarization/ASR-engine
combinations, scoring WER and DER against each. It is what answers "did this
change to the diarizer/preprocessor/whichever actually help", with a number
instead of an inference from the literature.

Two ways to run it:

- **On demand in CI** (recommended): dispatch `.github/workflows/pipeline-eval.yml`
  from the Actions tab. It fetches the corpora, runs the matrix on the same
  macOS runner the regular `iOS CI` workflow uses, and publishes a report as a
  job summary + artifact. Nobody needs Xcode locally for this.
- **Locally**, if you have a Mac: run `fetch_all.py` below, then
  `KURN_PUBLIC_EVAL_DATA=... xcodebuild ... test -only-testing:KurnTests/PublicDatasetEvaluationHarnessTests`.

## Why the corpus still isn't committed

Unlike `Tools/evaluation/`'s private corpus, there's no privacy reason a
public dataset couldn't sit in the repository. It stays out anyway: even a
handful of clips per language is tens of megabytes, a full matrix run needs
GGML/CoreML model files that are hundreds of megabytes more, and neither
belongs in git history. Fetching on demand also means `manifest.json` can be
edited (swap a dataset, change the sample count) without a code review of
binary blobs.

## What's fetched, and why these

`manifest.json` is the source of truth for what is enabled; this table is the
reasoning behind it.

| Corpus | Language | Gives | Enabled | Why |
| --- | --- | --- | --- | --- |
| AMI Meeting Corpus (Mix-Headset) | English | **WER + DER** | yes, 4 meetings x 5 min | Four people around a table -- the only corpus whose overlap, crosstalk and far-field conditions look like what the app actually records, and the only one where text and speaker turns are scored on the same audio. Carries the most weight here on purpose. The four are drawn from four *different* meeting series (`EN2002`, `ES2004`, `IS1009`, `TS3003`), not four sessions of one: sessions `a`-`d` of a series are the same four people in the same room, so taking them would buy four times the audio and none of the speaker variety. |
| LibriSpeech test-clean | English | WER | yes, 6 | One voice reading, clean. Kept small: it is the regression canary and the one number loosely comparable to the wider literature, not a description of real use. |
| CAMOES Sociolinguistic Interviews (pt) | Portuguese | WER | yes, 40 | `inesc-id/camoes_SI` (`test` split). Interview speech, closer to conversation than read prompts. Ungated, `CC BY 4.0`. |
| CORAA v1.1 (pt) | Portuguese | WER | yes, 40 | `Racoci/CORAA-v1.1` (`default` config, `test` split). Brazilian Portuguese spontaneous speech across five source projects. `CC BY-NC-ND 4.0`. |

**The Portuguese counts are high because the items are tiny.** Both corpora are
distributed already segmented into single utterances of a few seconds, so an
item carries roughly six to ten reference words. At 8 items each, a Portuguese
run scored against ~143 tokens in total: one wrong word moved the rate by 0.7
points, and two unrelated engines landed on identical figures by coincidence
(45 errors out of 143, from completely different transcripts). Item count here
buys statistical resolution, and it is cheap — these are seconds of audio, not
the minutes AMI contributes.
| VoxConverse | English | DER | **no**, 4 | `diarizers-community/voxconverse`, `CC BY 4.0`. **1 to 21 speakers per recording** -- by far the widest speaker-count range available freely, which is exactly the pipeline's known failure (VBx collapsing to one speaker, see `SpeakerClusterRefiner`). Off by default because its column layout is a community convention this repo has not yet confirmed against a real fetch; naming it in `corpora` (`--only voxconverse-en`) fetches it anyway, without enabling it for default sweeps. |
| Common Voice 17.0 (pt) | Portuguese | WER | **no**, 12 | Broad accent coverage, but gated behind an `HF_TOKEN` (see below), so it is off by default to keep a fresh clone runnable with no credentials. |

### QMSum: text only, for Ask's search

`fetch_qmsum.py` is not part of the audio matrix. It fetches [QMSum](https://github.com/Yale-LILY/QMSum) (MIT; Zhong et al.,
NAACL 2021, [arXiv 2104.05938](https://arxiv.org/abs/2104.05938)) at a pinned commit, checks each file's digest and writes real product,
academic and committee meetings with their questions and evidence spans in the Ask layout. Nothing of it is committed.

    python3 Tools/evaluation/public_datasets/fetch_qmsum.py --out DIR
    KURN_ASK_RETRIEVAL=DIR swift test --filter AskRetrieval     # in Packages/KurnKnowledge

`--turns FILE` writes its turns for `synthetic_meetings/generate.py --filler`. LoCoMo (CC BY-NC) was left out for its licence, and
ELITR-Bench, MeetingQA and MeeQA because no licence could be confirmed. No Portuguese question set over meetings was found, which is why
half of `ask_corpora` is Portuguese.

### How the mix is weighted, and why

Every rate is micro-averaged by reference length, so the corpus with the most
speech decides the language number. That is the lever: AMI's four 5-minute
meetings outweigh everything else in English by design, because the app records
meetings, not audiobooks. Before this balance, 36 of 38 items were
single-speaker and the benchmark mostly measured a case the app rarely meets.

Because that also means a language total blends read speech with meeting
speech, the harness prints the aggregate **twice** -- once per language, once
per corpus -- and the corpus grain is the one to read when deciding anything.

**There is still no Portuguese diarization corpus here.** The two candidates
both fall short: NURC-SP's audio corpus is distributed already segmented into
per-utterance clips, same shape as CORAA, so it carries no turn structure; and
C-ORAL-BRASIL does have dialogues with speaker changes, but its alignment ships
in WinPitch Pro format under `CC BY-NC-SA 4.0` and would need real conversion
work. DER for Portuguese stays a known gap, same honesty as
`Tools/evaluation/README.md`'s "comparable between runs, not against published
figures" caveat -- better to say so than to fake it with a synthetic substitute.

### Cost, which is the real constraint

Run time scales as *audio-seconds x configurations*, and both sides grow fast:
a `full` matrix with `whispercpp_models: all` is 40 configurations, so every
extra minute of corpus audio costs roughly 40 minutes of runner time before
diarization. Meeting audio is simultaneously the most representative material
and the most expensive. Keep `sample_count` / `meeting_count` / `clip_seconds`
small, and prefer several per-corpus dispatches (the `corpora` input) over one
sweep of everything -- the job has a hard 360-minute ceiling and produces
**no** CSV at all if it hits it.

## Setup

```bash
python3 -m pip install -r requirements.txt   # datasets, huggingface_hub
brew install ffmpeg                          # only needed for the AMI fetch
```

## Fetching

```bash
python3 fetch_all.py --out ~/kurn-eval-public
```

Fetches every corpus with `"enabled": true` in `manifest.json`. Add
`--only librispeech-en ami-en` to fetch a subset while iterating.

### AMI's mirror throttles CI runners

Every corpus except AMI comes from Hugging Face, which has served every run.
AMI's audio and manual annotations come from the University of Edinburgh's
mirror (`groups.inf.ed.ac.uk`), which on 2026-11-01 answered GitHub-hosted
runners with HTTP 403 and cut one transfer off at 17 MB of 68 MB. Earlier runs
had fetched the same URLs without trouble. Three things limit the damage:

- `fetch_ami.download` retries a 403/429/5xx with backoff and resumes a
  truncated file with a `Range` request instead of restarting it.
- A meeting whose clip and RTTM are already in the dataset cache is reused
  without a request. The workflow saves the cache right after the fetch, under
  a key that ends in a hash of what was fetched, so one successful AMI fetch
  serves every later run.
- `fetch_all.py` fails the step only when *every* requested corpus failed.
  Otherwise it prints a `::warning::` and the run scores the corpora it has.

Dispatches that need AMI should still go one at a time. Several started
together reach the mirror at the same moment, which is how the 403s began.

### Gated datasets (Common Voice, and CORAA once enabled)

Hugging Face gates Common Voice behind an account that has clicked "agree" on
the dataset's page once. After doing that:

```bash
export HF_TOKEN=hf_...   # a read-scoped token from huggingface.co/settings/tokens
python3 fetch_all.py --out ~/kurn-eval-public
```

In CI, this is the `HF_TOKEN` repository secret referenced by
`.github/workflows/pipeline-eval.yml`. Without it, gated corpora are skipped
with a clear message rather than silently producing an empty directory.

## Running the harness

```bash
KURN_PUBLIC_EVAL_DATA=~/kurn-eval-public \
KURN_PUBLIC_EVAL_REPORT=~/kurn-eval-public/report.csv \
xcodebuild -project Kurn.xcodeproj -scheme Kurn \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  test -only-testing:KurnTests/PublicDatasetEvaluationHarnessTests
```

`KURN_PUBLIC_EVAL_MATRIX=essential` restricts the run to the 12-entry
cleanup x VAD x diarization sweep against whisper.cpp only (`PipelineEvaluationMatrix.essential`),
instead of the full 36-entry matrix -- useful for a fast local check. Omit it,
or set it to anything else, to run the full matrix. Both counts assume a single
whisper.cpp model; sweeping more multiplies them (see below).

`KURN_PUBLIC_EVAL_DIARIZATION_ENGINES` accepts a comma-separated subset of
`heuristic`, `fluidAudio`, `sherpaOnnx` and `transcriptionProviderNative`;
unset or `all` keeps every engine.
For example, `KURN_PUBLIC_EVAL_MATRIX=essential` together with
`KURN_PUBLIC_EVAL_DIARIZATION_ENGINES=sherpaOnnx` runs only the four new-engine
cells (cleanup on/off x the two VAD engines). The CI workflow exposes the same
filter as its `diarization_engines` dispatch input.

The FluidAudio stages have a model axis of their own, selected the same way:
`KURN_PUBLIC_EVAL_FLUIDAUDIO_ASR_MODELS` (`fluidaudio_asr_models`; default
`parakeetV3`, or any of `nemotronUnified`, `bark3`, `bark3Clean`, `phonon2`,
`nemotronTranscribeLite`, or `all`) expands every `fluidAudioParakeet` cell,
and `KURN_PUBLIC_EVAL_FLUIDAUDIO_DIARIZATION_MODELS`
(`fluidaudio_diarization_models`; default `pyannote`, or `nemotron3`, or
`all`) expands every `fluidAudio` diarizer cell. A non-default model is named
in the label (`asr=fluidAudioParakeet@bark3`, `diar=fluidAudio@nemotron3`);
the defaults keep the unsuffixed labels earlier runs recorded. The
English-only ASR models (Bark 3.0/Clean, Phonon-2, Transcribe Lite) are
skipped on the Portuguese corpora rather than failed.

### Including cloud transcription (OpenAI, Groq, ElevenLabs)

Every engine above is on-device and free to run unattended. `.whisperAPI` is
opt-in and additive on top of the base matrix: set `OPENAI_API_KEY`,
`GROQ_API_KEY` and/or `ELEVENLABS_API_KEY` in the environment the test process
runs in, and the harness adds one configuration per provider per
preprocessing x VAD x diarization cell -- the key never has to be pasted into
Settings by hand, since the harness seeds it into the same Keychain account
`ProviderFactory` reads. Costs real API usage per call; keep `sample_count` in
`manifest.json` small if you enable this.

`transcriptionProviderNative` (the provider's own speaker labels) is paired
only with a provider that returns them -- today ElevenLabs Scribe. Anywhere
else it falls back to `heuristic`, so the matrix leaves those cells out rather
than re-measuring the heuristic diarizer under another name.

Each provider runs its default transcription model. `cloud_models`
(`KURN_PUBLIC_EVAL_CLOUD_MODELS`) sweeps others instead, as comma-separated
`provider:model` pairs -- e.g. `openai:gpt-4o-transcribe,openai:whisper-1`.
A non-default model shows up in the label as `asr=whisperAPI:openAI@<model>`.

In CI, the `pipeline-eval` workflow wires `secrets.OPENAI_API_KEY` /
`secrets.GROQ_API_KEY` / `secrets.ELEVENLABS_API_KEY` into the test env
unconditionally, and the `cloud_providers` dispatch input decides what to do
with them:

| `cloud_providers` | Effect |
| --- | --- |
| `auto` (default) | Include every provider whose key secret is actually present. A repository with no secret set runs entirely on-device, so the workflow still costs third parties nothing. |
| `none` | Force cloud off, even with keys configured. Use this when you only want the on-device matrix. |
| `openai` / `groq` / `elevenlabs`, or a comma list | Exactly those providers (each still needs its key). |
| `both` | OpenAI and Groq, as before ElevenLabs existed. |

Locally, the same choice is `KURN_PUBLIC_EVAL_CLOUD_PROVIDERS` -- read by
`PipelineEvaluationMatrix.cloudProvidersFromEnvironment()`, which is where the
precise semantics live.

Output is on `[pipeline-eval]` lines, same convention as the private harness's
`[eval]` lines -- per-item WER/DER, then two `=== aggregate ===` tables: one per
(language, configuration) and one per (corpus, configuration). Those are the
tables to compare between runs, and the per-corpus one is the one to trust when
a language spans material as different as read speech and meeting speech.
`KURN_PUBLIC_EVAL_REPORT` additionally writes every (item, configuration) row as
CSV, for pulling into a spreadsheet or diffing between two runs.

### Re-scoring with the industry's reference tools

`KURN_PUBLIC_EVAL_HYPOTHESES` makes the harness also write what each cell
produced -- fused segments with speaker, times and text, plus the diarizer's
raw turns -- as JSON Lines. `Tools/evaluation/rescore.py` (dependencies in
`Tools/evaluation/rescore-requirements.txt`) re-scores that output, with no
re-run, using the implementations published results are computed with:

| Column | Tool | Why it is there |
| --- | --- | --- |
| WER (kurn) | this repo's normalizer, aligned by `jiwer` | Cross-check: with `--report` it is compared to the harness CSV, and any gap is a scorer bug. |
| WER (standard) | Whisper's `EnglishTextNormalizer` / `BasicTextNormalizer` + `jiwer` | The Open ASR Leaderboard convention: numbers, spellings, contractions and fillers normalized. The only WER here loosely comparable to a paper. |
| cpWER | `meeteval` | CHiME-6/7 and NOTSOFAR's meeting metric: WER per speaker under the best speaker permutation, i.e. who said what. AMI only (`<name>.reference.seglst.json`, written by `fetch_ami.py`). |
| DER ±0.25 s / no collar | `pyannote.metrics` | Both collar conventions in use: NIST RT/VoxConverse (±0.25 s, what the harness reports) and DIHARD/pyannote (none). Fused segments and raw turns. |

The workflow runs it automatically and adds its tables to the job summary and
`rescore.csv`/`rescore.md` to the artifact.

**Why the standard WER matters most on AMI.** AMI's manual transcript keeps
every filler ("um", "uh", "mm-hmm") and writes numbers as words; Whisper-family
engines drop the fillers and write digits. Under the language-neutral
normalizer each of those is an error, so WER (kurn) partly measures
transcription *style*, and penalizes engines unevenly -- which matters when the
question is which engine wins.

### The report is written as it goes, and can be resumed

Rows are appended to the CSV the moment they are scored, not accumulated for one
write at the end. That matters because the job has a hard 360-minute ceiling: a
run that hits it, gets cancelled, or trips over a single broken cell used to
produce **no** file at all and throw away hours of measurement. Now whatever was
measured is already on disk, and a truncated report renders fine.

The aggregate is likewise printed before the failure assertion rather than after
it, so a run with one bad cell still reports everything else.

That partial file is also a resume point. `resume: true` on the workflow (or
`KURN_PUBLIC_EVAL_RESUME=1` locally) keeps the rows already present and runs only
the missing cells, which is how a sweep too big for one job gets finished across
two. It is opt-in on purpose: a row records no trace of the code that produced
it, so reusing one is only sound while the pipeline is unchanged. Per-stage
versions in the CSV are what would make that check automatic rather than a
promise — until then, resume an interrupted run, not a run from before a change.

Locally the report is just a file, so resuming means pointing at the same path.
In CI it has to survive between dispatches: the report lives inside the cached
dataset directory, but `actions/cache` does not re-save on a key that already
exists, so the reliable route is to place the previous run's artifact copy at
`REPORT_PATH` before the test step.

## Recording a run

Both places the workflow writes to expire -- the job summary belongs to a run
page, and the `pipeline-eval-report` artifact is deleted after 90 days. A run
worth keeping goes into [`docs/pipeline-evaluation.md`](../../../docs/pipeline-evaluation.md),
newest first, where it is in git and shows up in a diff when a later change
moves it.

`report_to_markdown.py` next to this directory turns the CSV into exactly the
Markdown that file expects:

```bash
python3 ../report_to_markdown.py \
  --csv ~/kurn-eval-public/report.csv \
  --log pipeline-eval.log \
  --commit "$(git rev-parse HEAD)" \
  --run-url https://github.com/carlosmazzei/Kurn/actions/runs/<id>
```

The `pipeline-eval` workflow runs it for you and puts the result at the top of
the job summary, alongside a copy in the artifact -- so recording a CI run is a
paste and a commit. `--log` is optional and only supplies the run-summary
header (matrix, engines, corpora, licenses); the rates come from the CSV either
way.

There is deliberately no pass/fail threshold, for the same reason
`Tools/evaluation/README.md`'s harness has none.
