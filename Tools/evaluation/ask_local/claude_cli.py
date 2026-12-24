"""The `claude` command line as a generator, so a run counts against the plan it is signed in to and needs no API key.

The command line insists on running its own tool loop, so its tools are served from here: a call it makes waits until the
harness, which saw the same call in the model's message, has run it and sent the result with its next request.
Run as a script, this file is the pipe between the command line's tool server process and the one that owns the run.
"""
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

PREFIX = "mcp__kurn__"
ENVIRONMENT = {**os.environ, "ENABLE_TOOL_SEARCH": "false", "MCP_TIMEOUT": "60000"}


def command(model, folder, system):
    """The command line stripped to a model: no built-in tool, setting, memory or project file reaches it."""
    path = Path(folder, "system.txt")
    path.write_text(system, encoding="utf-8")
    Path(folder, "empty").mkdir()
    return ["claude", "-p", "--model", model, "--system-prompt-file", str(path), "--tools", "", "--setting-sources", "",
            "--strict-mcp-config", "--disable-slash-commands", "--no-session-persistence"]


# The app sends neither thinking nor effort, so a model works at the API's default; the command line has defaults of its own.
API_EFFORT = {"claude-sonnet-5-5": "high"}


def generate(prompt, system, model, limits=None, effort=None):
    """One reply without tools: `result` and `total_cost_usd` are what a caller reads."""
    with tempfile.TemporaryDirectory() as folder:
        done = subprocess.run([*command(model, folder, system), *(["--effort", effort] if effort else []),
                               "--output-format", "json"], input=prompt, text=True,
                              capture_output=True, cwd=Path(folder, "empty"), env={**ENVIRONMENT, **(limits or {})}, timeout=900)
    try:
        reply = json.loads(done.stdout)
    except ValueError:
        raise RuntimeError(f"exit={done.returncode} {done.stdout[-300:]} {done.stderr[-300:]}") from None
    if reply.get("is_error"):
        raise RuntimeError(str(reply.get("result") or reply.get("subtype"))[:300])
    return reply


class Completions:
    """A generator for requests that are one completion each, thinking and limited as in the app."""

    def __init__(self, model):
        self.model, self.spent = model, 0

    def turn(self, request):
        limit = int(request["maxOutputTokens"])
        try:
            reply = generate(request["user"], request["system"], self.model, {"CLAUDE_CODE_MAX_OUTPUT_TOKENS": str(limit)},
                             API_EFFORT.get(self.model, "medium"))
        except RuntimeError as error:
            if "output token maximum" in str(error):
                return {"truncated": True}
            raise
        self.spent += reply.get("total_cost_usd", 0)
        usage = reply.get("usage", {})
        # The command line goes on after a cut reply; the app cannot, and thinking counts toward its limit.
        if usage.get("output_tokens", 0) > limit:
            return {"truncated": True}
        read = sum(usage.get(k, 0) for k in ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))
        return {"text": reply["result"], "input": read, "output": usage.get("output_tokens", 0)}

    def cost(self):
        return self.spent

    def close(self):
        pass


class ToolServer:
    """A Model Context Protocol server whose calls are answered by `settle`, matched by the model's own call ID."""

    def __init__(self, folder, tools):
        self.tools, self.path = tools, str(Path(folder, "tools.sock"))
        self.waiting, self.results, self.lock = {}, {}, threading.Lock()
        self.stream = None
        self.listener = socket.socket(socket.AF_UNIX)
        self.listener.bind(self.path)
        self.listener.listen(1)
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        try:
            connection, _ = self.listener.accept()
            with connection, connection.makefile("rw", encoding="utf-8") as self.stream:
                for line in self.stream:
                    message = json.loads(line)
                    if "id" in message:
                        self.answer(message)
        except (OSError, ValueError):
            pass  # the command line went away with its run

    def answer(self, message):
        method, parameters = message["method"], message.get("params") or {}
        if method == "initialize":
            self.reply(message["id"], {"protocolVersion": parameters["protocolVersion"], "capabilities": {"tools": {}},
                                       "serverInfo": {"name": "kurn", "version": "1"}})
        elif method == "tools/list":
            self.reply(message["id"], {"tools": self.tools})
        elif method == "tools/call":
            with self.lock:
                self.waiting[parameters["_meta"]["claudecode/toolUseId"]] = message["id"]
            self.flush()
        else:
            self.reply(message["id"], {})

    def settle(self, results):
        with self.lock:
            self.results.update({result["id"]: result for result in results})
        self.flush()

    def flush(self):
        with self.lock:
            ready = [(self.waiting.pop(call), self.results.pop(call)) for call in list(self.waiting) if call in self.results]
        for rpc, result in ready:
            self.reply(rpc, {"content": [{"type": "text", "text": result["content"]}], "isError": result["failed"]})

    def reply(self, rpc, result):
        with self.lock:
            self.stream.write(json.dumps({"jsonrpc": "2.0", "id": rpc, "result": result}) + "\n")
            self.stream.flush()

    def close(self):
        self.listener.close()


def next_message(stream):
    """The model's next complete message as a `LineModel` reply; an end of the run before one is an error."""
    text, calls, usage, stop = "", [], {}, None
    for line in stream:
        event = json.loads(line)
        kind = event.get("type")
        if kind == "stream_event":
            kind, event = event["event"]["type"], event["event"]
        if kind == "assistant":
            for block in event["message"]["content"]:
                if block["type"] == "text":
                    text += block["text"]
                elif block["type"] == "tool_use":
                    calls.append({"id": block["id"], "name": block["name"].removeprefix(PREFIX), "input": block["input"]})
        elif kind == "message_delta":
            usage, stop = event["usage"], event["delta"]["stop_reason"]
        elif kind == "message_stop":
            read, written = usage.get("cache_read_input_tokens") or 0, usage.get("cache_creation_input_tokens") or 0
            return {"text": text, "calls": calls, "stop": stop, "input": usage.get("input_tokens", 0) + read + written,
                    "output": usage.get("output_tokens", 0), "cacheRead": read, "cacheWrite": written}
        elif kind == "result":
            return {"error": str(event.get("result") or event.get("subtype"))[:300]}
    return {"error": "the command line ended without a message"}


class ClaudeCLI:
    """One conversation of the command line, a turn at a time."""

    def __init__(self, model):
        self.model, self.system, self.server, self.process, self.stop = model, "", None, None, None
        self.folder = tempfile.TemporaryDirectory()

    def turn(self, request):
        if self.process is None:
            self.start(request)
        else:
            self.server.settle(self.with_additions(request))
        reply = next_message(self.process.stdout)
        self.stop = reply.get("stop")
        return reply

    def with_additions(self, request):
        """A running command line reads nothing but tool results, so what else the harness says rides on the last one."""
        added = list(request["user"])
        system = request.get("system", self.system)
        if system != self.system:
            if not system.startswith(self.system):
                raise RuntimeError("the system prompt was rewritten, which a running command line cannot take")
            added.append(system.removeprefix(self.system).strip())
            self.system = system
        results = request["results"]
        if not added:
            return results
        if not results:
            raise RuntimeError("the harness added a message with no tool result to carry it")
        return [*results[:-1], {**results[-1], "content": "\n\n".join([results[-1]["content"], *added])}]

    def start(self, request):
        self.system = request["system"]
        self.server = ToolServer(self.folder.name, request["tools"])
        pipe = {"command": sys.executable, "args": [os.path.abspath(__file__), self.server.path]}
        self.process = subprocess.Popen(
            [*command(self.model, self.folder.name, request["system"]), "--mcp-config", json.dumps({"mcpServers": {"kurn": pipe}}),
             "--allowedTools", PREFIX.removesuffix("__"), "--output-format", "stream-json", "--verbose", "--include-partial-messages"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
            cwd=Path(self.folder.name, "empty"), env=ENVIRONMENT)
        self.process.stdin.write("\n\n".join(request["user"]))
        self.process.stdin.close()

    def cost(self):
        """Its own figure, given only when the model ended the run; unknown when the harness stopped it."""
        if self.stop != "end_turn":
            return None
        events = (json.loads(line) for line in self.process.stdout)
        return next((event.get("total_cost_usd") for event in events if event.get("type") == "result"), None)

    def close(self):
        if self.process:
            if self.process.poll() is None:
                self.process.kill()
            self.process.wait()
            self.process.stdout.close()
        if self.server:
            self.server.close()
        self.folder.cleanup()


def pipe(path):
    connection = socket.socket(socket.AF_UNIX)
    connection.connect(path)

    def forward():
        for line in sys.stdin:
            connection.sendall(line.encode("utf-8"))
        connection.shutdown(socket.SHUT_WR)

    threading.Thread(target=forward, daemon=True).start()
    for line in connection.makefile("r", encoding="utf-8"):
        sys.stdout.write(line)
        sys.stdout.flush()


if __name__ == "__main__":
    pipe(sys.argv[1])
