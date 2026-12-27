"""Runs the Ruby test of fastlane/asset_library.rb, which needs no gem."""

import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class AssetLibraryTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("ruby"), "ruby is not installed")
    def test_ruby_suite(self):
        result = subprocess.run(
            ["ruby", str(ROOT / "fastlane" / "tests" / "asset_library_test.rb")],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
