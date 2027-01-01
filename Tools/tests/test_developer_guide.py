"""`CLAUDE.md` stays a short index, and every section the code cites by name exists in it or in `docs/guide/`."""

import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
INDEX = ROOT / "CLAUDE.md"
GUIDES = sorted((ROOT / "docs/guide").glob("*.md"))
# Read whole by every agent session. Raise it only for a rule that applies to every change; detail goes to a guide.
MAXIMUM_INDEX_BYTES = 40_000

CITING_SUFFIXES = {".swift", ".py", ".yml", ".md", ".json", ".sh"}
COMMENT_WRAP = re.compile(r"\s*\n\s*(?:///?|#|\*|>)?\s*")
CITATION = re.compile(r"CLAUDE\.md(?:`|\)|'s|\]\([^)]*\))*[,:]?\s*\(?((?:\"[^\"]{3,120}\"(?:,?\s*(?:and\s*)?))+)")


def plain(text: str) -> str:
    return re.sub(r"[`*]", "", text).strip().lower()


def section_names() -> list[str]:
    """Headings and the bold labels a rule or a decision is introduced with."""
    names = []
    for path in [INDEX, *GUIDES]:
        text = path.read_text(encoding="utf-8")
        names += re.findall(r"(?m)^#+ (.+)$", text)
        names += re.findall(r"(?ms)^(?:[-|] )?\*\*(.+?)\*\*", text)
    return [re.sub(r"\s+", " ", plain(name)) for name in names]


def citations(text: str) -> list[str]:
    flat = COMMENT_WRAP.sub(" ", text)
    return [name for group in CITATION.findall(flat) for name in re.findall(r"\"([^\"]+)\"", group)]


class DeveloperGuideTests(unittest.TestCase):
    def test_the_index_stays_short(self):
        self.assertLessEqual(INDEX.stat().st_size, MAXIMUM_INDEX_BYTES, "move detail to a guide in docs/guide/")

    def test_every_guide_and_its_sections_are_in_the_index(self):
        index = INDEX.read_text(encoding="utf-8")
        self.assertTrue(GUIDES)
        for guide in GUIDES:
            row = next((line for line in index.splitlines() if f"](docs/guide/{guide.name}) |" in line), None)
            self.assertIsNotNone(row, f"{guide.name} has no row in CLAUDE.md")
            for heading in re.findall(r"(?m)^## (.+)$", guide.read_text(encoding="utf-8")):
                listed = [name.strip() for name in row.split("|")[3].split(" · ")]
                self.assertTrue(any(heading.startswith(name) for name in listed), f"{guide.name}: {heading} is not listed")

    def test_links_to_guides_resolve(self):
        for target in re.findall(r"\((docs/[^)#]+)\)", INDEX.read_text(encoding="utf-8")):
            self.assertTrue((ROOT / target).exists(), target)

    def test_a_wrapped_citation_is_read(self):
        text = '/// See it (CLAUDE.md, "Knowledge\n/// Engine decisions") and `CLAUDE.md` ("Agent harness", "Commands").'
        self.assertEqual(citations(text), ["Knowledge Engine decisions", "Agent harness", "Commands"])

    def test_every_cited_section_exists(self):
        names = section_names()
        files = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.splitlines()
        missing, seen = [], 0
        for name in files:
            path = ROOT / name
            if path.suffix not in CITING_SUFFIXES or path == Path(__file__).resolve() or not path.is_file():
                continue
            text = path.read_text(encoding="utf-8", errors="ignore")
            if "CLAUDE.md" not in text:
                continue
            for cited in citations(text):
                seen += 1
                if not any(known.startswith(plain(cited)) for known in names):
                    missing.append(f"{name}: {cited}")
        self.assertGreater(seen, 50)
        self.assertEqual(missing, [])


if __name__ == "__main__":
    unittest.main()
