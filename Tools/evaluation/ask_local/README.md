# Ask evaluation on Linux, without an API key

`.github/workflows/knowledge-ask-eval.yml` is the reference: it runs the app's own chat on a simulator and pays the
provider's API. This is the quick check before it. It needs neither macOS nor a key: the answers and the grading are written
by the `claude` command line, so they count against whatever plan or account that command is signed in to.

```bash
cd Tools/evaluation/ask_local
python3 sync.py && swift build
python3 run.py all --corpus ../../../Packages/KurnKnowledge/Tests/KurnKnowledgeTests/Fixtures/ask-corpora \
  --out /tmp/ask --limit 20 --model <answering model> --judge <judge model>
python3 ../ask_report.py /tmp/ask/results.jsonl
```

Everything is kept in `--out`, and a step does only what is missing there, so a run that was cut off resumes. To measure a
change to a tool or a prompt, run `sync.py` and `swift build` again, copy only `summaries.json` to a new folder and run
`all` there: both runs then answer over the same summaries. While shaping a change, run `--half tune`; measure the result once on
`--half check`, the questions it was not shaped on. `logs/` holds every request and reply.

`--variants extracted_plus_sources` answers over what the app's own extraction finds in the meetings instead of over the
golden claims: `KnowledgeExtractionService` compiles each meeting in recording order (one paid completion or more a meeting),
offered the entities of the earlier ones and linked by the automatic rules. `extractions/` keeps every result, and
`extraction.json` says how much of the golden claims was found, by predicate.
`--extractor` names another model for the extraction than the one that answers.

## How it is put together

```
run.py ── channel.py ──(JSON lines)── asklocal: NativeHarness ── the app's tools, prompt and limits
              │                                    └─ LineModel: AgentModel
              └─ generator: claude_cli.ClaudeCLI
```

- **`LineModel`** (Swift, depends on AgentHarness only) is an `AgentModel` over a line channel. The harness keeps every
  decision: budgets, running tools, declined confirmations, the wrap-up turn.
- **`channel.py`** runs the harness process and passes each request to a generator: an object with `turn(request)`,
  `cost()` and `close()`. It knows no vendor.
- **`claude_cli.py`** is the only generator so far. The command line runs its own tool loop, so it is given a tool server
  that holds each call until the harness has run it. Another vendor is another class beside it.
  `Completions` beside it answers the extraction's requests: one completion each, no tools, thinking at the API's
  default effort as the app leaves it, and a reply past the app's output limit reported as cut.
- **`sync.py`** copies the chat's tools, system prompt, summary prompt, extraction service, fixture reader, judge prompt and
  scorer from the checkout (git-ignored here) and stops when a part it cuts has moved. `Sources/AppLog` accepts the
  extraction's log messages and drops them.

Tests: `swift test` here (`LineModel` under `NativeHarness`) and `Tools/tests/test_ask_local.py` (the channel and the command
line's loop against a stand-in, in every CI run).

## What still differs from the app

- An earlier exchange is given as text, and the prompt is not refreshed after a document changes.
- A run long enough to compact its context fails: the command line's conversation cannot be rewritten.
- Vendor wire formats, retries and prompt-cache marks are the command line's.
- Search is lexical only. `knowledge_plus_sources` reads the fixture's golden claims, as in the workflow.

So compare runs of this tool with each other, never with the workflow's numbers. Use synthetic corpora only: the text is
sent to the model.
