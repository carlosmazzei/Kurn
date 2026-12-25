"""The design-system rules catch a hand-drawn look and leave the tokens alone."""

import unittest

from Tools import check_static_policy as policy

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
    ),
    "design-chip": (
        ".background(Theme.fill, in: Capsule())",
        ".background(isOn ? Theme.ink : Theme.fill, in: .capsule)",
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
        "name.trimmingCharacters(in: .whitespacesAndNewlines)",
    ),
    "design-chip": (".kurnChip(.compact)", ".glassEffect(in: Capsule())", ".clipShape(Capsule())"),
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

    def test_only_the_components_draw_a_chip(self):
        self.assertFalse(policy.RULES_BY_NAME["design-chip"].applies_to(COMPONENT))
        self.assertTrue(policy.RULES_BY_NAME["design-color"].applies_to(COMPONENT))

    def test_no_design_debt_is_grandfathered(self):
        baseline = policy.load_baseline()
        for name in VIOLATIONS:
            self.assertEqual(baseline[name], set(), name)


if __name__ == "__main__":
    unittest.main()
