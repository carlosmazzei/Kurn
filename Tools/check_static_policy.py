#!/usr/bin/env python3
#
# H10 PR 24: narrow, high-signal static checks for the durability regressions
# this track already found once by manual audit — a production `fatalError`,
# a `ModelContext` save whose failure is silently dropped, an ad hoc
# `URLSession` bypassing the app's origin-locked HTTP policy, and a raw
# error description logged at `.public`. Each check here maps to a change
# CLAUDE.md documents as already fixed once (`ModelContext+Save.swift`,
# `ProviderHTTPTransport.swift`, the four PR 22 log sites) — the goal is to
# stop the same class of regression from being reintroduced silently, not to
# retroactively judge every existing line in the codebase.
#
# Two deliberately narrow items from H10's plan are NOT checked here:
# "unowned long-lived tasks" and "durability-boundary try?" beyond
# `ModelContext.save()`. Both were investigated (13 stored-`Task` properties;
# ~200 `try?` sites) and found to need per-type lifecycle knowledge — is this
# class a per-screen view model or a process-lifetime singleton, is this
# `try?` swallowing a durable commit or a genuinely best-effort operation —
# that a text scan cannot reliably answer. A blanket check here would be
# mostly false positives, which is worse than no check: nobody could act on
# it. These stay manual-audit items, the same way H8 PR 18's concurrency
# bridge audit was done by hand.
#
# Three further rules keep the layer boundaries CLAUDE.md describes from
# eroding one convenient reference at a time (the architecture inspection
# found `RecordingLauncher` building a view model, a view model building a
# View-declared type, and eight Views mutating the store directly):
#
# - upward-dependency: code in Models/, Providers/, Services/, Persistence/,
#   Settings/, Infrastructure/, Application/ or AppIntents/ must not name a type
#   declared in ViewModels/, Views/ or DesignSystem/; code in ViewModels/
#   must not name a type declared in Views/ or DesignSystem/; and the design
#   system (UI tokens: colours, fonts, motion) must not name a view model or
#   a View. The set of names is derived from the declarations themselves on
#   every run, so a new view model or View is covered without editing this
#   file.
# - view-store-mutation: a View must not insert into or delete from a
#   `ModelContext`; library mutations go through `MeetingLibrary`
#   (Application/), and pipeline output through its coordinator.
# - view-keychain: a View must not reach `KeychainManager`; key status and
#   writes go through the observable `CredentialStore`.
# - lower-layer-dependency: the same rule inside the layers below the UI
#   (`LOWER_LAYER_FORBIDDEN`): nothing under Application/ names a type
#   declared in Application/ or AppIntents/, Models/ names nothing declared
#   in Services/, Providers/ or Persistence/, Providers/ names nothing
#   declared in Services/ or Persistence/, and Persistence/ (the SwiftData
#   schemas, the store's boot/backup/salvage and the chat session store)
#   names nothing declared in Services/ or Providers/. Settings/
#   (`AppSettings`, the credential store, template sync) sits above
#   Services/ and Providers/ and below Application/: Models/, Providers/,
#   Services/ and Persistence/ name nothing declared in it. Only top-level declarations count here, because nested names
#   (`Result`, `Reason`, `Request`) repeat across layers and would be read as
#   dependencies; a top-level name declared in two layers is ignored for the
#   same reason. Infrastructure/ holds utilities only, so it names nothing
#   declared in Models/, Services/, Providers/, Persistence/ or Settings/.
# - design-corner, design-font, design-color, design-chip, design-button,
#   design-surface, design-touch, design-spacing, design-motion: a
#   View takes its look from `Theme` and the shared components
#   (docs/design/design-system.md), not from a literal. A real exception
#   carries an inline allow comment with its reason.
# - extension-member-dependency: the same directions for members an extension
#   adds (`extension AIProvider { var supportsAgentChat … }` declared in
#   Application/ and read as `.supportsAgentChat` in Providers/), which the two
#   type-name rules cannot see. Only members whose name is declared once in
#   the app, the watch and widget targets and the packages are checked, so a
#   use can only mean that member; a name the SDK also declares could still be
#   read as one, which is what the baseline and the allow comment are for.
#
# Every finding must be either fixed or added to the baseline file
# (grandfathered, keyed by exact line content so it survives unrelated line
# shifts) or given an inline `// static-policy:allow <check>` comment on the
# same line (for a new, deliberate exception). A finding that is neither is
# a new violation and fails CI.
#
# The baseline may only shrink: an entry whose line no longer exists in the
# file it names is reported as stale and fails the check, so a fixed site
# cannot quietly keep its exemption (and later re-grow into it). The check
# prints the remaining baseline size per rule so the number is visible in
# every CI run rather than only to whoever opens the file.

from __future__ import annotations

import re
import sys
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASELINE_PATH = ROOT / "Tools" / "static_policy_baseline.txt"

# Directories never scanned: test targets (assertions/fixtures legitimately
# use patterns production code shouldn't), and DebugSupport (compiled out of
# Release entirely, per CLAUDE.md).
EXCLUDED_DIR_PARTS = {
    "KurnTests",
    "KurnUITests",
    "KurnSwiftDataTests",
    "KurnWatchUITests",
    "KurnCoreTests",
    "KurnKnowledgeTests",
    "KurnProvidersTests",
    "AgentHarnessTests",
    "DebugSupport",
    ".build",
    "DerivedData",
}

SOURCE_ROOTS = [
    ROOT / "Kurn",
    ROOT / "KurnWatch",
    ROOT / "KurnLiveActivityExtension",
    ROOT / "Packages" / "KurnCore" / "Sources",
    ROOT / "Packages" / "KurnKnowledge" / "Sources",
    ROOT / "Packages" / "KurnProviders" / "Sources",
    ROOT / "Packages" / "AgentHarness" / "Sources",
]

ALLOW_COMMENT_RE = re.compile(r"static-policy:allow\s+([A-Za-z0-9_-]+)")


@dataclass(frozen=True)
class Rule:
    name: str
    pattern: re.Pattern[str]
    description: str
    # Repo-relative directory prefixes the rule applies to; empty = everywhere.
    scope: tuple[str, ...] = ()
    # Prefixes inside the scope the rule leaves out: where the thing it
    # forbids everywhere else is defined.
    exempt: tuple[str, ...] = ()

    def applies_to(self, rel_path: str) -> bool:
        if self.exempt and rel_path.startswith(self.exempt):
            return False
        return not self.scope or rel_path.startswith(self.scope)


VIEWS_DIR = "Kurn/Views/"
# The shared components, the one place that draws a chip's capsule.
COMPONENTS_DIR = "Kurn/Views/Shared/Components/"
# Everything that draws a screen, the Watch and the widget target included.
SCREEN_DIRS = (VIEWS_DIR, "KurnWatch/", "KurnLiveActivityExtension/")
VIEW_MODELS_DIR = "Kurn/ViewModels/"
# UI tokens only the Views read; measured by coverage, unlike Views/.
DESIGN_SYSTEM_DIR = "Kurn/DesignSystem/"
# Layers that must not depend on view models or Views.
LOWER_LAYER_DIRS = (
    "Kurn/Models/",
    "Kurn/Providers/",
    "Kurn/Services/",
    "Kurn/Persistence/",
    "Kurn/Settings/",
    "Kurn/Infrastructure/",
    "Kurn/Application/",
    "Kurn/AppIntents/",
)

# A top-level-or-nested type declaration: attributes and modifiers, then the
# kind keyword and the name. `private`/`fileprivate` declarations are
# excluded by the caller, since they cannot be named from another file.
TYPE_DECLARATION_RE = re.compile(
    r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*"
    r"((?:(?:public|internal|private|fileprivate|final|nonisolated)\s+)*)"
    r"(?:class|struct|enum|actor|protocol)\s+([A-Z]\w*)"
)
STRING_LITERAL_RE = re.compile(r'"(?:[^"\\]|\\.)*"')
# A declaration at column zero: what another file can name without a
# qualifier. Type aliases count, since they are named like types.
TOP_LEVEL_DECLARATION_RE = re.compile(
    r"^(?:@\w+(?:\([^)]*\))?\s+)*"
    r"((?:(?:public|internal|private|fileprivate|final|nonisolated)\s+)*)"
    r"(?:class|struct|enum|actor|protocol|typealias)\s+([A-Z]\w*)"
)

# Below the UI, which layer may not name which (scanned layer -> forbidden
# layers). Directions not listed are not checked yet; see the header.
LOWER_LAYER_FORBIDDEN: dict[str, tuple[str, ...]] = {
    "Kurn/Models/": (
        "Kurn/Application/", "Kurn/AppIntents/", "Kurn/Services/", "Kurn/Providers/", "Kurn/Persistence/",
        "Kurn/Settings/",
    ),
    "Kurn/Providers/": (
        "Kurn/Application/", "Kurn/AppIntents/", "Kurn/Services/", "Kurn/Persistence/", "Kurn/Settings/",
    ),
    "Kurn/Services/": ("Kurn/Application/", "Kurn/AppIntents/", "Kurn/Settings/"),
    "Kurn/Persistence/": (
        "Kurn/Application/", "Kurn/AppIntents/", "Kurn/Services/", "Kurn/Providers/", "Kurn/Settings/",
    ),
    "Kurn/Settings/": ("Kurn/Application/", "Kurn/AppIntents/"),
    "Kurn/Infrastructure/": (
        "Kurn/Application/", "Kurn/AppIntents/", "Kurn/Models/", "Kurn/Services/", "Kurn/Providers/",
        "Kurn/Persistence/", "Kurn/Settings/",
    ),
}


# Knowledge code (K6.1 egress audit): the store, compiler, projections, readers and Ask tools.
KNOWLEDGE_DIRS = (
    "Kurn/Application/Knowledge/",
    "Kurn/Application/Agent/Tools/ChatKnowledge",
    "Kurn/Application/Agent/ChatKnowledge",
    "Kurn/Views/Knowledge/",
    "Packages/KurnKnowledge/Sources/KurnKnowledge/",
)


RULES = [
    Rule(
        name="domain-agent-dependency",
        pattern=re.compile(r"\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?AgentHarness\b"),
        description="KurnCore and KurnKnowledge contain domain logic; register agent bindings in Kurn/Application/Agent instead.",
        scope=("Packages/KurnCore/Sources/", "Packages/KurnKnowledge/Sources/"),
    ),
    Rule(
        name="core-knowledge-dependency",
        pattern=re.compile(r"\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?KurnKnowledge\b"),
        description="KurnCore must not depend on KurnKnowledge; the dependency points the other way.",
        scope=("Packages/KurnCore/Sources/",),
    ),
    Rule(
        name="providers-package-dependency",
        pattern=re.compile(r"\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?KurnProviders\b"),
        description="KurnProviders builds on KurnCore and AgentHarness; neither of them, nor KurnKnowledge, may depend on it.",
        scope=("Packages/KurnCore/Sources/", "Packages/KurnKnowledge/Sources/", "Packages/AgentHarness/Sources/"),
    ),
    Rule(
        name="providers-package-independence",
        pattern=re.compile(r"\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(?:KurnKnowledge|Kurn|SwiftData|SwiftUI|UIKit|AVFoundation|Network|FoundationModels|os)\b"),
        description=(
            "KurnProviders holds the provider layer's pure logic and builds on Linux: it may import Foundation, "
            "KurnCore and AgentHarness only. Vendor clients, logging and platform frameworks stay in Kurn/Providers/."
        ),
        scope=("Packages/KurnProviders/Sources/",),
    ),
    Rule(
        name="agent-domain-dependency",
        pattern=re.compile(r"\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(?:KurnCore|KurnKnowledge|KurnProviders|Kurn|SwiftData|SwiftUI)\b"),
        description="AgentHarness must remain independent of Kurn domain and platform adapters.",
        scope=("Packages/AgentHarness/Sources/",),
    ),
    Rule(
        name="evaluation-in-shipped-code",
        pattern=re.compile(r"\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?KurnEvaluation\b"),
        description="KurnEvaluation holds test-only measuring instruments (TextNormalizer must never touch a stored transcript); only test targets import it.",
        scope=("Kurn/", "KurnWatch/", "KurnLiveActivityExtension/", "Packages/KurnCore/Sources/KurnCore/",
               "Packages/KurnKnowledge/Sources/", "Packages/KurnProviders/Sources/", "Packages/AgentHarness/Sources/"),
    ),
    Rule(
        name="evaluation-independence",
        pattern=re.compile(r"\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(?:KurnCore|KurnKnowledge|KurnProviders|AgentHarness|Kurn|SwiftData|SwiftUI)\b"),
        description="KurnEvaluation must stay a Foundation-only leaf: it measures the pipeline from outside and depends on none of it.",
        scope=("Packages/KurnCore/Sources/KurnEvaluation/",),
    ),
    Rule(
        name="knowledge-network",
        pattern=re.compile(
            r"\b(?:URLSession|URLRequest|NWConnection|LLMHTTP|ProviderHTTPTransport|CKContainer|CKDatabase"
            r"|NSUbiquitousKeyValueStore)\b"
        ),
        description=(
            "Knowledge code must not reach the network or a sync store directly (K6.1): its only egress is "
            "the provider call the knowledge policy and consent ledger admit, through the app's providers."
        ),
        scope=KNOWLEDGE_DIRS,
    ),
    Rule(
        name="fatal-error",
        pattern=re.compile(r"\b(fatalError|preconditionFailure)\s*\("),
        description=(
            "production fatalError/preconditionFailure. If this is a "
            "provably-unreachable case (an exhaustive switch already "
            "guarded above, a validated-by-precondition system call), add "
            "it to Tools/static_policy_baseline.txt or annotate the line "
            "with `// static-policy:allow fatal-error - <reason>`."
        ),
    ),
    Rule(
        name="unchecked-save",
        pattern=re.compile(r"try\?\s*[\w.]*\.save\s*\(\s*\)"),
        description=(
            "a ModelContext save whose failure is silently dropped. Use "
            "ModelContext+Save.swift's `saveOrError()` (or propagate the "
            "throw) instead of `try? context.save()` so a failed commit is "
            "reported rather than leaving memory and disk diverged."
        ),
    ),
    Rule(
        name="custom-url-session",
        pattern=re.compile(r"\bURLSession\s*\("),
        description=(
            "an ad hoc URLSession outside the app's sanctioned transport "
            "seams (ProviderHTTPTransport, ModelFileDownloader, "
            "WhisperBackgroundUploader). New cloud/network traffic should "
            "go through the existing origin-locked, deadline-bounded "
            "policy rather than constructing its own session."
        ),
    ),
    Rule(
        name="raw-public-error",
        pattern=re.compile(
            r"\.(?:localizedDescription|errorDescription)\s*,\s*privacy:\s*\.public"
        ),
        description=(
            "a raw error description logged at `.public`. An AppError's "
            "own errorDescription can embed a raw underlying system "
            "error's text (see privateContext in AppErrorMetadata.swift); "
            "log `publicLogCode` (Error+LogCode.swift) at `.public` and the raw "
            "description at `.private` instead."
        ),
    ),
    Rule(
        name="view-store-mutation",
        pattern=re.compile(r"\b\w*[cC]ontext\s*\.\s*(?:insert|delete)\s*\("),
        description=(
            "a View inserting into or deleting from a ModelContext. Library "
            "mutations belong in MeetingLibrary (Kurn/Application/), which "
            "owns their rules (name deduplication, journaled file cleanup) "
            "and surfaces save failures as AppError."
        ),
        scope=(VIEWS_DIR,),
    ),
    Rule(
        name="view-keychain",
        pattern=re.compile(r"\bKeychainManager\b"),
        description=(
            "a View reaching the Keychain directly. Read key status and "
            "write keys through `settings.credentials` (CredentialStore), "
            "which is observable and keeps the provider selections valid."
        ),
        scope=(VIEWS_DIR,),
    ),
    Rule(
        name="design-corner",
        pattern=re.compile(r"\bcornerRadius(?:\(|:)\s*\d"),
        description="Use Theme.Corner or Theme.Radius (docs/design/design-system.md) instead of a literal corner radius.",
        scope=SCREEN_DIRS,
    ),
    Rule(
        name="design-font",
        pattern=re.compile(
            r"\bFont\.system\(|\.font\([^()]*[?:]\s*\.system\(|\.font\(\s*\.(?:system|largeTitle|title[23]?|headline|subheadline|body|callout|"
            r"footnote|caption2?)\b"
        ),
        description="Use a Theme font, which follows Dynamic Type, instead of a system font or size.",
        scope=SCREEN_DIRS,
    ),
    Rule(
        name="design-color",
        pattern=re.compile(
            r"\bColor\.(?:black|white|gr[ae]y|red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown|"
            r"primary|secondary|accentColor)\b"
            r"|\bColor\(\s*(?:uiColor:|red:|white:|hue:|\.sRGB|hex:\s*\")"
            r"|[(:,?]\s*\.(?:black|white|gr[ae]y|red|orange|yellow|green|blue|purple|pink)\b"
            r"|\.foregroundStyle\(\s*\.(?:primary|secondary|tertiary|quaternary|tint)\b"
        ),
        description="Use a Theme colour role (Theme.Stage where the backdrop is always dark) instead of a raw colour.",
        scope=SCREEN_DIRS,
    ),
    Rule(
        name="design-chip",
        pattern=re.compile(r"\.background\(.*\bin:\s*(?:Capsule\(|\.capsule\b)"),
        description="Use kurnChip, ActionChip, TimestampChip or FilterChip, which carry the 44pt target and the display settings.",
        scope=SCREEN_DIRS,
        exempt=(COMPONENTS_DIR,),
    ),
    Rule(
        name="design-button",
        pattern=re.compile(r"\.buttonStyle\(\s*\.(?:glass|glassProminent|bordered|borderedProminent)\b"),
        description="Use inkProminent, inkSecondary, recordProminent or CopyButton (\"Button language\" in Theme.swift).",
        scope=SCREEN_DIRS,
        exempt=(COMPONENTS_DIR,),
    ),
    Rule(
        name="design-surface",
        pattern=re.compile(r"\.glassEffect\(|\.(?:ultraThin|thin|regular|thick|ultraThick)Material\b|\.background\(\s*\.bar\b"),
        description="Use kurnFloatingSurface or kurnComposerSurface, which turn opaque with Reduce Transparency and Increase Contrast.",
        scope=SCREEN_DIRS,
        exempt=(COMPONENTS_DIR,),
    ),
    Rule(
        name="design-touch",
        pattern=re.compile(r"\bminWidth:\s*(?:44|Theme\.Metrics\.touchTarget),\s*minHeight:\s*(?:44|Theme\.Metrics\.touchTarget)\b"),
        description="Use kurnTouchTarget() on the label of an icon-only control.",
        scope=SCREEN_DIRS,
        exempt=(COMPONENTS_DIR,),
    ),
    Rule(
        name="design-spacing",
        pattern=re.compile(
            r"(?:\.padding\((?:[^()]|\([^()]*\))*?|\bEdgeInsets\([^()]*?"
            r"|\b(?:spacing|horizontalSpacing|verticalSpacing|minLength|topPadding|padding):[^,()]*?)"
            r"(?<![\w.])(?:[1-9]|1\d|2[0-4])(?![\w.])"
        ),
        description="Use a Theme.Spacing token. A number above 24 is an offset of one screen and may stay.",
        scope=SCREEN_DIRS,
        exempt=(COMPONENTS_DIR,),
    ),
    Rule(
        name="design-motion",
        pattern=re.compile(r"\bwithAnimation\s*(?:\{|\(\s*\.)|\.(?:kurnAnimation|animation)\(\s*\."),
        description="Use kurnAnimation with a Theme.Motion token, or Theme.Motion.scroll(reduceMotion:) for a scroll.",
        scope=SCREEN_DIRS,
    ),
]

LOWER_LAYER_DEPENDENCY = "lower-layer-dependency"
LOWER_LAYER_DEPENDENCY_DESCRIPTION = (
    "a layer below the UI naming a type declared in a layer above it ({name}, "
    "declared in {declared_in}). Nothing below Application/ depends on "
    "Application/ or AppIntents/, Models/ does not depend on Services/, "
    "Providers/ or Persistence/, Providers/ does not depend on Services/ or "
    "Persistence/, Persistence/ does not depend on Services/ or Providers/, "
    "and none of Models/, Providers/, Services/ or Persistence/ depends on "
    "Settings/ (AppSettings and the credential store), and Infrastructure/ "
    "(utilities) depends on none of Models/, Services/, Providers/, "
    "Persistence/ or Settings/. "
    "Move the shared "
    "type down, or invert the dependency (a protocol or closure passed in "
    "from above)."
)

UPWARD_DEPENDENCY = "upward-dependency"
UPWARD_DEPENDENCY_DESCRIPTION = (
    "a lower layer naming a type declared in a higher one ({name}, declared "
    "in {declared_in}). Models/Providers/Services/Infrastructure/Application/"
    "AppIntents must not depend on ViewModels/, Views/ or DesignSystem/, "
    "ViewModels/ must not depend on Views/ or DesignSystem/, and DesignSystem/ "
    "must not depend on ViewModels/ or Views/. Move the shared type down, or invert the "
    "dependency (pass a closure or a protocol in from the higher layer)."
)

EXTENSION_MEMBER_DEPENDENCY = "extension-member-dependency"
EXTENSION_MEMBER_DEPENDENCY_DESCRIPTION = (
    "a layer using `.{name}`, a member an extension declares in a layer above "
    "it ({declared_in}). The directions are those of upward-dependency and "
    "lower-layer-dependency. Move the extension down beside the type it "
    "extends, or pass the value in from above."
)

RULES_BY_NAME = {rule.name: rule for rule in RULES}
BASELINE_CHECKS = [rule.name for rule in RULES] + [
    UPWARD_DEPENDENCY, LOWER_LAYER_DEPENDENCY, EXTENSION_MEMBER_DEPENDENCY,
]

# Where a declared member name is counted, to keep only names declared once.
MEMBER_NAME_ROOTS = ("Kurn", "KurnWatch", "KurnLiveActivityExtension", "Packages")
EXTENSION_RE = re.compile(r"^extension\s+[A-Z]")
EXTENSION_MEMBER_RE = re.compile(
    r"^\s+(?:@\w+(?:\([^)]*\))?\s+)*"
    r"((?:(?:public|internal|private|fileprivate|static|class|nonisolated|mutating|final|override|"
    r"convenience)\s+)*)"
    r"(?:func|var|let)\s+([a-z_]\w*)"
)
MEMBER_DECLARATION_RE = re.compile(r"\b(?:func|var|let|case)\s+([a-z_]\w*)")


def declared_types(directory: str) -> dict[str, str]:
    """Type name -> repo-relative file, for every non-private type
    declared under `directory`."""
    names: dict[str, str] = {}
    root = ROOT / directory
    if not root.is_dir():
        return names
    for path in sorted(root.rglob("*.swift")):
        for line in path.read_text(encoding="utf-8").splitlines():
            match = TYPE_DECLARATION_RE.match(line)
            if not match or "private" in match.group(1):
                continue
            names.setdefault(match.group(2), str(path.relative_to(ROOT)))
    return names


def names_pattern(names: dict[str, str]) -> re.Pattern[str] | None:
    if not names:
        return None
    alternatives = "|".join(sorted(map(re.escape, names), key=len, reverse=True))
    return re.compile(rf"\b({alternatives})\b")


def upward_dependency_targets() -> list[tuple[tuple[str, ...], dict[str, str], re.Pattern[str] | None]]:
    """(scanned directories, forbidden names, pattern) pairs."""
    view_types = declared_types(VIEWS_DIR)
    view_model_types = declared_types(VIEW_MODELS_DIR)
    design_types = declared_types(DESIGN_SYSTEM_DIR)
    upper_types = {**design_types, **view_model_types, **view_types}
    presentation_types = {**design_types, **view_types}
    screen_types = {**view_model_types, **view_types}
    return [
        (LOWER_LAYER_DIRS, upper_types, names_pattern(upper_types)),
        ((VIEW_MODELS_DIR,), presentation_types, names_pattern(presentation_types)),
        ((DESIGN_SYSTEM_DIR,), screen_types, names_pattern(screen_types)),
    ]


def top_level_layer_types(directories: list[str]) -> dict[str, str]:
    """Type name -> repo-relative file, for every non-private top-level type
    declared under exactly one of `directories`. A name declared in two of
    them says nothing about which one a use means, so it is left out."""
    owners: dict[str, set[str]] = {}
    files: dict[str, str] = {}
    for directory in directories:
        root = ROOT / directory
        if not root.is_dir():
            continue
        for path in sorted(root.rglob("*.swift")):
            for line in path.read_text(encoding="utf-8").splitlines():
                match = TOP_LEVEL_DECLARATION_RE.match(line)
                if not match or "private" in match.group(1):
                    continue
                owners.setdefault(match.group(2), set()).add(directory)
                files.setdefault(match.group(2), str(path.relative_to(ROOT)))
    return {name: files[name] for name, layers in owners.items() if len(layers) == 1}


def lower_layer_targets(
    forbidden: dict[str, tuple[str, ...]] = LOWER_LAYER_FORBIDDEN,
) -> list[tuple[tuple[str, ...], dict[str, str], re.Pattern[str] | None]]:
    """(scanned directory, forbidden names, pattern) for each lower layer."""
    layers = sorted({*forbidden, *(layer for targets in forbidden.values() for layer in targets)})
    types = top_level_layer_types(layers)
    targets = []
    for scanned, upper in forbidden.items():
        names = {name: path for name, path in types.items() if path.startswith(upper)}
        targets.append(((scanned,), names, names_pattern(names)))
    return targets


def extension_member_forbidden() -> dict[str, tuple[str, ...]]:
    """Scanned layer -> layers whose extension members it may not use: the
    union of the two type rules' directions."""
    forbidden = {layer: set(upper) for layer, upper in LOWER_LAYER_FORBIDDEN.items()}
    for layer in LOWER_LAYER_DIRS:
        forbidden.setdefault(layer, set()).update((VIEW_MODELS_DIR, VIEWS_DIR, DESIGN_SYSTEM_DIR))
    forbidden[VIEW_MODELS_DIR] = {VIEWS_DIR, DESIGN_SYSTEM_DIR}
    forbidden[DESIGN_SYSTEM_DIR] = {VIEW_MODELS_DIR, VIEWS_DIR}
    return {layer: tuple(sorted(upper)) for layer, upper in forbidden.items()}


def _code(line: str) -> str:
    return STRING_LITERAL_RE.sub('""', line.split("//", 1)[0])


def extension_members(directories: list[str]) -> dict[str, str]:
    """Member name -> repo-relative file, for every non-private member a
    top-level extension declares directly under one of `directories`, whose
    name is declared nowhere else in `MEMBER_NAME_ROOTS`."""
    counts: dict[str, int] = {}
    for root_name in MEMBER_NAME_ROOTS:
        root = ROOT / root_name
        if not root.is_dir():
            continue
        for path in root.rglob("*.swift"):
            if any(part in EXCLUDED_DIR_PARTS or part == "Tests" for part in path.parts):
                continue
            for match in MEMBER_DECLARATION_RE.finditer(_code_text(path)):
                counts[match.group(1)] = counts.get(match.group(1), 0) + 1
    members: dict[str, str] = {}
    for directory in directories:
        root = ROOT / directory
        if not root.is_dir():
            continue
        for path in sorted(root.rglob("*.swift")):
            depth = 0
            in_extension = False
            for line in path.read_text(encoding="utf-8").splitlines():
                if depth == 0:
                    in_extension = bool(EXTENSION_RE.match(line))
                elif depth == 1 and in_extension:
                    match = EXTENSION_MEMBER_RE.match(line)
                    if match and "private" not in match.group(1) and counts.get(match.group(2)) == 1:
                        members[match.group(2)] = str(path.relative_to(ROOT))
                code = _code(line)
                depth += code.count("{") - code.count("}")
    return members


def _code_text(path: Path) -> str:
    return "\n".join(_code(line) for line in path.read_text(encoding="utf-8", errors="ignore").splitlines())


def extension_member_targets(
    forbidden: dict[str, tuple[str, ...]] | None = None,
) -> list[tuple[tuple[str, ...], dict[str, str], re.Pattern[str] | None]]:
    """(scanned directory, forbidden member names, `.name` pattern) per layer."""
    forbidden = forbidden if forbidden is not None else extension_member_forbidden()
    layers = sorted({*forbidden, *(layer for targets in forbidden.values() for layer in targets)})
    members = extension_members(layers)
    targets = []
    for scanned, upper in forbidden.items():
        names = {name: path for name, path in members.items() if path.startswith(upper)}
        pattern = None
        if names:
            alternatives = "|".join(sorted(map(re.escape, names), key=len, reverse=True))
            pattern = re.compile(rf"\.({alternatives})\b")
        targets.append(((scanned,), names, pattern))
    return targets


def iter_source_files() -> list[Path]:
    files: list[Path] = []
    for root in SOURCE_ROOTS:
        if not root.is_dir():
            continue
        for path in root.rglob("*.swift"):
            if any(part in EXCLUDED_DIR_PARTS for part in path.parts):
                continue
            files.append(path)
    return sorted(files)


def load_baseline() -> dict[str, set[tuple[str, str]]]:
    """check name -> set of (relative path, stripped line content)."""
    baseline: dict[str, set[tuple[str, str]]] = {name: set() for name in BASELINE_CHECKS}
    if not BASELINE_PATH.is_file():
        return baseline
    for raw_line in BASELINE_PATH.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        check_name, _, rest = line.partition("|")
        rel_path, _, content = rest.partition("|")
        if check_name not in baseline:
            continue
        baseline[check_name].add((rel_path, content))
    return baseline


def main() -> int:
    baseline = load_baseline()
    violations: list[str] = []
    matched_baseline: set[tuple[str, str, str]] = set()
    layer_targets = [
        (UPWARD_DEPENDENCY, UPWARD_DEPENDENCY_DESCRIPTION, upward_dependency_targets()),
        (LOWER_LAYER_DEPENDENCY, LOWER_LAYER_DEPENDENCY_DESCRIPTION, lower_layer_targets()),
        (EXTENSION_MEMBER_DEPENDENCY, EXTENSION_MEMBER_DEPENDENCY_DESCRIPTION, extension_member_targets()),
    ]

    for path in iter_source_files():
        rel_path = str(path.relative_to(ROOT))
        try:
            lines = path.read_text(encoding="utf-8").splitlines()
        except UnicodeDecodeError:
            continue
        # An allow comment may sit on the flagged line itself (a trailing
        # comment) or on the line immediately above it (the same shape as
        # this codebase's `// swiftlint:disable:next` convention, needed for
        # a call whose own line is already long).
        allow_by_line: dict[int, str] = {}
        for line_number, line in enumerate(lines, start=1):
            allow_match = ALLOW_COMMENT_RE.search(line)
            if allow_match:
                allow_by_line[line_number] = allow_match.group(1)

        for line_number, line in enumerate(lines, start=1):
            allowed_checks = {
                allow_by_line.get(line_number),
                allow_by_line.get(line_number - 1),
            }
            # Match only the code portion, not a trailing/whole-line `//`
            # comment — a doc comment that merely *mentions* one of these
            # patterns (e.g. ModelContext+Save.swift's own header explaining
            # the anti-pattern it replaces) is not an instance of it.
            code_part = line.split("//", 1)[0]
            stripped = line.strip()

            def report(check: str, description: str) -> None:
                if check in allowed_checks:
                    return
                if (rel_path, stripped) in baseline[check]:
                    matched_baseline.add((check, rel_path, stripped))
                    return
                violations.append(
                    f"::error file={rel_path},line={line_number}::"
                    f"[{check}] {description}"
                )

            for rule in RULES:
                if rule.applies_to(rel_path) and rule.pattern.search(code_part):
                    report(rule.name, rule.description)

            # Names inside string literals (log text, identifiers) are not
            # dependencies, so they are blanked before this match only.
            code_without_strings = STRING_LITERAL_RE.sub('""', code_part)
            for check, description, targets in layer_targets:
                for directories, names, pattern in targets:
                    if pattern is None or not rel_path.startswith(directories):
                        continue
                    match = pattern.search(code_without_strings)
                    if match:
                        report(check, description.format(
                            name=match.group(1), declared_in=names[match.group(1)]
                        ))

    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from check_operation_registry import check as check_operation_registry

    from check_debug_only_types import check as check_debug_only_types

    violations.extend(check_operation_registry())
    violations.extend(check_debug_only_types())

    stale: list[str] = []
    for rule_name, entries in baseline.items():
        for rel_path, content in sorted(entries):
            if (rule_name, rel_path, content) not in matched_baseline:
                stale.append(
                    f"::error file={BASELINE_PATH.relative_to(ROOT)}::"
                    f"[{rule_name}] stale baseline entry for {rel_path}: the "
                    f"line no longer exists; remove it so the exemption "
                    f"does not outlive the code it covered: {content}"
                )

    for check in BASELINE_CHECKS:
        print(f"static policy baseline [{check}]: {len(baseline[check])} baseline entries")

    if violations or stale:
        for violation in violations + stale:
            print(violation)
        print(
            f"\nstatic policy check failed with {len(violations)} new "
            f"violation(s) and {len(stale)} stale baseline entries. Fix "
            "the code, or if this is a deliberate, reviewed exception, add "
            "it to Tools/static_policy_baseline.txt or annotate the line "
            "with `// static-policy:allow <check>`; delete baseline entries "
            "whose line is gone.",
            file=sys.stderr,
        )
        return 1

    print("Static policy check passed: no new violations.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
