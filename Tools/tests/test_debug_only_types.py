import tempfile
import unittest
from pathlib import Path

from Tools import check_debug_only_types as checker


class DebugOnlyTypeTests(unittest.TestCase):
    def errors(self, use: str) -> list:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for path, text in (
                ("Kurn/DebugSupport/Seed.swift", "#if DEBUG\n#if canImport(Darwin)\nimport Darwin\n#endif\n"
                 "@MainActor\nenum SeedData {\n    struct Row {}\n}\n#endif\n"),
                ("KurnTests/SeedTests.swift", use),
            ):
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_text(text, encoding="utf-8")
            return checker.check(root)

    def test_a_use_a_release_build_compiles_is_reported(self):
        for use in ("SeedData.run()\n", "#if canImport(UIKit)\nSeedData.run()\n#endif\n",
                    "#if DEBUG\nrun()\n#else\nSeedData.run()\n#endif\n", "#if DEBUG\n#endif\nSeedData.run()\n"):
            with self.subTest(use=use):
                self.assertEqual(len(self.errors(use)), 1)

    def test_a_debug_use_a_comment_a_string_and_a_nested_name_are_not(self):
        for use in ("#if DEBUG\nSeedData.run()\n#endif\n", "#if DEBUG\n#if os(iOS)\nSeedData.run()\n#endif\n#endif\n",
                    "#if !DEBUG\nrun()\n#else\nSeedData.run()\n#endif\n", "// SeedData\n", 'print("SeedData")\n',
                    "struct Row {}\n"):
            with self.subTest(use=use):
                self.assertEqual(self.errors(use), [])

    def test_the_repository_is_clean_and_the_names_are_found(self):
        self.assertIn("UITestLaunchOptions", checker.debug_only_types(checker.ROOT))
        self.assertEqual(checker.check(), [])


if __name__ == "__main__":
    unittest.main()
