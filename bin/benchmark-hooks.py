#!/usr/bin/env python3
"""Opt-in process-level benchmark for the managed shell hooks."""

import argparse
import json
import os
import platform
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path


HOOKS = {
    "claude-branch": "bin/claude-hooks/branch-gate.sh",
    "claude-account": "bin/claude-hooks/account-gate.sh",
    "claude-irreversible": "bin/claude-hooks/irreversible-gate.sh",
    "claude-outward": "bin/claude-hooks/outward-gate.sh",
    "codex": "bin/codex-hooks/codex-gate.sh",
}
PAYLOAD = {"tool_name": "Bash", "tool_input": {"command": "git status --short"}}
TIMEOUT_SECONDS = 10


def run_hook(path, payload, env, cwd, bash_path, timeout=TIMEOUT_SECONDS):
    start = time.perf_counter_ns()
    try:
        result = subprocess.run(
            [str(bash_path), str(path)],
            input=json.dumps(payload),
            text=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            env=env,
            cwd=cwd,
            check=False,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as error:
        raise RuntimeError(f"hook {path.name} timed out after {timeout:g}s") from error
    elapsed = time.perf_counter_ns() - start
    if result.returncode != 0:
        raise RuntimeError(f"hook {path.name} exited {result.returncode}")
    return elapsed


def measure(root, samples, home):
    env = {
        "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
        "HOME": str(home),
        "GIT_CONFIG_NOSYSTEM": "1",
    }
    env["GIT_CONFIG_GLOBAL"] = str(home / "gitconfig")
    bash_path = shutil.which("bash", path=env["PATH"])
    if not bash_path:
        raise RuntimeError("bash was not found on PATH")
    fixture = home / "repo"
    fixture.mkdir(exist_ok=True)
    subprocess.run(["git", "init", "-q", str(fixture)], check=True, env=env)
    hooks = {}
    for name, relative in HOOKS.items():
        path = root / relative
        if not path.is_file():
            raise RuntimeError(f"hook not found: {relative}")
        payload = {**PAYLOAD, "cwd": str(fixture)}
        values = [run_hook(path, payload, env, fixture, bash_path) for _ in range(samples)]
        hooks[name] = {
            "samples": samples,
            "elapsed_ms": [round(value / 1_000_000, 3) for value in values],
            "median_ms": round(statistics.median(values) / 1_000_000, 3),
            "mean_ms": round(statistics.mean(values) / 1_000_000, 3),
        }
    revision = subprocess.run(
        ["git", "-C", str(root), "rev-parse", "HEAD"],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=False,
        env=env,
    )
    shell = subprocess.run(
        [bash_path, "--version"],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=False,
        env=env,
    )
    dirty = subprocess.run(
        ["git", "-C", str(root), "status", "--porcelain", "--untracked-files=all"],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=False,
        env=env,
    )
    return {
        "schema": "agent-harness-hook-benchmark-v1",
        "baseline_revision": revision.stdout.strip() if revision.returncode == 0 else "unavailable",
        "source_dirty": dirty.returncode != 0 or bool(dirty.stdout.strip()),
        "platform": platform.platform(),
        "shell": {
            "path": bash_path,
            "version": shell.stdout.splitlines()[0] if shell.returncode == 0 else "unavailable",
        },
        "samples_per_hook": samples,
        "workload": PAYLOAD,
        "workload_dynamic_fields": {
            "cwd": "fresh temporary Git repository under the benchmark's isolated HOME and Git configuration"
        },
        "measurement": "wall-clock process startup plus hook execution; excludes model and token cost",
        "hooks": hooks,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=int, default=25)
    parser.add_argument("--output", type=Path, help="write JSON here instead of stdout")
    args = parser.parse_args(argv)
    if not 1 <= args.samples <= 1000:
        parser.error("--samples must be between 1 and 1000")
    root = Path(__file__).resolve().parent.parent
    try:
        with tempfile.TemporaryDirectory(prefix="agent-harness-bench-") as tmp:
            result = measure(root, args.samples, Path(tmp))
        rendered = json.dumps(result, indent=2) + "\n"
        if args.output:
            args.output.write_text(rendered, encoding="utf-8")
        else:
            sys.stdout.write(rendered)
    except (OSError, RuntimeError) as error:
        print(f"benchmark error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
