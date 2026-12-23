# Ask evaluation on Linux, without an API key

`.github/workflows/knowledge-ask-eval.yml` is the reference: it runs the app's own chat on a simulator and pays the
provider's API. This is the quick check before it. It needs neither macOS nor a key: the answers and the grading go through
the `claude` command line, so they count against whatever plan or account that command is signed in to.

```bash
cd Tools/evaluation/ask_local
python3 sync.py && swift build
python3 run.py all --corpus ../../../Packages/KurnKnowledge/Tests/KurnKnowledgeTests/Fixtures/ask-corpora \
  --out /tmp/ask --limit 20 --model <answering model> --judge <judge model>
python3 ../ask_report.py /tmp/ask/results.jsonl
```

Everything is kept in `--out`, and a step does only what is missing there, so a run that was cut off resumes. To measure a
change to a tool or a prompt, run `sync.py` and `swift build` again, copy only `summaries.json` to a new folder and run
`answer` and `judge` there: both runs then answer over the same summaries. `logs/` holds what each tool call returned.

## What is the app's and what is not

`sync.py` copies the chat's tools, system prompt, summary prompt, fixture reader, judge prompt and scorer from the checkout
(git-ignored here) and stops when a part it cuts has moved. The passages and the lexical search are KurnCore's.

- The agent loop is the command line's, not `NativeHarness`: no compaction, budget extension or prompt-cache policy.
- `Sources/asklocal/main.swift` stands in for `LibraryChatSourceReader` and the evaluation's own question loop.
- Search is lexical only, and `knowledge_plus_sources` reads the fixture's golden claims, as in the workflow.
- An earlier exchange is given as text, and replacing a document is always declined.

So compare runs of this tool with each other, never with the workflow's numbers. Use synthetic corpora only: the text is
sent to the model.
