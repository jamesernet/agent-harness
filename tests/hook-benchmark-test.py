import importlib.util
import json
import os
import tempfile
import unittest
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
                benchmark.run_hook(hook, {"safe": True}, {"PATH": "/usr/bin:/bin"}, Path(tmp))

    def test_measure_output_shape_excludes_environment_values(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            root.mkdir()
            for relative, _payload in benchmark.HOOKS.values():
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("#!/bin/sh\ncat >/dev/null\n", encoding="utf-8")
                path.chmod(0o755)
            with mock.patch.dict(os.environ, {"SENTINEL_SECRET": "private-value"}):
                result = benchmark.measure(root, 2, Path(tmp))
            self.assertEqual(result["samples_per_hook"], 2)
            self.assertEqual(set(result["hooks"]), set(benchmark.HOOKS))
            self.assertTrue(all(item["samples"] == 2 for item in result["hooks"].values()))
            self.assertNotIn("SENTINEL_SECRET", json.dumps(result))
            self.assertNotIn("private-value", json.dumps(result))


if __name__ == "__main__":
    unittest.main()
