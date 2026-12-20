import unittest

from Tools.check_static_policy import RULES_BY_NAME


class AgentBoundaryTests(unittest.TestCase):
    def test_domain_cannot_import_runtime_in_any_import_form(self):
        rule = RULES_BY_NAME["domain-agent-dependency"]
        self.assertTrue(rule.applies_to("Packages/KurnCore/Sources/KurnCore/Chat/Source.swift"))
        self.assertTrue(rule.applies_to("Packages/KurnKnowledge/Sources/KurnKnowledge/KnowledgePolicy.swift"))
        for source in ("import AgentHarness", "@_exported import AgentHarness",
                       "import struct AgentHarness.AgentRunStep"):
            with self.subTest(source=source):
                self.assertIsNotNone(rule.pattern.search(source))
        self.assertFalse(rule.applies_to("Kurn/Application/Agent/Tools/Source.swift"))
        self.assertIsNone(rule.pattern.search("import Foundation"))

    def test_runtime_cannot_depend_on_domain_or_apple_adapters(self):
        rule = RULES_BY_NAME["agent-domain-dependency"]
        self.assertTrue(rule.applies_to("Packages/AgentHarness/Sources/AgentHarness/Runtime.swift"))
        for module in ("KurnCore", "KurnKnowledge", "Kurn", "SwiftData", "SwiftUI"):
            with self.subTest(module=module):
                self.assertIsNotNone(rule.pattern.search(f"import {module}"))
        self.assertFalse(rule.applies_to("Kurn/Providers/Transport.swift"))
        self.assertIsNone(rule.pattern.search("import Foundation"))

    def test_core_cannot_depend_on_knowledge(self):
        rule = RULES_BY_NAME["core-knowledge-dependency"]
        self.assertTrue(rule.applies_to("Packages/KurnCore/Sources/KurnCore/Chat/Source.swift"))
        self.assertFalse(rule.applies_to("Packages/KurnKnowledge/Sources/KurnKnowledge/KnowledgePolicy.swift"))
        for source in ("import KurnKnowledge", "@_exported import KurnKnowledge", "import struct KurnKnowledge.KnowledgeSourceSet"):
            with self.subTest(source=source):
                self.assertIsNotNone(rule.pattern.search(source))
        self.assertIsNone(rule.pattern.search("import KurnCore"))

    def test_packages_below_providers_cannot_import_it(self):
        rule = RULES_BY_NAME["providers-package-dependency"]
        for path in ("Packages/KurnCore/Sources/KurnCore/AppError.swift",
                     "Packages/KurnKnowledge/Sources/KurnKnowledge/KnowledgePolicy.swift",
                     "Packages/AgentHarness/Sources/AgentHarness/Runtime.swift"):
            with self.subTest(path=path):
                self.assertTrue(rule.applies_to(path))
        self.assertFalse(rule.applies_to("Kurn/Providers/OpenAIProvider.swift"))
        for source in ("import KurnProviders", "@_exported import KurnProviders", "import enum KurnProviders.ModelPricing"):
            with self.subTest(source=source):
                self.assertIsNotNone(rule.pattern.search(source))
        self.assertIsNone(rule.pattern.search("import KurnCore"))

    def test_providers_package_stays_linux_buildable(self):
        rule = RULES_BY_NAME["providers-package-independence"]
        self.assertTrue(rule.applies_to("Packages/KurnProviders/Sources/KurnProviders/ModelPricing.swift"))
        self.assertFalse(rule.applies_to("Kurn/Providers/OpenAIProvider.swift"))
        for module in ("Kurn", "KurnKnowledge", "SwiftData", "SwiftUI", "UIKit", "AVFoundation", "Network",
                       "FoundationModels", "os"):
            with self.subTest(module=module):
                self.assertIsNotNone(rule.pattern.search(f"import {module}"))
        for allowed in ("import Foundation", "import KurnCore", "import AgentHarness"):
            with self.subTest(allowed=allowed):
                self.assertIsNone(rule.pattern.search(allowed))
