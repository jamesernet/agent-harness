#!/usr/bin/env python3
"""Opt-in process-level benchmark for the managed shell hooks."""

import argparse
import json
import os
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
# A hook run gets TIMEOUT_SECONDS, so a hung hook fails the benchmark fast. The
# setup around the runs (the jq preflight, the fixture git init, and the
# revision, shell and status reads) is not what is measured and gets longer: on a
# macOS CI runner the first /usr/bin/git call, through the xcrun shim, took 16 s
# (#816).
TIMEOUT_SECONDS = 10
SETUP_TIMEOUT_SECONDS = 60


def run_process(label, argv, *, timeout=SETUP_TIMEOUT_SECONDS, allow_failure=False, **kwargs):
    try:
        result = subprocess.run(
            argv,
            text=True,
            stdout=kwargs.pop("stdout", subprocess.PIPE),
            stderr=subprocess.PIPE,
            check=False,
            timeout=timeout,
            **kwargs,
        )
    except subprocess.TimeoutExpired as error:
        raise RuntimeError(f"{label} timed out after {timeout:g}s") from error
    except OSError as error:
        raise RuntimeError(f"{label} could not start: {error}") from error
    if result.returncode != 0 and not allow_failure:
        raise RuntimeError(f"{label} exited {result.returncode}")
    return result


def run_hook(path, payload, env, cwd, bash_path, timeout=TIMEOUT_SECONDS):
    start = time.perf_counter_ns()
    result = run_process(
        f"hook {path.name}", [str(bash_path), str(path)],
        input=json.dumps(payload), stdout=subprocess.DEVNULL,
        env=env, cwd=cwd, timeout=timeout,
    )
    elapsed = time.perf_counter_ns() - start
    if result.stderr:
        raise RuntimeError(
            f"hook {path.name} wrote to stderr; verify hook dependencies on PATH before retrying"
        )
    return elapsed


def measure(root, samples, home):
    env = {
        "PATH": os.pathsep.join(
            part if os.path.isabs(part) else os.path.join(os.getcwd(), part)
            for part in os.environ.get("PATH", "/usr/bin:/bin").split(os.pathsep)
        ),
        "HOME": str(home),
        "GIT_CONFIG_NOSYSTEM": "1",
    }
    env["GIT_CONFIG_GLOBAL"] = str(home / "gitconfig")
    bash_path = shutil.which("bash", path=env["PATH"])
    if not bash_path:
        raise RuntimeError("bash was not found on PATH")
    git_path = shutil.which("git", path=env["PATH"])
    if not git_path:
        raise RuntimeError("git was not found on PATH")
    jq_path = shutil.which("jq", path=env["PATH"])
    if not jq_path:
        raise RuntimeError("jq was not found on PATH")
    parser = run_process(
        "jq preflight", [jq_path, "-er", ".tool_name"],
        input=json.dumps(PAYLOAD), env=env, cwd=home,
    )
    if parser.stdout.strip() != PAYLOAD["tool_name"]:
        raise RuntimeError("jq preflight returned an unexpected payload value")
    fixture = home / "repo"
    fixture.mkdir(exist_ok=True)
    run_process("git init", [git_path, "init", "-q", str(fixture)], env=env, cwd=home)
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
    revision = run_process(
        "git rev-parse", [git_path, "-C", str(root), "rev-parse", "HEAD"],
        env=env, cwd=home, allow_failure=True,
    )
    shell = run_process(
        "bash --version", [bash_path, "--version"],
        env=env, cwd=home, allow_failure=True,
    )
    dirty = run_process(
        "git status", [git_path, "-C", str(root), "status", "--porcelain", "--untracked-files=all"],
        env=env, cwd=home, allow_failure=True,
    )
    system = os.uname()
    return {
        "schema": "agent-harness-hook-benchmark-v1",
        "baseline_revision": revision.stdout.strip() if revision.returncode == 0 else "unavailable",
        "source_dirty": bool(dirty.stdout.strip()) if dirty.returncode == 0 else None,
        "platform": " ".join((system.sysname, system.release, system.machine)),
        "shell": {
            "path": bash_path,
            "version": shell.stdout.splitlines()[0] if shell.returncode == 0 and shell.stdout else "unavailable",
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
