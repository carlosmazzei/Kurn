import hashlib
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pin_fluidaudio_models as pins  # noqa: E402

LFS = "a" * 64


class PinFluidAudioModelsTests(unittest.TestCase):
    entries = [
        {"type": "directory", "path": "A.mlmodelc"},
        {"type": "file", "path": "A.mlmodelc/weights/weight.bin", "oid": "b" * 40, "lfs": {"oid": LFS}},
        {"type": "file", "path": "A.mlmodelc/model.mil", "oid": "c" * 40},
        {"type": "file", "path": "A.mlmodelc_old/model.mil", "oid": "c" * 40},
        {"type": "file", "path": "README.md", "oid": "d" * 40},
    ]

    def test_large_files_use_their_lfs_digest_and_small_ones_are_hashed(self):
        files = pins.pinned_files(self.entries, ["A.mlmodelc"], lambda path: path.encode())
        self.assertEqual(files, {
            "A.mlmodelc/model.mil": hashlib.sha256(b"A.mlmodelc/model.mil").hexdigest(),
            "A.mlmodelc/weights/weight.bin": LFS,
        })

    def test_a_model_in_a_folder_is_listed_by_its_paths_inside_it(self):
        entries = [{"type": "file", "path": f"{folder}/A.mlmodelc/model.mil", "oid": "c" * 40} for folder in ("one", "two")]
        files = pins.pinned_files(entries, ["A.mlmodelc"], lambda path: path.encode(), "two")
        self.assertEqual(files, {"A.mlmodelc/model.mil": hashlib.sha256(b"two/A.mlmodelc/model.mil").hexdigest()})
        with self.assertRaises(ValueError):
            pins.pinned_files(entries, ["A.mlmodelc"], lambda path: b"")

    def test_a_missing_file_or_a_digest_of_another_kind_is_refused(self):
        with self.assertRaises(ValueError):
            pins.pinned_files(self.entries, ["B.mlmodelc"], lambda path: b"")
        with self.assertRaises(ValueError):
            pins.digest({"path": "x", "lfs": {"oid": "b" * 40}}, lambda path: b"")

    def test_the_wait_is_the_one_the_hub_asks_for(self):
        self.assertEqual(pins.retry_delay({"Retry-After": "12"}), 13)
        self.assertEqual(pins.retry_delay({"RateLimit": '"resolvers";r=0;t=210'}), 211)
        self.assertEqual(pins.retry_delay({}), 300)

    def test_the_committed_catalog_matches_the_models_listed_here(self):
        text = pins.OUTPUT.read_text(encoding="utf-8")
        for model in pins.MODELS:
            self.assertIn(model["revision"], text)
            self.assertIn(model["repo"], text)
            for name in model["files"] + model.get("extra", {"files": []})["files"]:
                self.assertIn(f'"{name}', text)


if __name__ == "__main__":
    unittest.main()
