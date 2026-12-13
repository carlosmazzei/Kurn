# Model catalog

`model-catalog-v1.json` is the one place model facts are written. It is compiled into the app
(`Tools/generate_model_catalog.py` writes `BundledModelCatalog.swift` from it) and it lets reviewed
facts reach the app between releases: the app fetches it from this repository's default branch at
most once a day, and only while the selected summary/chat provider is a cloud vendor with a key,
and applies the exact model entries over the compiled-in copy. See "Agent harness" in `CLAUDE.md` and `ModelCatalogDocument` in
`Packages/AgentHarness`.

## Format

```json
{
  "format": "kurn.model-catalog",
  "schema": 1,
  "version": "2026-11-14",
  "models": {
    "gpt-5": {
      "context": 400000,
      "maxOutput": 128000,
      "limit": "combined",
      "tools": "supported",
      "reasoning": "supported",
      "imageInput": "supported",
      "price": { "input": 1.25, "output": 10, "cacheRead": 0.1 }
    }
  },
  "families": {
    "claude-sonnet-": { "tools": "supported", "reasoning": "unknown", "imageInput": "supported" },
    "gpt-4o": { "price": { "input": 2.5, "output": 10, "cacheRead": 0.5 } }
  },
  "providers": {
    "groq": { "defaultModel": "openai/gpt-oss-120b", "fallbackModels": ["openai/gpt-oss-120b"] }
  }
}
```

Every field of a model is optional. A field that is left out falls back to the bundled fact.

- **Model key:** the exact model ID, lowercase, without a vendor prefix. A `-yyyy-mm-dd` snapshot
  of a listed ID uses the same entry.
- **`context`, `maxOutput`, `limit`:** the context window in tokens, the output limit, and whether
  the window covers input only (`input`) or input and output together (`combined`).
- **`tools`, `reasoning`, `imageInput`:** `supported`, `unsupported` or `unknown`.
- **`price`:** list prices in USD per million input and output tokens. `cacheRead` and
  `cacheWrite` are multiples of the input rate.

- **`families`:** the same capability and `price` fields, keyed by a lowercase ID prefix, for a model
  with no entry of its own (the longest matching prefix that states the fact wins). A family never
  states `context`, `maxOutput` or `limit`: a window is never inherited by name. Put a price here,
  not on a model, unless the model needs a different one from its family.
- **`providers`:** per built-in provider id (`openAI`, `anthropic`, `google`, `groq`, `elevenLabs`),
  its `defaultModel` (only the fallback for an empty selection, never a rewrite of a saved one) and
  the `fallbackModels` its picker offers when its own listing is unreachable or empty. These names may
  carry a vendor path. Why some are there: ElevenLabs' `/models` lists text-to-speech models only, so
  its Scribe batch models are kept by hand (realtime and medical variants are left out on purpose);
  OpenAI's list is dominated by chat models, so its three transcription models stay available; Groq's
  list is the developer-tier chat models plus the two Whispers.

## Rules the app enforces

The app refuses the whole document if any rule is broken.

- At most 256 KiB and 2,000 models.
- Model IDs use only lowercase letters, digits and `._:-`.
- `context` is between 1,024 and 20,000,000 tokens. `maxOutput` is no larger than `context`.
- Prices are between 0 and 10,000. Cache multipliers are between 0 and 10.
- `version` is no older than the catalogs bundled in the app or the catalog the app already
  applied, and no more than two days in the future.

## Changing it

1. Bump `version` to the date of the review.
2. Run `python3 Tools/generate_model_catalog.py` to refresh `BundledModelCatalog.swift`.
3. Cite the vendor's documentation for every new or changed number in the pull request.
4. Merge the change to the default branch. Apps pick it up within a day.

`Tools/tests/test_model_catalog.py` fails when the generated Swift file is stale, and
`ModelCatalogDocumentTests` checks that the compiled-in document equals this file.
