import json
import tempfile
import unittest
from pathlib import Path

from Tools.check_operation_registry import check


class OperationRegistryTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.root = Path(self.dir.name)
        (self.root / "Coord.swift").write_text("")

    def tearDown(self):
        self.dir.cleanup()

    def run_check(self, source, entries=None):
        (self.root / "Coord.swift").write_text(source)
        registry = self.root / "registry.json"
        registry.write_text(json.dumps({
            "format": "kurn.operation-registry", "version": 1,
            "operations": entries if entries is not None else [{"operation": "op", "coordinator": "Coord.swift"}],
        }))
        return check(registry, self.root)

    def test_a_wired_coordinator_passes(self):
        source = 'let s = OperationScope.begin("op")\nvar o: OperationOutcome?'
        self.assertEqual(self.run_check(source), [])

    def test_missing_outcome_or_event_or_name_is_reported(self):
        self.assertTrue(any("never publishes" in p for p in self.run_check('OperationScope.begin("op")')))
        self.assertTrue(any("never records" in p for p in self.run_check('var o: OperationOutcome? // "op"')))
        self.assertTrue(any("not used" in p for p in self.run_check('OperationScope.begin("other"); OperationOutcome')))

    def test_a_mention_in_a_comment_does_not_count(self):
        source = '// OperationOutcome OperationScope.begin("op")\nlet x = 1'
        self.assertEqual(len(self.run_check(source)), 3)

    def test_missing_file_duplicates_and_bad_registry(self):
        problems = self.run_check("", [{"operation": "op", "coordinator": "Nope.swift"}])
        self.assertTrue(any("does not exist" in p for p in problems))
        source = 'OperationScope.begin("op") OperationOutcome'
        dup = [{"operation": "op", "coordinator": "Coord.swift"}] * 2
        self.assertTrue(any("duplicate" in p for p in self.run_check(source, dup)))
        self.assertTrue(any("needs operation" in p for p in self.run_check(source, [{"operation": "op"}])))
        bad = self.root / "bad.json"
        bad.write_text("{")
        self.assertTrue(any("unreadable" in p for p in check(bad, self.root)))
        bad.write_text(json.dumps({"format": "x", "version": 1}))
        self.assertTrue(any("unknown format" in p for p in check(bad, self.root)))

    def test_the_real_registry_passes(self):
        self.assertEqual(check(), [])


if __name__ == "__main__":
    unittest.main()
