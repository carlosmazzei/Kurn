import tempfile
import unittest
from pathlib import Path
from unittest import mock

from Tools import check_static_policy as policy


def write(root: Path, rel_path: str, text: str) -> None:
    path = root / rel_path
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


class LowerLayerBoundaryTests(unittest.TestCase):
    def test_forbidden_directions(self):
        forbidden = policy.LOWER_LAYER_FORBIDDEN
        for layer in ("Kurn/Models/", "Kurn/Providers/", "Kurn/Services/", "Kurn/Infrastructure/"):
            with self.subTest(layer=layer):
                self.assertIn("Kurn/Application/", forbidden[layer])
                self.assertIn("Kurn/AppIntents/", forbidden[layer])
        self.assertIn("Kurn/Services/", forbidden["Kurn/Models/"])
        self.assertIn("Kurn/Providers/", forbidden["Kurn/Models/"])
        self.assertIn("Kurn/Services/", forbidden["Kurn/Providers/"])
        # Application may use every layer below it, so it is never scanned here.
        self.assertNotIn("Kurn/Application/", forbidden)
        self.assertIn(policy.LOWER_LAYER_DEPENDENCY, policy.BASELINE_CHECKS)

    def test_only_unambiguous_top_level_types_are_forbidden(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write(root, "Kurn/Application/Budget.swift",
                  "struct ContextBudget {\n    struct Result {}\n}\n"
                  "private struct Hidden {}\n"
                  "@MainActor final class Coordinator {}\n"
                  "typealias Resolver = () -> Void\n"
                  "struct Shared {}\n")
            write(root, "Kurn/Services/Shared.swift", "struct Shared {}\n")
            with mock.patch.object(policy, "ROOT", root):
                targets = policy.lower_layer_targets({"Kurn/Services/": ("Kurn/Application/",)})
        (scanned, names, pattern), = targets
        self.assertEqual(scanned, ("Kurn/Services/",))
        self.assertEqual(set(names), {"ContextBudget", "Coordinator", "Resolver"})
        self.assertIsNotNone(pattern.search("let budget: ContextBudget"))
        # Nested, private and twice-declared names are not dependencies.
        for source in ("let r: Result<Int, Error>", "Hidden()", "Shared()", "ContextBudgetLike()"):
            with self.subTest(source=source):
                self.assertIsNone(pattern.search(source))

    def test_a_layer_with_nothing_forbidden_has_no_pattern(self):
        with tempfile.TemporaryDirectory() as directory:
            with mock.patch.object(policy, "ROOT", Path(directory)):
                targets = policy.lower_layer_targets({"Kurn/Models/": ("Kurn/Services/",)})
        self.assertEqual(targets, [(("Kurn/Models/",), {}, None)])


if __name__ == "__main__":
    unittest.main()
