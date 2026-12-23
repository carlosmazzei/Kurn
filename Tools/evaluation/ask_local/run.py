"""One local Ask evaluation: the app's tools and prompts, answered and judged through the `claude` CLI. See README.md."""
import argparse
import concurrent.futures as futures
import json
import os
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BINARY = str(HERE / ".build/debug/asklocal")
ENVIRONMENT = {**os.environ, "ENABLE_TOOL_SEARCH": "false", "MCP_TIMEOUT": "60000"}


def tool(*arguments):
    return subprocess.run([BINARY, *map(str, arguments)], capture_output=True, text=True, check=True).stdout


def claude(prompt, system, model, server=None, turns=None):
    """One headless call that sees only this prompt: no built-in tool, setting, memory or project file."""
    with tempfile.TemporaryDirectory() as folder:
        system_file = Path(folder, "system.txt")
        system_file.write_text(system, encoding="utf-8")
        empty = Path(folder, "empty")
        empty.mkdir()
        command = ["claude", "-p", "--model", model, "--system-prompt-file", str(system_file), "--tools", "",
                   "--setting-sources", "", "--strict-mcp-config", "--disable-slash-commands",
                   "--no-session-persistence", "--output-format", "json"]
        if server:
            command += ["--mcp-config", json.dumps({"mcpServers": {"kurn": server}}), "--allowedTools", "mcp__kurn"]
        if turns:
            command += ["--max-turns", str(turns)]
        done = subprocess.run(command, input=prompt, capture_output=True, text=True, cwd=empty, env=ENVIRONMENT, timeout=560)
    try:
        reply = json.loads(done.stdout)
    except ValueError:
        raise RuntimeError(f"exit={done.returncode} {done.stdout[-300:]} {done.stderr[-300:]}") from None
    if reply.get("is_error"):
        raise RuntimeError(str(reply.get("result") or reply.get("subtype"))[:300])
    return reply


def load(path):
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False), encoding="utf-8")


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
    for title, reply in finished(pool, [(s["title"], lambda s=s: claude(s["user"], s["system"], options.model)) for s in todo]):
        kept[title], cost["summary/" + title] = reply["result"], reply.get("total_cost_usd", 0)
        save(path, kept)
        save(costs, cost)
    print(len(kept), "summaries")


def ask(options, question, variant):
    written, log = options.out / "summaries.json", options.out / f"logs/{variant}-{question}.json"
    made = json.loads(tool("setup", options.corpus, question, variant, written))
    server = {"command": BINARY, "args": ["serve", str(options.corpus), question, variant, str(written), str(log)]}
    reply = claude(made["prompt"], made["system"], options.model, server, int(made["maxTurns"]))
    run, usage = load(log), reply["usage"]
    documents = [f"# {d['title']}\n\n{d['markdown']}" for d in run["documents"]]
    return {
        "question": question, "variant": variant, "text": "\n\n".join(filter(None, [reply["result"], *documents])),
        "tools": [c["name"] + ("!" if c["failed"] else "") for c in run["calls"]],
        "input": sum(usage.get(k, 0) for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens")),
        "output": usage["output_tokens"], "cost": reply.get("total_cost_usd"), "documents": len(documents), "model": options.model,
    }


def answer(options, pool, plan):
    path = options.out / "answers.jsonl"
    rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()] if path.exists() else []
    have = {(row["question"], row["variant"]) for row in rows}
    todo = [(q["id"], v) for q in plan["questions"] for v in options.variants.split(",") if (q["id"], v) not in have]
    with path.open("a", encoding="utf-8") as out:
        for _, row in finished(pool, [(key, lambda key=key: ask(options, *key)) for key in todo]):
            out.write(json.dumps(row, ensure_ascii=False) + "\n")
            out.flush()
            print(row["variant"], row["question"], len(row["tools"]), "calls", row["input"], "tokens in", flush=True)


def judge(options, pool, _):
    kept, costs = options.out / "verdicts.json", options.out / "cost.json"
    verdicts, cost = load(kept), load(costs)

    def grade():
        lines = tool("grade", options.corpus, options.out / "answers.jsonl", kept, options.judge).splitlines()
        return [json.loads(line) for line in lines]

    needed = [row for row in grade() if "needs" in row]
    for key, reply in finished(pool, [(r["needs"], lambda r=r: claude(r["prompt"], r["system"], options.judge)) for r in needed]):
        verdicts[key], cost["judge/" + key] = reply["result"], reply.get("total_cost_usd", 0)
        save(kept, verdicts)
        save(costs, cost)
    rows = grade()
    results = [json.dumps(row, ensure_ascii=False) + "\n" for row in rows if "result" in row]
    (options.out / "results.jsonl").write_text("".join(results), encoding="utf-8")
    print(len(results), "graded; no readable verdict:", [row["needs"] for row in rows if "needs" in row])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("step", choices=["summaries", "answer", "judge", "all"])
    parser.add_argument("--corpus", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--model", required=True, help="writes the summaries and the answers")
    parser.add_argument("--judge", required=True)
    parser.add_argument("--limit", type=int, default=20)
    parser.add_argument("--variants", default="sources,knowledge_plus_sources")
    parser.add_argument("--jobs", type=int, default=6)
    options = parser.parse_args()
    unknown = set(options.variants.split(",")) - {"sources", "knowledge_plus_sources"}
    if unknown:
        parser.error(f"unknown variant: {', '.join(sorted(unknown))}")
    options.corpus, options.out = options.corpus.resolve(), options.out.resolve()
    (options.out / "logs").mkdir(parents=True, exist_ok=True)
    plan = json.loads(tool("plan", options.corpus, options.limit))
    steps = {"summaries": summaries, "answer": answer, "judge": judge}
    with futures.ThreadPoolExecutor(options.jobs) as pool:
        for name in steps if options.step == "all" else [options.step]:
            steps[name](options, pool, plan)


if __name__ == "__main__":
    main()
