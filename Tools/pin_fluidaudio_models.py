#!/usr/bin/env python3
"""Write the digests Kurn checks FluidAudio's models against.

    python3 Tools/pin_fluidaudio_models.py

Reads each repository's file list at the revision in MODELS and writes
Kurn/Services/ModelDownload/PinnedModelCatalog.swift. A large file's digest is
its Git LFS object ID, which is the SHA-256 of its content; a small file is
downloaded and hashed. A model in a `folder` of its repository is listed by its
paths inside that folder, which is how FluidAudio stores it, and `extra` adds files the
library moves there from another folder. Run it, and review the diff, when a FluidAudio update
changes the files or the revision its loader needs. It needs the network, so CI
does not run it.
"""

from __future__ import annotations

import hashlib
import json
import re
import sys
import time
import urllib.error
import urllib.request
from functools import lru_cache
from pathlib import Path

OUTPUT = Path(__file__).resolve().parents[1] / "Kurn/Services/ModelDownload/PinnedModelCatalog.swift"

# The diarizer's revision is the one FluidAudio itself asks for (`Repo.revision`).
MODELS = [
    {
        "name": "pyannote",
        "repo": "FluidInference/speaker-diarization-coreml",
        "revision": "df2625ac79a7ac6b65ad868fee6d80f320da4232",
        "files": ["Segmentation.mlmodelc", "FBank.mlmodelc", "Embedding.mlmodelc", "PldaRho.mlmodelc",
                  "plda-parameters.json"],
    },
    {
        "name": "parakeetV3",
        "repo": "FluidInference/parakeet-tdt-0.6b-v3-coreml",
        "revision": "7dd20fe6b1797d35f5e3307e8b1732d9a178edfe",
        "files": ["Preprocessor.mlmodelc", "Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc",
                  "parakeet_vocab.json"],
    },
    {
        "name": "bark3",
        "repo": "FluidInference/bark-3.0-coreml",
        "revision": "73b0c0da665d29ea0332e9f0d32da8e26a4cdb38",
        "folder": "bark-3.0",
        "files": ["Preprocessor.mlmodelc", "Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc",
                  "parakeet_vocab.json"],
    },
    {
        "name": "bark3Clean",
        "repo": "FluidInference/bark-3.0-coreml",
        "revision": "73b0c0da665d29ea0332e9f0d32da8e26a4cdb38",
        "folder": "bark-3.0-clean",
        "files": ["Preprocessor.mlmodelc", "Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc",
                  "parakeet_vocab.json"],
    },
    {
        "name": "phonon2",
        "repo": "FluidInference/phonon-2-coreml",
        "revision": "1702fc22e76f203d5ca464cd5d3ef130a45ce2c0",
        "files": ["Preprocessor.mlmodelc", "Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc",
                  "parakeet_vocab.json"],
    },
    {
        "name": "transcribeLite",
        "repo": "FluidInference/nemotron-3.5-transcribe-lite-coreml",
        "revision": "31ecb73ab8a541001c0952802b478384cf9f0691",
        "files": ["coreml/lite_encoder_w48.mlmodelc", "coreml/lite_ctc_head_w48.mlmodelc", "assets/vocab.json",
                  "assets/mel_window.bin", "assets/mel_filterbank.bin"],
    },
    # Unified's recording and live models share a folder and differ in the encoder.
    {
        "name": "unifiedBatch",
        "repo": "FluidInference/nemotron-labs-unified-asr-0.6b-coreml",
        "revision": "bd13ddde81d3134719c520845346b3252daf3175",
        "folder": "coreml",
        "files": ["nemotron_unified_encoder.mlmodelc", "nemotron_unified_decoder.mlmodelc",
                  "nemotron_unified_joint_decision_single_step.mlmodelc", "vocab.json", "metadata.json"],
    },
    {
        "name": "unifiedStreaming",
        "repo": "FluidInference/nemotron-labs-unified-asr-0.6b-coreml",
        "revision": "bd13ddde81d3134719c520845346b3252daf3175",
        "folder": "coreml",
        "files": ["nemotron_unified_encoder_streaming_70_13_13.mlmodelc", "nemotron_unified_decoder.mlmodelc",
                  "nemotron_unified_joint_decision_single_step.mlmodelc", "vocab.json", "metadata.json"],
    },
    {
        "name": "nemotron3",
        "repo": "FluidInference/nemotron-3-diarization-coreml",
        "revision": "25a90f97f254428d4b30374b76af9c74fdee8327",
        "files": ["monolithic/v2/Nemotron3Diarizer_fast32.mlmodelc", "learnable_sil_emb.bin"],
    },
    {
        "name": "liveEnglish",
        "repo": "FluidInference/parakeet-realtime-eou-120m-coreml",
        "revision": "40a23f4c0b333aa17ad8c0f2ea47ec2347f2f355",
        "folder": "160ms",
        "files": ["streaming_encoder.mlmodelc", "decoder.mlmodelc", "joint_decision.mlmodelc", "vocab.json"],
    },
    {
        "name": "liveMultilingual",
        "repo": "FluidInference/Nemotron-3.5-ASR-Streaming-Multilingual-0.6b-CoreML",
        "revision": "a70b9d1c33594f1f4cf3f4eca9b4a0a8f44a9f59",
        "folder": "multilingual/2240ms",
        "files": ["preprocessor.mlmodelc", "decoder.mlmodelc", "joint.mlmodelc", "decoder_joint.mlmodelc",
                  "tokenizer.json", "metadata.json"],
        "extra": {"folder": "encoder-v2/2240ms", "files": ["encoder_v2.mlmodelc"]},
    },
    {
        "name": "silero",
        "repo": "FluidInference/silero-vad-coreml",
        "revision": "b419383c55c110e2c9271fa6ee0ea83d03c70d96",
        "files": ["silero-vad-unified-256ms-v6.2.1.mlmodelc"],
    },
]

HEADER = """//
//  PinnedModelCatalog.swift
//  Kurn
//
//  Generated by Tools/pin_fluidaudio_models.py: the revision and the SHA-256 of
//  every file of the FluidAudio models the app pins. Do not edit by hand.
//

extension PinnedModel {
"""


@lru_cache(maxsize=None)
def fetch(url: str) -> bytes:
    """One file of the hub, once per run; waits as long as the hub asks when it limits the rate."""
    for _ in range(3):
        try:
            with urllib.request.urlopen(url, timeout=60) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            if error.code != 429:
                raise
            wait = retry_delay(error.headers)
            print(f"rate limited, waiting {wait} s", file=sys.stderr)
            time.sleep(wait)
    raise RuntimeError(f"still rate limited: {url}")


def retry_delay(headers) -> int:
    """Seconds to wait, from `Retry-After` or the hub's own `RateLimit: "api";r=0;t=210`."""
    if (headers.get("Retry-After") or "").isdigit():
        return int(headers["Retry-After"]) + 1
    window = re.search(r";t=(\d+)", headers.get("RateLimit") or "")
    return int(window.group(1)) + 1 if window else 300


def selected(path: str, names: list[str]) -> bool:
    return any(path == name or path.startswith(name + "/") for name in names)


def digest(entry: dict, download) -> str:
    """The SHA-256 of one listed file."""
    if "lfs" in entry:
        value = entry["lfs"]["oid"]
    else:
        value = hashlib.sha256(download(entry["path"])).hexdigest()
    if not re.fullmatch(r"[0-9a-f]{64}", value):
        raise ValueError(f"{entry['path']}: not a SHA-256: {value}")
    return value


def pinned_files(entries: list[dict], names: list[str], download, folder: str = "") -> dict[str, str]:
    prefix = f"{folder}/" if folder else ""
    files = {e["path"][len(prefix):]: digest(e, download) for e in entries
             if e["type"] == "file" and e["path"].startswith(prefix) and selected(e["path"][len(prefix):], names)}
    missing = [name for name in names if not any(selected(path, [name]) for path in files)]
    if missing:
        raise ValueError(f"not in the repository: {', '.join(missing)}")
    return dict(sorted(files.items()))


def render(models: list[tuple[dict, dict[str, str]]]) -> str:
    parts = []
    for model, files in models:
        lines = [f'            "{path}":\n                "{sha}"' for path, sha in files.items()]
        parts.append(
            f"    static let {model['name']} = PinnedModel(\n"
            f"        repository: \"{model['repo']}\",\n"
            f"        revision: \"{model['revision']}\",\n"
            "        files: [\n" + ",\n".join(lines) + "\n        ]\n    )\n"
        )
    return HEADER + "\n".join(parts) + "}\n"


def main() -> int:
    rendered = []
    for model in MODELS:
        base = f"https://huggingface.co/{model['repo']}/resolve/{model['revision']}/"
        entries = json.loads(fetch(
            f"https://huggingface.co/api/models/{model['repo']}/tree/{model['revision']}?recursive=true"
        ))
        files = {}
        for part in (model, model.get("extra")):
            if part:
                files |= pinned_files(
                    entries, part["files"], lambda path, base=base: fetch(base + path), part.get("folder", ""))
        rendered.append((model, dict(sorted(files.items()))))
    OUTPUT.write_text(render(rendered), encoding="utf-8")
    print(f"wrote {OUTPUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
