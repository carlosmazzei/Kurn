"""Runs a harness process and answers the model requests it writes, as `LineModel` defines them.

The harness decides; a generator only generates. A generator is any object with `turn(request) -> reply`, `cost()` and
`close()`, so another vendor is another class and nothing here changes.
"""
import json
import subprocess
from pathlib import Path


def drive(command, generator, log=None):
    """The harness's outcome, with what the generator says it cost (None when it cannot tell)."""
    harness = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    trace = []
    try:
        for line in harness.stdout:
            message = json.loads(line)
            if "failure" in message:
                raise RuntimeError(message["failure"])
            if "outcome" in message:
                return {**message["outcome"], "cost": generator.cost()}
            reply = generator.turn(message)
            trace += [message, reply]
            harness.stdin.write(json.dumps(reply) + "\n")
            harness.stdin.flush()
        raise RuntimeError(f"the harness exited with {harness.wait()}")
    finally:
        generator.close()
        if harness.poll() is None:
            harness.kill()
        harness.wait()
        harness.stdin.close()
        harness.stdout.close()
        if log:
            Path(log).write_text(json.dumps(trace, ensure_ascii=False), encoding="utf-8")
