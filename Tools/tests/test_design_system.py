"""The design-system rules catch a hand-drawn look and leave the tokens alone."""

import re
import unittest
from pathlib import Path

from Tools import check_static_policy as policy

ROOT = Path(__file__).resolve().parents[2]
SHARED = ROOT / "Kurn/Views/Shared"
GUIDE = ROOT / "docs/design/design-system.md"
GALLERY = ROOT / "Kurn/DebugSupport/DesignSystemGallery.swift"

SCREEN = "Kurn/Views/Chat/Example.swift"
COMPONENT = "Kurn/Views/Shared/Components/Example.swift"

VIOLATIONS = {
    "design-corner": (
        ".background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))",
        ".cornerRadius(8)",
        ".glassEffect(in: .rect(cornerRadius: 22))",
    ),
    "design-font": (
        ".font(.caption)",
        ".font(.subheadline.weight(.semibold))",
        ".font(.title2)",
        ".font(.system(size: 14))",
        "let font = Font.system(.body)",
    ),
    "design-color": (
        ".foregroundStyle(.secondary)",
        ".foregroundStyle(.white)",
        ".tint(isOn ? .green : Theme.ink)",
        ".background(.black.opacity(0.4))",
        "Color.red.opacity(0.2)",
        ".background(Color(uiColor: .systemBackground))",
        'Color(hex: "#FFD60A")',
    ),
    "design-chip": (
        ".background(Theme.fill, in: Capsule())",
        ".background(isOn ? Theme.ink : Theme.fill, in: .capsule)",
    ),
    "design-button": (
        ".buttonStyle(.glassProminent)",
        ".buttonStyle(.bordered)",
        ".buttonStyle(.borderedProminent)",
    ),
    "design-surface": (
        ".glassEffect(in: Capsule())",
        "AnyShapeStyle(.regularMaterial)",
        ".background(.bar)",
    ),
    "design-touch": (
        ".frame(minWidth: 44, minHeight: 44)",
        ".frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget)",
    ),
    "design-spacing": (
        ".padding(16)",
        ".padding(.top, isFirst ? 0 : 16)",
        "VStack(alignment: .leading, spacing: 8) {",
        "HStack(spacing: isOpen ? 6 : 0) {",
        ".listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))",
    ),
    "design-motion": (
        "withAnimation { proxy.scrollTo(id) }",
        "withAnimation(.easeInOut) { isOpen = true }",
        ".kurnAnimation(.easeOut(duration: 0.2), value: zoom)",
        ".animation(.default, value: isOpen)",
    ),
}

ALLOWED = {
    "design-corner": (
        ".background(Theme.fill, in: Theme.Corner.control)",
        "RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)",
    ),
    "design-font": (".font(Theme.caption)", ".font(Theme.caption2.monospacedDigit())"),
    "design-color": (
        ".foregroundStyle(Theme.textSecondary)",
        ".foregroundStyle(Theme.Stage.primary)",
        "Color.clear",
        "Color(hex: tag.colorHex)",
        "name.trimmingCharacters(in: .whitespacesAndNewlines)",
    ),
    "design-chip": (".kurnChip(.compact)", ".glassEffect(in: Capsule())", ".clipShape(Capsule())"),
    "design-button": (".inkProminent()", ".buttonStyle(.plain)", ".buttonStyle(.borderless)"),
    "design-surface": (".kurnFloatingSurface(Capsule())", ".background(Theme.surface)"),
    "design-touch": (".kurnTouchTarget()", ".frame(minHeight: Theme.Metrics.touchTarget)"),
    "design-spacing": (
        ".padding(.horizontal, Theme.Spacing.screen)",
        "VStack(spacing: 0) {",
        ".padding(.bottom, 96)",
        "HStack(spacing: Theme.Spacing.s) { Text(verbatim: \"12\") }",
        ".frame(width: 12, height: 12)",
    ),
    "design-motion": (
        ".kurnAnimation(Theme.Motion.quick, value: isOpen)",
        "withAnimation(Theme.Motion.scroll(reduceMotion: reduceMotion)) { proxy.scrollTo(id) }",
        "TimelineView(.animation(paused: reduceMotion)) { context in",
        ".animation(nil, value: phase)",
    ),
}


class DesignSystemRuleTests(unittest.TestCase):
    def test_a_literal_look_is_a_violation(self):
        for name, lines in VIOLATIONS.items():
            for line in lines:
                with self.subTest(rule=name, line=line):
                    self.assertTrue(policy.RULES_BY_NAME[name].pattern.search(line))

    def test_tokens_and_components_pass(self):
        for name, lines in ALLOWED.items():
            for line in lines:
                with self.subTest(rule=name, line=line):
                    self.assertIsNone(policy.RULES_BY_NAME[name].pattern.search(line))

    def test_the_rules_cover_the_views_only(self):
        for name in VIOLATIONS:
            rule = policy.RULES_BY_NAME[name]
            with self.subTest(rule=name):
                self.assertTrue(rule.applies_to(SCREEN))
                self.assertFalse(rule.applies_to("Kurn/DesignSystem/Theme.swift"))
                self.assertFalse(rule.applies_to("KurnWatch/WatchRecorderView.swift"))

    def test_only_the_components_draw_the_shared_shapes(self):
        for name in ("design-chip", "design-button", "design-surface", "design-touch", "design-spacing"):
            self.assertFalse(policy.RULES_BY_NAME[name].applies_to(COMPONENT), name)
        self.assertTrue(policy.RULES_BY_NAME["design-color"].applies_to(COMPONENT))

    def test_no_design_debt_is_grandfathered(self):
        baseline = policy.load_baseline()
        for name in VIOLATIONS:
            self.assertEqual(baseline[name], set(), name)


def shared_components():
    """Every view and modifier a screen can take from the shared components."""
    files = [
        *sorted((SHARED / "Components").glob("*.swift")),
        SHARED / "MarkdownText.swift",
        SHARED / "OperationFeedbackView.swift",
        SHARED / "StreamingIndicators.swift",
    ]
    names = set()
    for path in files:
        source = path.read_text(encoding="utf-8")
        names.update(re.findall(r"^struct (\w+)(?:<.*>)?: View\b", source, re.MULTILINE))
        for block in re.findall(r"^extension View \{\n(.*?)^\}", source, re.MULTILINE | re.DOTALL):
            names.update(re.findall(r"^    func (\w+)", block, re.MULTILINE))
    return names


# What a listed component is made of.
PARTS = {"MarkdownBlocksView", "MarkdownListRow", "MeetingRowBackground"}


class DesignSystemCompletenessTests(unittest.TestCase):
    def test_the_scan_finds_views_and_modifiers(self):
        self.assertLessEqual({"NoticeBanner", "ColorDot", "kurnCard", "kurnDialog", "MarkdownText"}, shared_components())

    def test_the_guide_names_every_component(self):
        guide = GUIDE.read_text(encoding="utf-8")
        missing = {name for name in shared_components() - PARTS if not re.search(rf"\b{name}\b", guide)}
        self.assertEqual(missing, set(), "add these to the tables of docs/design/design-system.md")

    def test_the_gallery_shows_every_component(self):
        gallery = GALLERY.read_text(encoding="utf-8")
        missing = {name for name in shared_components() - PARTS if not re.search(rf"\b{name}\b", gallery)}
        self.assertEqual(missing, set(), "add these to DesignSystemGallery")

    def test_the_guide_names_every_colour_role(self):
        guide = GUIDE.read_text(encoding="utf-8")
        theme = (ROOT / "Kurn/DesignSystem/Theme.swift").read_text(encoding="utf-8")
        roles = set(re.findall(r"^    static let (\w+) = (?!Font\.)", theme, re.MULTILINE))
        self.assertIn("surface", roles)
        self.assertEqual({role for role in roles if not re.search(rf"\b{role}\b", guide)}, set())


if __name__ == "__main__":
    unittest.main()
