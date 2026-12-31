import importlib.util
import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr
from io import StringIO
from pathlib import Path
from unittest import mock


SCRIPT = Path(__file__).resolve().parents[1] / "bin" / "benchmark-hooks.py"
SPEC = importlib.util.spec_from_file_location("benchmark_hooks", SCRIPT)
benchmark = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(benchmark)


class HookBenchmarkTests(unittest.TestCase):
    def fake_process(self, argv, **kwargs):
        if argv[1:] == ["-er", ".tool_name"]:
            output = "Bash\n"
        elif argv[1:] == ["--version"]:
            output = "GNU bash, version fixture\n"
        else:
            output = ""
        return subprocess.CompletedProcess(argv, 0, stdout=output, stderr="")

    def test_every_subprocess_has_a_deadline_and_normalized_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            with mock.patch.dict(os.environ, {"PATH": "tools::/usr/bin:/bin"}), \
                    mock.patch.object(benchmark.shutil, "which", side_effect=lambda name, **kw: f"/fixture/{name}"), \
                    mock.patch.object(Path, "is_file", return_value=True), \
                    mock.patch.object(benchmark.subprocess, "run", side_effect=self.fake_process) as run:
                benchmark.measure(root, 1, root)
            self.assertEqual(len(run.call_args_list), len(benchmark.HOOKS) + 5)
            # A hook run keeps the short deadline that catches a hung hook. The
            # setup around it gets a longer one: a git init on a loaded macOS
            # runner once took past ten seconds (#816).
            hooks = {str(root / relative) for relative in benchmark.HOOKS.values()}
            self.assertGreater(benchmark.SETUP_TIMEOUT_SECONDS, benchmark.TIMEOUT_SECONDS)
            for call in run.call_args_list:
                want = benchmark.TIMEOUT_SECONDS if call.args[0][1:] and call.args[0][1] in hooks \
                    else benchmark.SETUP_TIMEOUT_SECONDS
                self.assertEqual(call.kwargs.get("timeout"), want, call)
                self.assertTrue(all(Path(part).is_absolute() for part in call.kwargs["env"]["PATH"].split(os.pathsep)))

    def test_missing_or_broken_jq_fails_before_samples(self):
        for missing in (True, False):
            with self.subTest(missing=missing), tempfile.TemporaryDirectory() as tmp:
                def which(name, **kwargs):
                    return None if name == "jq" and missing else f"/fixture/{name}"

                with mock.patch.object(benchmark.shutil, "which", side_effect=which), \
                        mock.patch.object(benchmark.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, stdout="", stderr="")), \
                        mock.patch.object(benchmark, "run_hook") as hook:
                    with self.assertRaisesRegex(RuntimeError, "jq"):
                        benchmark.measure(Path(tmp), 1, Path(tmp))
                    hook.assert_not_called()

    def test_metadata_timeout_is_named_and_fails(self):
        for target in ("init", "rev-parse", "--version", "status"):
            def process(argv, **kwargs):
                if target in argv:
                    raise subprocess.TimeoutExpired(argv, kwargs.get("timeout", 0))
                return self.fake_process(argv, **kwargs)

            with self.subTest(target=target), tempfile.TemporaryDirectory() as tmp, \
                    mock.patch.object(benchmark.shutil, "which", side_effect=lambda name, **kw: f"/fixture/{name}"), \
                    mock.patch.object(Path, "is_file", return_value=True), \
                    mock.patch.object(benchmark.subprocess, "run", side_effect=process):
                with self.assertRaisesRegex(RuntimeError, f"{target}.*timed out"):
                    benchmark.measure(Path(tmp), 1, Path(tmp))

    def test_failed_source_status_is_unknown(self):
        def process(argv, **kwargs):
            if "status" in argv:
                return subprocess.CompletedProcess(argv, 128, stdout="", stderr="unavailable")
            return self.fake_process(argv, **kwargs)

        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch.object(benchmark.shutil, "which", side_effect=lambda name, **kw: f"/fixture/{name}"), \
                mock.patch.object(Path, "is_file", return_value=True), \
                mock.patch.object(benchmark.subprocess, "run", side_effect=process):
            result = benchmark.measure(Path(tmp), 1, Path(tmp))
        self.assertIsNone(result["source_dirty"])

    def test_relative_parser_path_survives_fixture_directory_change(self):
        with tempfile.TemporaryDirectory() as tmp:
            tools = Path(tmp) / "tools"
            tools.mkdir()
            parser = shutil.which("jq")
            self.assertIsNotNone(parser, "jq is required for hook benchmark tests")
            (tools / "jq").symlink_to(parser)
            root, home = Path(tmp) / "source", Path(tmp) / "home"
            home.mkdir()
            for relative in benchmark.HOOKS.values():
                hook = root / relative
                hook.parent.mkdir(parents=True, exist_ok=True)
                hook.write_text("jq -er .tool_name >/dev/null || exit 7\n", encoding="utf-8")
            previous = Path.cwd()
            # TEMPORARY #816 diagnostic, dropped before the pull request.
            import time
            real_run = benchmark.run_process

            def timed(label, argv, **kwargs):
                start = time.monotonic()
                try:
                    return real_run(label, argv, **kwargs)
                finally:
                    print(f"DIAG816 {label} {argv[0]} {time.monotonic() - start:.2f}s "
                          f"load={os.getloadavg()[0]:.1f}", file=sys.stderr)
            if sys.platform == "darwin":
                for attempt in (1, 2):
                    start = time.monotonic()
                    found = subprocess.run(["/usr/bin/xcrun", "--find", "git"], capture_output=True, text=True,
                                           env={"PATH": "/usr/bin:/bin", "HOME": str(home)}, check=False)
                    print(f"DIAG816 xcrun-find-{attempt} {found.stdout.strip()} "
                          f"{time.monotonic() - start:.2f}s", file=sys.stderr)
            try:
                os.chdir(tmp)
                with mock.patch.dict(os.environ, {"PATH": "tools:/usr/bin:/bin"}), \
                        mock.patch.object(benchmark, "run_process", timed):
                    result = benchmark.measure(root, 1, home)
            finally:
                os.chdir(previous)
            self.assertEqual(set(result["hooks"]), set(benchmark.HOOKS))

    def test_parser_path_preserves_symlink_parent_components(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            (base / "real" / "d").mkdir(parents=True)
            (base / "link").symlink_to(base / "real" / "d", target_is_directory=True)
            tools = base / "tools"
            tools.mkdir()
            (tools / "bash").symlink_to(shutil.which("bash"))
            (tools / "git").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            (tools / "git").chmod(0o755)
            parser, calls = shutil.which("jq"), base / "jq-calls"
            self.assertIsNotNone(parser, "jq is required for hook benchmark tests")
            wrapper = base / "real" / "jq"
            wrapper.write_text(
                f"#!/bin/sh\nprintf 'call\\n' >>{shlex.quote(str(calls))}\n"
                f"exec {shlex.quote(parser)} \"$@\"\n", encoding="utf-8",
            )
            wrapper.chmod(0o755)
            root = base / "source"
            for relative in benchmark.HOOKS.values():
                hook = root / relative
                hook.parent.mkdir(parents=True, exist_ok=True)
                hook.write_text("jq -er .tool_name >/dev/null || exit 7\n", encoding="utf-8")
            previous = Path.cwd()
            original_path = os.environ["PATH"]
            try:
                os.chdir(base)
                for entry in (str(base / "link" / ".."), "link/.."):
                    for fallback in (False, True):
                        with self.subTest(entry=entry, fallback=fallback):
                            calls.write_text("", encoding="utf-8")
                            home = base / f"home-{entry.startswith('/')}-{fallback}"
                            home.mkdir()
                            search = f"{entry}{os.pathsep}{tools}"
                            if fallback:
                                search += os.pathsep + original_path
                            with mock.patch.dict(os.environ, {"PATH": search}):
                                benchmark.measure(root, 1, home)
                            self.assertEqual(len(calls.read_text().splitlines()), len(benchmark.HOOKS) + 1)
            finally:
                os.chdir(previous)

    def test_rejects_invalid_sample_counts(self):
        for value in ("0", "1001", "not-a-number"):
            with self.subTest(value=value), self.assertRaises(SystemExit) as raised:
                benchmark.main(["--samples", value])
            self.assertEqual(raised.exception.code, 2)

    def test_nonzero_hook_is_reported_as_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            hook = Path(tmp) / "broken-hook"
            hook.write_text("#!/bin/sh\nexit 9\n", encoding="utf-8")
            hook.chmod(0o755)
            with self.assertRaisesRegex(RuntimeError, "exited 9"):
                benchmark.run_hook(
                    hook, {"safe": True}, {"PATH": "/usr/bin:/bin"}, Path(tmp), "/bin/bash"
                )

    def test_zero_exit_hook_stderr_fails_without_exposing_diagnostics(self):
        with tempfile.TemporaryDirectory() as tmp:
            hook = Path(tmp) / "noisy-hook"
            hook.write_text("printf 'private-diagnostic-value' >&2\nexit 0\n", encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "hook noisy-hook.*stderr.*PATH") as raised:
                benchmark.run_hook(
                    hook, {"safe": True}, {"PATH": "/usr/bin:/bin"}, Path(tmp), "/bin/bash"
                )
            self.assertNotIn("private-diagnostic-value", str(raised.exception))

    def test_real_hooks_reject_missing_utilities(self):
        for missing in (None, "cat", "dirname"):
            with self.subTest(missing=missing), tempfile.TemporaryDirectory() as tmp:
                tools = Path(tmp) / "tools"
                tools.mkdir()
                for name in ("bash", "git", "jq", "cat", "dirname", "sed", "awk", "head", "tail", "tr", "grep", "cut"):
                    if name == missing:
                        continue
                    executable = shutil.which(name)
                    self.assertIsNotNone(executable, f"{name} is required for hook benchmark tests")
                    (tools / name).symlink_to(executable)
                result = subprocess.run(
                    [sys.executable, str(SCRIPT), "--samples", "1"],
                    env={"PATH": str(tools)}, text=True, capture_output=True, timeout=30,
                )
                if missing is None:
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(result.stderr, "")
                    self.assertEqual(set(json.loads(result.stdout)["hooks"]), set(benchmark.HOOKS))
                else:
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(result.stdout, "")
                    self.assertIn("hook branch-gate.sh", result.stderr)
                    self.assertIn("stderr", result.stderr)
                    self.assertIn("PATH", result.stderr)
                    self.assertNotIn("command not found", result.stderr)
                    self.assertNotIn(str(tools), result.stderr)

    def test_timeout_is_reported(self):
        with tempfile.TemporaryDirectory() as tmp:
            hook = Path(tmp) / "slow-hook"
            hook.write_text("#!/bin/sh\nsleep 1\n", encoding="utf-8")
            hook.chmod(0o755)
            with self.assertRaisesRegex(RuntimeError, "timed out"):
                benchmark.run_hook(
                    hook, {"safe": True}, {"PATH": "/usr/bin:/bin"}, Path(tmp), "/bin/bash", timeout=0.05
                )

    def test_runs_hook_with_explicit_bash(self):
        with tempfile.TemporaryDirectory() as tmp:
            hook = Path(tmp) / "hook"
            completed = subprocess.CompletedProcess(["bash", str(hook)], 0)
            with mock.patch.object(benchmark.subprocess, "run", return_value=completed) as run:
                benchmark.run_hook(
                    hook, {"safe": True}, {"PATH": "/usr/bin:/bin"}, Path(tmp), "/fixture/bash"
                )
            self.assertEqual(run.call_args.args[0], ["/fixture/bash", str(hook)])
            self.assertEqual(run.call_args.kwargs["timeout"], benchmark.TIMEOUT_SECONDS)
            self.assertEqual(run.call_args.kwargs["input"], json.dumps({"safe": True}))
            self.assertEqual(run.call_args.kwargs["cwd"], Path(tmp))

    def test_output_write_error_returns_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            with mock.patch.object(benchmark, "measure", return_value={}), redirect_stderr(StringIO()):
                result = benchmark.main(["--samples", "1", "--output", tmp])
            self.assertEqual(result, 1)

    def test_measure_output_shape_excludes_environment_values(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            root.mkdir()
            for relative in benchmark.HOOKS.values():
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(
                    "#!/bin/sh\ntest \"$GIT_CONFIG_NOSYSTEM\" = 1 || exit 4\ncat >/dev/null\n",
                    encoding="utf-8",
                )
                path.chmod(0o755)
            with mock.patch.dict(os.environ, {"SENTINEL_SECRET": "private-value"}):
                result = benchmark.measure(root, 2, Path(tmp))
            self.assertEqual(result["samples_per_hook"], 2)
            self.assertEqual(set(result["hooks"]), set(benchmark.HOOKS))
            self.assertTrue(all(item["samples"] == 2 for item in result["hooks"].values()))
            self.assertEqual(result["workload"], benchmark.PAYLOAD)
            self.assertEqual(
                result["workload_dynamic_fields"]["cwd"],
                "fresh temporary Git repository under the benchmark's isolated HOME and Git configuration",
            )
            self.assertTrue(result["source_dirty"])
            self.assertEqual(result["shell"]["path"], shutil.which("bash", path=os.environ["PATH"]))
            self.assertNotIn("SENTINEL_SECRET", json.dumps(result))
            self.assertNotIn("private-value", json.dumps(result))


if __name__ == "__main__":
    unittest.main()
