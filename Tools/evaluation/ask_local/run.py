"""One local Ask evaluation: the app's tools and prompts, answered and judged through AgentHarness and the `claude` CLI. See README.md."""
import argparse
import concurrent.futures as futures
import hashlib
import json
import subprocess
from pathlib import Path

from channel import drive
from claude_cli import ClaudeCLI, Completions, generate

HERE = Path(__file__).resolve().parent
BINARY = str(HERE / ".build/debug/asklocal")
# knowledge_plus_sources over what the app's extraction found in the same meetings instead of over the golden claims.
EXTRACTED = "extracted_plus_sources"


def tool(*arguments):
    return subprocess.run([BINARY, *map(str, arguments)], capture_output=True, text=True, check=True).stdout


def load(path):
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False), encoding="utf-8")


def half(question):
    return ("tune", "check")[hashlib.sha256(question.encode()).digest()[0] % 2]


def finished(pool, jobs):
    """Each finished job's key and reply; a failed one is printed and left for the next run."""
    running = {pool.submit(work): key for key, work in jobs}
    for job in futures.as_completed(running):
        try:
            yield running[job], job.result()
        except Exception as error:  # noqa: BLE001 - one failed call must not lose the others
            print("FAILED", running[job], error, flush=True)


def summaries(options, pool, plan):
    path, costs = options.out / "summaries.json", options.out / "cost.json"
    kept, cost = load(path), load(costs)
    todo = [s for s in plan["summaries"] if s["title"] not in kept]
    for title, reply in finished(pool, [(s["title"], lambda s=s: generate(s["user"], s["system"], options.model)) for s in todo]):
        kept[title], cost["summary/" + title] = reply["result"], reply.get("total_cost_usd", 0)
        save(path, kept)
        save(costs, cost)
    print(len(kept), "summaries")


def records(options, fixture):
    return options.out / f"extractions/{fixture}.json"


def extract(options, pool, plan):
    """What the app's own extraction holds of each series: its meetings in order, the series side by side."""
    if EXTRACTED not in options.variants.split(","):
        return
    costs, report = options.out / "cost.json", {}
    (options.out / "extractions").mkdir(exist_ok=True)

    def compile_series(name):
        command = [BINARY, "extract", str(options.corpus), name, options.extractor, str(records(options, name))]
        return drive(command, Completions(options.extractor), options.out / f"logs/extraction-{name}.json")

    for name, made in finished(pool, [(n, lambda n=n: compile_series(n)) for n in sorted({q["fixture"] for q in plan["questions"]})]):
        report[name] = made["lines"]
        cost = load(costs)
        cost["extraction/" + name] = cost.get("extraction/" + name, 0) + made["cost"]
        save(costs, cost)
        print("\n".join(made["lines"]), "failed:", made["failed"], flush=True)
    save(options.out / "extraction.json", report)


def ask(options, question, variant, fixture):
    command = [BINARY, "ask", str(options.corpus), question, variant, str(options.out / "summaries.json"), options.model,
               str(records(options, fixture)), options.extractor]
    run = drive(command, ClaudeCLI(options.model), options.out / f"logs/{variant}-{question}.json")
    documents = [f"# {d['title']}\n\n{d['markdown']}" for d in run["documents"]]
    return {
        "question": question, "variant": variant, "text": "\n\n".join(filter(None, [run["text"], *documents])),
        "tools": [c["name"] + ("!" if c["failed"] else "") for c in run["calls"]], "stop": run["stop"],
        "input": run["input"], "output": run["output"], "cost": run["cost"], "documents": len(documents), "model": options.model,
    }


def answer(options, pool, plan):
    path = options.out / "answers.jsonl"
    rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()] if path.exists() else []
    have = {(row["question"], row["variant"]) for row in rows}
    todo = [(q["id"], v, q["fixture"]) for q in plan["questions"] for v in options.variants.split(",") if (q["id"], v) not in have]
    with path.open("a", encoding="utf-8") as out:
        for _, row in finished(pool, [(key, lambda key=key: ask(options, *key)) for key in todo]):
            out.write(json.dumps(row, ensure_ascii=False) + "\n")
            out.flush()
            print(row["variant"], row["question"], len(row["tools"]), "calls", row["input"], "tokens in", row["stop"], flush=True)


def judge(options, pool, _):
    kept, costs = options.out / "verdicts.json", options.out / "cost.json"
    verdicts, cost = load(kept), load(costs)

    def grade():
        lines = tool("grade", options.corpus, options.out / "answers.jsonl", kept, options.judge).splitlines()
        return [json.loads(line) for line in lines]

    needed = [row for row in grade() if "needs" in row]
    for key, reply in finished(pool, [(r["needs"], lambda r=r: generate(r["prompt"], r["system"], options.judge)) for r in needed]):
        verdicts[key], cost["judge/" + key] = reply["result"], reply.get("total_cost_usd", 0)
        save(kept, verdicts)
        save(costs, cost)
    rows = grade()
    results = [json.dumps(row, ensure_ascii=False) + "\n" for row in rows if "result" in row]
    (options.out / "results.jsonl").write_text("".join(results), encoding="utf-8")
    print(len(results), "graded; no readable verdict:", [row["needs"] for row in rows if "needs" in row])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("step", choices=["summaries", "extract", "answer", "judge", "all"])
    parser.add_argument("--corpus", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--model", required=True, help="writes the summaries and the answers")
    parser.add_argument("--extractor", help="extracts the claims of extracted_plus_sources; --model when left out")
    parser.add_argument("--judge", required=True)
    parser.add_argument("--limit", type=int, default=20)
    parser.add_argument("--half", choices=["tune", "check"], help="tune a change on one half of the questions, then check it on the other")
    parser.add_argument("--variants", default="sources,knowledge_plus_sources")
    parser.add_argument("--jobs", type=int, default=6)
    options = parser.parse_args()
    unknown = set(options.variants.split(",")) - {"sources", "knowledge_plus_sources", EXTRACTED}
    if unknown:
        parser.error(f"unknown variant: {', '.join(sorted(unknown))}")
    options.extractor = options.extractor or options.model
    options.corpus, options.out = options.corpus.resolve(), options.out.resolve()
    (options.out / "logs").mkdir(parents=True, exist_ok=True)
    plan = json.loads(tool("plan", options.corpus, options.limit))
    if options.half:
        plan["questions"] = [q for q in plan["questions"] if half(q["id"]) == options.half]
    steps = {"summaries": summaries, "extract": extract, "answer": answer, "judge": judge}
    with futures.ThreadPoolExecutor(options.jobs) as pool:
        for name in steps if options.step == "all" else [options.step]:
            steps[name](options, pool, plan)


if __name__ == "__main__":
    main()
