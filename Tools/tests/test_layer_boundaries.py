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
        for layer in (
            "Kurn/Models/", "Kurn/Providers/", "Kurn/Services/", "Kurn/Persistence/", "Kurn/Settings/",
            "Kurn/Infrastructure/",
        ):
            with self.subTest(layer=layer):
                self.assertIn("Kurn/Application/", forbidden[layer])
                self.assertIn("Kurn/AppIntents/", forbidden[layer])
        self.assertIn("Kurn/Services/", forbidden["Kurn/Models/"])
        self.assertIn("Kurn/Providers/", forbidden["Kurn/Models/"])
        self.assertIn("Kurn/Services/", forbidden["Kurn/Providers/"])
        # Persistence sits on Models: neither Models nor Providers reach up
        # into it, and it reaches into no feature layer.
        self.assertIn("Kurn/Persistence/", forbidden["Kurn/Models/"])
        self.assertIn("Kurn/Persistence/", forbidden["Kurn/Providers/"])
        self.assertIn("Kurn/Services/", forbidden["Kurn/Persistence/"])
        self.assertIn("Kurn/Providers/", forbidden["Kurn/Persistence/"])
        self.assertIn("Kurn/Persistence/", policy.LOWER_LAYER_DIRS)
        # Settings (AppSettings, credentials) sits above the feature layers
        # and below Application: they take values or closures from it.
        for layer in ("Kurn/Models/", "Kurn/Providers/", "Kurn/Services/", "Kurn/Persistence/"):
            with self.subTest(settings_reader=layer):
                self.assertIn("Kurn/Settings/", forbidden[layer])
        self.assertNotIn("Kurn/Services/", forbidden["Kurn/Settings/"])
        self.assertIn("Kurn/Settings/", policy.LOWER_LAYER_DIRS)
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


class DesignSystemBoundaryTests(unittest.TestCase):
    def test_only_views_may_name_design_tokens(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write(root, "Kurn/DesignSystem/Theme.swift", "enum Theme {}\n")
            write(root, "Kurn/ViewModels/Screen.swift", "@MainActor final class ScreenViewModel {}\n")
            write(root, "Kurn/Views/Screen.swift", "struct ScreenView {}\n")
            with mock.patch.object(policy, "ROOT", root):
                targets = {scanned: set(names) for scanned, names, _ in policy.upward_dependency_targets()}
        self.assertIn("Theme", targets[policy.LOWER_LAYER_DIRS])
        self.assertEqual(targets[(policy.VIEW_MODELS_DIR,)], {"Theme", "ScreenView"})
        # The design system sits below the screens: it may name neither.
        self.assertEqual(targets[(policy.DESIGN_SYSTEM_DIR,)], {"ScreenViewModel", "ScreenView"})


if __name__ == "__main__":
    unittest.main()


class ExtensionMemberBoundaryTests(unittest.TestCase):
    def test_directions_cover_both_type_rules(self):
        forbidden = policy.extension_member_forbidden()
        self.assertIn("Kurn/Application/", forbidden["Kurn/Providers/"])
        self.assertIn("Kurn/Views/", forbidden["Kurn/Application/"])
        self.assertIn("Kurn/Views/", forbidden["Kurn/ViewModels/"])
        self.assertIn("Kurn/ViewModels/", forbidden["Kurn/DesignSystem/"])
        self.assertIn(policy.EXTENSION_MEMBER_DEPENDENCY, policy.BASELINE_CHECKS)

    def test_only_unique_non_private_members_of_top_level_extensions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write(root, "Kurn/Application/AIProvider+Agent.swift",
                  "extension AIProvider {\n"
                  "    var supportsAgentChat: Bool { true }\n"
                  "    static func makeAgent() -> Int { 1 }\n"
                  "    private var hidden: Int { 0 }\n"
                  "    var title: String { \"\" }\n"
                  "    struct Nested {\n        var deepMember: Int { 0 }\n    }\n"
                  "}\n"
                  "struct Plain {\n    var notAnExtension: Int { 0 }\n}\n")
            # `title` is declared again elsewhere, so a use could mean either.
            write(root, "Kurn/Models/Meeting.swift", "final class Meeting {\n    var title = \"\"\n}\n")
            with mock.patch.object(policy, "ROOT", root):
                targets = policy.extension_member_targets({"Kurn/Providers/": ("Kurn/Application/",)})
        (scanned, names, pattern), = targets
        self.assertEqual(scanned, ("Kurn/Providers/",))
        self.assertEqual(set(names), {"supportsAgentChat", "makeAgent"})
        self.assertTrue(pattern.search("guard provider.supportsAgentChat else"))
        self.assertTrue(pattern.search("let agent = AIProvider.makeAgent()"))
        # A local of the same name is not a member access.
        self.assertIsNone(pattern.search("let supportsAgentChat = true"))

    def test_no_forbidden_members_means_no_pattern(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write(root, "Kurn/Application/Empty.swift", "struct Empty {}\n")
            with mock.patch.object(policy, "ROOT", root):
                (_, names, pattern), = policy.extension_member_targets({"Kurn/Providers/": ("Kurn/Application/",)})
        self.assertEqual(names, {})
        self.assertIsNone(pattern)
