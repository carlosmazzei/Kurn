"""Copies the app's own chat tools, prompts and Ask grading out of this checkout into the package beside it.

Nothing is rewritten: whole files, or the part of a file between two markers when the rest needs SwiftData or the network.
A marker that no longer exists stops the script with its text, so a stale copy is never evaluated.
"""
import re
import shutil
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
APP, EVAL = HERE / "Sources/Kurn", HERE / "Sources/asklocal/Generated"
TOOLS = ROOT / "Kurn/Application/Agent/Tools"
HARNESS = "Kurn/Application/Agent/HarnessChatService.swift"
KNOWLEDGE = "Kurn/Application/Knowledge/"
RUNNER = "KurnTests/Support/KnowledgeAskEval/KnowledgeAskEvalRunner"
WHOLE = [
    "Kurn/Application/Agent/ChatKnowledgeBrief.swift", KNOWLEDGE + "KnowledgeBrowserRead.swift",
    KNOWLEDGE + "KnowledgeWikiProjectionTypes.swift", KNOWLEDGE + "KnowledgeEntityResolutionTypes.swift",
    KNOWLEDGE + "MeetingKnowledgeClaimPresentation.swift", "Kurn/Models/AIProvider.swift",
    "Kurn/Models/CompatibleVendor.swift",
    "Kurn/Models/SummaryTemplate.swift", "Kurn/Providers/SummaryPrompt.swift", "Kurn/Models/ChatMessage.swift",
    KNOWLEDGE + "KnowledgeExtractionPrompt.swift", KNOWLEDGE + "KnowledgeExtractionService.swift",
    "Kurn/Infrastructure/Extensions/Error+LogCode.swift",
]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def at(text, marker, start=0):
    found = text.find(marker, start)
    if found < 0:
        raise SystemExit(f"sync: marker not found, the app's source moved: {marker!r}")
    return found


def between(text, first, last=None):
    start = at(text, first)
    return text[start:at(text, last, start)] if last else text[start:]


def without(text, first, last):
    start = at(text, first)
    return text[:start] + text[at(text, last, start):]


def declaration(text, first):
    return between(text, first, "\n}\n") + "\n}\n"


def main():
    for folder in (APP, EVAL):
        shutil.rmtree(folder, ignore_errors=True)
        folder.mkdir(parents=True)
    for source in sorted(TOOLS.glob("*.swift")):
        if source.name == "ChatKnowledgeLibraryTools.swift":
            continue
        text = source.read_text(encoding="utf-8")
        if source.name == "ChatKnowledgeTools.swift":
            text = without(text, "    @MainActor\n    init(coordinator:", "    init(read: @escaping")
        (APP / source.name).write_text(text, encoding="utf-8")
    for path in WHOLE:
        (APP / Path(path).name).write_text(read(path), encoding="utf-8")
    service = APP / "KnowledgeExtractionService.swift"
    service.write_text("import AppLog\n" + service.read_text(encoding="utf-8"), encoding="utf-8")
    (APP / "HarnessPrompt.swift").write_text(
        "import AgentHarness\nimport Foundation\nimport KurnCore\n\nenum HarnessChatService {\n"
        + between(read(HARNESS), "    static func system(artifacts:"), encoding="utf-8")
    (APP / "Types.swift").write_text(
        "import CryptoKit\nimport Foundation\nimport KurnCore\nimport KurnKnowledge\n\n"
        + declaration(read(KNOWLEDGE + "KnowledgeStore+Maintenance.swift"), "struct KnowledgeCoverageRead")
        + declaration(read("Kurn/Models/KnowledgeTranscriptRevision.swift"), "struct KnowledgeTranscriptRevision")
        + "struct ChatKnowledgeLibrary: Sendable {}\n"
        + "enum FoundationModelsProvider { static func clampedOutputTokens(_ tokens: Int) -> Int { min(tokens, 1_024) } }\n"
        + "enum KeychainKey: String { case openAI, anthropic, google, groq, openRouter, elevenLabs }\n", encoding="utf-8")
    llm, policy = read("Kurn/Providers/LLMProvider.swift"), read("Kurn/Providers/ProviderHTTPPolicy.swift")
    budgets = [line for line in policy.splitlines() if re.match(
        r" +static let (summaryTimeout|chatTimeout|chatMaxOutputTokens|documentMaxOutputTokens)\b", line)]
    if len(budgets) != 4:
        raise SystemExit("sync: the request budgets of ProviderHTTPPolicy.swift moved")
    (APP / "LLMProvider.swift").write_text(
        without(llm, "/// A vendor's speech-to-text route", "/// A vendor's text-generation route").replace(
            "import KurnCore\n", "import AgentHarness\nimport KurnCore\n", 1)
        + "\nenum LLMHTTP {\n" + "\n".join(budgets) + "\n"
        + between(policy, "    static func tableOutputBudget", "\n    }\n") + "\n    }\n}\n", encoding="utf-8")
    for path in ("KnowledgeAskEval/KnowledgeAskEvalExtraction.swift", "KnowledgeIdentityEval/KnowledgeIdentityEvalRunner.swift"):
        (EVAL / Path(path).name).write_text(read("KurnTests/Support/" + path), encoding="utf-8")
    (EVAL / "Fixture.swift").write_text(
        read("KurnTests/Support/KnowledgeAskEval/KnowledgeAskEvalFixture.swift"), encoding="utf-8")
    judge, runner = read(RUNNER + "+Judge.swift"), read(RUNNER + ".swift")
    (EVAL / "Judge.swift").write_text(
        "import AgentHarness\nimport Foundation\nimport KurnCore\nimport KurnKnowledge\n@testable import Kurn\n\n"
        "enum KnowledgeAskEvalRunner {\n"
        + between(judge, "    static let judgeInstructions", "    func grade(")
        + between(runner, "    struct Verdict:", "\n    let model: any AgentModel")
        + between(runner, "    static let maximumTranscriptCharacters", "\n    static func transcriptFits")
        + between(runner, "    static func knowledgeSource(", "    /// `tool` unchanged")
        + "}\n", encoding="utf-8")
    print("synced")


if __name__ == "__main__":
    main()
