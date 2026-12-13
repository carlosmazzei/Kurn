"""The model catalog is the one place model facts are written; its Swift copy is generated."""

import json
import unittest
from pathlib import Path

from Tools import generate_model_catalog as generator

CATALOG = json.loads(generator.SOURCE.read_text(encoding="utf-8"))


class ModelCatalogTests(unittest.TestCase):
    def test_swift_copy_is_current(self) -> None:
        self.assertEqual(generator.TARGET.read_text(encoding="utf-8"), generator.render(),
                         "run python3 Tools/generate_model_catalog.py")

    def test_format_and_version(self) -> None:
        self.assertEqual(CATALOG["format"], "kurn.model-catalog")
        self.assertEqual(CATALOG["schema"], 1)
        self.assertRegex(CATALOG["version"], r"^\d{4}-\d{2}-\d{2}$")

    def test_every_provider_default_is_a_known_model(self) -> None:
        for provider, entry in CATALOG["providers"].items():
            default = entry.get("defaultModel")
            if default is None:
                continue
            model = default.split("/")[-1].lower()
            facts = CATALOG["models"].get(model)
            self.assertIsNotNone(facts, f"{provider} default {default} is not in models")
            self.assertIn("context", facts, f"{provider} default {default} has no window")

    def test_windowed_models_state_capabilities(self) -> None:
        for model, facts in CATALOG["models"].items():
            if "context" in facts:
                self.assertTrue({"tools", "reasoning", "imageInput"} & facts.keys(), model)

    def test_families_never_state_a_window(self) -> None:
        for prefix, facts in CATALOG["families"].items():
            self.assertFalse({"context", "maxOutput", "limit"} & facts.keys(), prefix)

    def test_prices_live_in_families_only_once(self) -> None:
        # A price on both an exact model and a family would be two sources of one fact.
        for model, facts in CATALOG["models"].items():
            self.assertNotIn("price", facts, model)


if __name__ == "__main__":
    unittest.main()
