"""The local Ask evaluation's channel: a harness process on one side, the command line's tool loop on the other."""

import json
import os
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "evaluation", "ask_local"))

import channel  # noqa: E402
import claude_cli  # noqa: E402
import run  # noqa: E402

# Speaks LineModel's side: one question, runs whatever is called, stops at the first message without a call.
HARNESS = """
    import json, sys
    def ask(line):
        print(json.dumps(line), flush=True)
        return json.loads(input())
    reply = ask({"system": "S", "tools": [{"name": "echo", "description": "", "inputSchema": {}}], "results": [], "user": ["Q"]})
    while reply.get("calls"):
        reply = ask({"user": sys.argv[1:2], **({"system": sys.argv[2]} if sys.argv[2:] else {}), "results": [
            {"id": c["id"], "content": "ran " + c["input"]["word"], "failed": False} for c in reply["calls"]]})
    print(json.dumps({"failure": reply["error"]} if "error" in reply else {"outcome": {"text": reply["text"]}}), flush=True)
"""

# Stands in for `claude`: calls two tools in one message through the server it was configured with, then answers with
# what they returned, in the order they were asked.
CLAUDE = """#!%s
    import json, subprocess, sys
    server = json.loads(sys.argv[sys.argv.index("--mcp-config") + 1])["mcpServers"]["kurn"]
    tools = subprocess.Popen([server["command"], *server["args"]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    def rpc(id, method, params):
        tools.stdin.write(json.dumps({"jsonrpc": "2.0", "id": id, "method": method, "params": params}) + "\\n")
        tools.stdin.flush()
    def say(blocks, stop):
        for block in blocks:
            print(json.dumps({"type": "assistant", "message": {"content": [block]}}))
        usage = {"input_tokens": 1, "cache_read_input_tokens": 10, "output_tokens": 5}
        print(json.dumps({"type": "stream_event", "event": {"type": "message_delta", "usage": usage, "delta": {"stop_reason": stop}}}))
        print(json.dumps({"type": "stream_event", "event": {"type": "message_stop"}}), flush=True)
    question = sys.stdin.read()
    rpc(0, "initialize", {"protocolVersion": "1"}); json.loads(tools.stdout.readline())
    rpc(1, "tools/list", {}); listed = json.loads(tools.stdout.readline())["result"]["tools"]
    say([{"type": "tool_use", "id": w, "name": "mcp__kurn__" + listed[0]["name"], "input": {"word": w}} for w in ("a", "b")], "tool_use")
    answers = {}
    for id, word in ((2, "a"), (3, "b")):
        rpc(id, "tools/call", {"name": "echo", "arguments": {"word": word}, "_meta": {"claudecode/toolUseId": word}})
        reply = json.loads(tools.stdout.readline())
        answers[reply["id"]] = reply["result"]["content"][0]["text"]
    say([{"type": "text", "text": question + ": " + answers[2] + ", " + answers[3]}], "end_turn")
    print(json.dumps({"type": "result", "total_cost_usd": 0.5}))
""" % sys.executable


class AskLocalTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.harness = self.write("harness.py", HARNESS)

    def write(self, name, text):
        path = self.folder / name
        first, _, rest = text.partition("\n")
        path.write_text(first + "\n" + textwrap.dedent(rest), encoding="utf-8")
        path.chmod(0o755)
        return str(path)

    def run_with_fake_claude(self, *extra):
        self.write("claude", CLAUDE)
        environment = {**claude_cli.ENVIRONMENT, "PATH": f"{self.folder}{os.pathsep}{os.environ['PATH']}"}
        with mock.patch.dict(claude_cli.ENVIRONMENT, environment), mock.patch.dict(os.environ, environment):
            return channel.drive([sys.executable, self.harness, *extra], claude_cli.ClaudeCLI("m"), self.folder / "log.json")

    def test_the_harness_runs_the_tools_the_command_line_calls(self):
        self.assertEqual(self.run_with_fake_claude(), {"text": "Q: ran a, ran b", "cost": 0.5})
        request, reply, *_ = json.loads((self.folder / "log.json").read_text(encoding="utf-8"))
        self.assertEqual(request["system"], "S")
        self.assertEqual([call["name"] for call in reply["calls"]], ["echo", "echo"])
        self.assertEqual((reply["input"], reply["cacheRead"]), (11, 10))

    def test_what_the_harness_adds_after_a_batch_reaches_the_model(self):
        self.assertEqual(self.run_with_fake_claude("Steer.")["text"], "Q: ran a, ran b\n\nSteer.")
        self.assertEqual(self.run_with_fake_claude("Steer.", "S\nAnswer now.")["text"], "Q: ran a, ran b\n\nSteer.\n\nAnswer now.")
        with self.assertRaises(RuntimeError):
            self.run_with_fake_claude("Steer.", "Another prompt.")

    def test_another_generator_needs_no_change_to_the_channel(self):
        class Fixed:
            closed = False

            def turn(self, request):
                return {"text": "hi " + request["user"][0]}

            def cost(self):
                return None

            def close(self):
                self.closed = True

        generator = Fixed()
        self.assertEqual(channel.drive([sys.executable, self.harness], generator), {"text": "hi Q", "cost": None})
        self.assertTrue(generator.closed)

    def test_a_completion_reports_its_usage_and_a_cut_reply_as_one(self):
        replies = [{"result": "{}", "total_cost_usd": 0.25, "usage": {"input_tokens": 2, "cache_creation_input_tokens": 8, "output_tokens": 3}},
                   {"result": "{}", "total_cost_usd": 0.5, "usage": {"output_tokens": 16385}},
                   RuntimeError("Claude's response exceeded the 16384 output token maximum."), RuntimeError("limit reached")]
        generator, request = claude_cli.Completions("m"), {"system": "S", "user": "U", "maxOutputTokens": 16384.0}
        with mock.patch.object(claude_cli, "generate", side_effect=replies) as generate:
            self.assertEqual(generator.turn(request), {"text": "{}", "input": 10, "output": 3})
            self.assertEqual(generate.call_args.args[3]["CLAUDE_CODE_MAX_OUTPUT_TOKENS"], "16384")
            self.assertEqual(generate.call_args.args[4], "medium")
            self.assertEqual(generator.turn(request), {"truncated": True})
            self.assertEqual(generator.turn(request), {"truncated": True})
            with self.assertRaises(RuntimeError):
                generator.turn(request)
        self.assertEqual(generator.cost(), 0.75)

    def test_a_question_stays_in_the_same_half_in_every_run(self):
        halves = [run.half(f"question-{index}") for index in range(200)]
        self.assertEqual(run.half("en-clinic-move-lease"), "tune")
        self.assertTrue(80 < halves.count("tune") < 120)

    def test_a_run_that_ends_without_a_message_is_an_error_not_an_empty_answer(self):
        refused = json.dumps({"type": "result", "is_error": True, "result": "limit reached"})
        self.assertEqual(claude_cli.next_message([refused]), {"error": "limit reached"})
        self.assertIn("error", claude_cli.next_message([]))


if __name__ == "__main__":
    unittest.main()
