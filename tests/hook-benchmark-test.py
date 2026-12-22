import importlib.util
import json
import os
import shutil
import subprocess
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
