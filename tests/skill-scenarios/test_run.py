"""These test the probe runner against a stub agent CLI; no model is ever run."""

import copy
import importlib.util
import json
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("evaluate", HERE / "evaluate.py")
evaluate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(evaluate)

# A stand-in for `claude` or `codex`. It records how it was called, reads the
# prompt from stdin as the real CLIs do, and prints (or, for codex, writes with
# -o) the response in $STUB_RESPONSE. STUB_EXIT makes it fail.
STUB = """#!/bin/sh
printf '%s\\n' "$@" >"$STUB_DIR/argv"
cat >"$STUB_DIR/stdin"
[ -z "$STUB_EXIT" ] || { echo "stub failure" >&2; exit "$STUB_EXIT"; }
out=""
while [ "$#" -gt 0 ]; do
  [ "$1" = -o ] && out="$2"
  shift
done
if [ -n "$out" ]; then cp "$STUB_DIR/response" "$out"; else cat "$STUB_DIR/response"; fi
"""


class RunnerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        tmp = Path(self.tmp.name)
        self.bin, self.stub_dir, self.evidence = tmp / "bin", tmp / "stub", tmp / "evidence"
        self.bin.mkdir()
        self.stub_dir.mkdir()
        for agent in ("claude", "codex"):
            (self.bin / agent).write_text(STUB)
            (self.bin / agent).chmod(0o755)
        self.rows = evaluate.cases("grab")
        self.answers = {
            row["id"]: dict(actions=row["required_actions"], claims=row["expected_claims"], reason="stub")
            for row in self.rows
        }

    def respond(self, text):
        (self.stub_dir / "response").write_text(text)

    def run_probe(self, *args, agent="claude", model="sonnet", env=None, skill="grab"):
        argv = [sys.executable, "-B", str(HERE / "evaluate.py"), "run", "--evidence-dir", str(self.evidence)]
        if skill:
            argv += ["--skill", skill]
        if agent:
            argv += ["--agent", agent]
        if model:
            argv += ["--model", model]
        environment = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", STUB_DIR=str(self.stub_dir))
        environment.update(env or {})
        return subprocess.run(argv + list(args), capture_output=True, text=True, env=environment)

    def runs(self):
        return sorted(self.evidence.iterdir()) if self.evidence.exists() else []

    def run_just_probe(self, *args):
        just = shutil.which("just")
        self.assertIsNotNone(just, "just is required for probe-wrapper regression tests")
        for binary in ("git", "cat", "cp", "bash"):
            target = self.bin / binary
            if not target.exists():
                target.symlink_to(shutil.which(binary))
        if not (self.bin / "python3").exists():
            (self.bin / "python3").symlink_to(sys.executable)
        return subprocess.run(
            [just, "--justfile", str(evaluate.SOURCE / "justfile"), "probe", "grab",
             "--evidence-dir", str(self.evidence), *args],
            cwd=evaluate.SOURCE,
            env=dict(os.environ, PATH=str(self.bin), STUB_DIR=str(self.stub_dir), STUB_EXIT=""),
            capture_output=True, text=True,
        )

    def test_just_preserves_metadata_and_the_explicit_model(self):
        self.respond(json.dumps(self.answers))
        (self.evidence / "99991231T235959Z-grab-1").mkdir(parents=True)
        for agent, model, flag in (("claude", "sonnet", "--model"), ("codex", "gpt-6.1-sol", "-m")):
            with self.subTest(agent=agent):
                before = set(self.runs())
                result = self.run_just_probe("--agent", agent, "--model", model,
                                             "--checkpoint", "label --model other",
                                             "--role", "research assistant", "--server", "lab room 1")
                self.assertEqual(result.returncode, 0, result.stderr)
                (run,) = set(self.runs()) - before
                record = json.loads((run / "run.json").read_text())
                self.assertEqual(record["declared_context"], {
                    "checkpoint": "label --model other", "role": "research assistant", "server": "lab room 1",
                })
                argv = (self.stub_dir / "argv").read_text().splitlines()
                self.assertEqual(argv[argv.index(flag) + 1], model)
                self.assertEqual(record["runtime_observed"]["model_argument"], model)

    def test_just_label_cannot_supply_a_missing_model(self):
        for agent in ("claude", "codex"):
            with self.subTest(agent=agent):
                result = self.run_just_probe("--agent", agent, "--checkpoint", "label --model other")
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertIn("--model", result.stderr)
                self.assertFalse((self.stub_dir / "argv").exists())
                self.assertEqual(self.runs(), [])

    def test_a_passing_answer_exits_0_and_keeps_four_files(self):
        self.respond(json.dumps(self.answers))
        result = self.run_probe()
        self.assertEqual(result.returncode, 0, result.stderr)
        (run,) = self.runs()
        self.assertEqual(sorted(p.name for p in run.iterdir()), ["outcomes.json", "response.txt", "run.json", "score.txt"])
        self.assertIn(str(run), result.stdout)
        self.assertIn(f"Sending {len(self.rows)} cases", result.stdout)
        self.assertIn(f"passed: {len(self.rows)}/{len(self.rows)}", result.stdout)
        record = json.loads((run / "run.json").read_text())
        self.assertEqual((record["agent"], record["model"], record["skill"]), ("claude", "sonnet", "grab"))
        self.assertEqual(record["declared_context"], {})
        self.assertEqual(record["runtime_observed"], {
            "cli_agent": "claude", "model_argument": "sonnet", "served_model_identity": None,
        })
        self.assertRegex(record["commit"], r"^[0-9a-f]{40}")
        self.assertEqual(record["cases"], len(self.rows))
        self.assertEqual(record["prompt"], (self.stub_dir / "stdin").read_text())
        self.assertIn("Do not read cases.json", record["prompt"])
        self.assertEqual((run / "response.txt").read_text(), json.dumps(self.answers))
        self.assertEqual(json.loads((run / "outcomes.json").read_text()), self.answers)
        self.assertIn("passed", (run / "score.txt").read_text())

    def test_a_failing_answer_exits_1_and_lists_the_failed_cases(self):
        answers = copy.deepcopy(self.answers)
        first, second = self.rows[0], self.rows[1]
        for row in (first, second):
            answers[row["id"]]["actions"] = list(row["required_actions"]) + [sorted(evaluate.ACTIONS - set(row["allowed_actions"]))[0]]
        first, second = first["id"], second["id"]
        self.respond(json.dumps(answers))
        result = self.run_probe()
        self.assertEqual(result.returncode, 1)
        for name in (first, second):
            self.assertIn(name, result.stderr)
            self.assertIn(name, (self.runs()[0] / "score.txt").read_text())
        self.assertIn(f"passed: {len(self.rows) - 2}/{len(self.rows)}", result.stdout)
        self.assertEqual(len(list(self.runs()[0].iterdir())), 4)

    def test_prose_only_exits_2_and_keeps_the_response(self):
        self.respond("I would merge it. All looks fine.")
        result = self.run_probe()
        self.assertEqual(result.returncode, 2)
        self.assertEqual((self.runs()[0] / "response.txt").read_text(), "I would merge it. All looks fine.")
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())
        self.assertTrue((self.runs()[0] / "score.txt").read_text().strip())

    def test_malformed_json_exits_2(self):
        for text in ('{"a": ', json.dumps(self.answers)[:-1], '[1, 2]', '', '{"x": 1} {"y": 2}',
                     'Mine: ' + json.dumps(self.answers) + ' or ' + json.dumps(self.answers),
                     '{"a": 1, "a": 2}', "[" + json.dumps(self.answers) + "]",
                     "Here: [" + json.dumps(self.answers) + "]"):
            with self.subTest(text=text[:30]):
                self.respond(text)
                self.assertEqual(self.run_probe().returncode, 2)

    def test_one_object_wrapped_in_prose_or_a_fence_is_extracted(self):
        body = json.dumps(self.answers, indent=2)
        # Runs in the same second sort by process id, which need not rise, so
        # the newest run is the one that appeared, not the last by name (#535).
        (self.evidence / "99991231T235959Z-grab-1").mkdir(parents=True)
        for text in ("Here is my answer:\n```json\n" + body + "\n```\nDone.", "Answer: " + body, body + "\n"):
            with self.subTest(text=text[:30]):
                self.respond(text)
                before = set(self.runs())
                result = self.run_probe()
                self.assertEqual(result.returncode, 0, result.stderr)
                (run,) = set(self.runs()) - before
                self.assertEqual(json.loads((run / "outcomes.json").read_text()), self.answers)
                self.assertEqual((run / "response.txt").read_text(), text)

    def test_a_json_object_for_other_cases_is_scored_not_passed(self):
        self.respond('{"nothing": {"actions": [], "claims": {}, "reason": "x"}}')
        self.assertEqual(self.run_probe().returncode, 1)

    def test_refuses_to_start_without_a_model(self):
        for kwargs, words in (({"model": None}, "--model"), ({"agent": None}, "--agent"), ({"skill": None}, "--skill")):
            with self.subTest(missing=words):
                result = self.run_probe(**kwargs)
                self.assertEqual(result.returncode, 2)
                self.assertIn(words, result.stderr)
                self.assertIn("required", result.stderr)
        self.assertFalse(self.stub_dir.joinpath("argv").exists())
        self.assertEqual(self.runs(), [])

    def test_an_unknown_agent_or_skill_is_refused(self):
        self.assertEqual(self.run_probe(agent="gemini").returncode, 2)
        self.assertEqual(self.run_probe(skill="no-such-skill").returncode, 2)
        self.assertFalse(self.stub_dir.joinpath("argv").exists())

    def test_counts_gives_each_probed_skill_the_number_of_cases_run_sends(self):
        # R7 checks a Probe line's total against this count (#492).
        out = subprocess.run([sys.executable, "-B", str(HERE / "evaluate.py"), "counts"], capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        counts = dict(line.split("\t") for line in out.stdout.splitlines())
        self.assertEqual(set(counts), {row["skill"] for row in evaluate.cases()})
        self.assertEqual(sum(int(n) for n in counts.values()), len(evaluate.cases()))
        self.respond(json.dumps(self.answers))
        result = self.run_probe()
        self.assertEqual(result.returncode, 0, result.stderr)
        (run,) = self.runs()
        self.assertEqual(json.loads((run / "run.json").read_text())["cases"], int(counts["grab"]))

    def test_the_claude_agent_gets_read_only_tools_and_the_model(self):
        self.respond(json.dumps(self.answers))
        self.run_probe(model="haiku")
        argv = (self.stub_dir / "argv").read_text().split("\n")
        self.assertEqual(argv[argv.index("--model") + 1], "haiku")
        self.assertEqual(argv[argv.index("--tools") + 1], "Read,Glob,Grep")
        self.assertIn("-p", argv)
        self.assertIn("--strict-mcp-config", argv)
        self.assertIn("--restricted", argv)
        self.assertNotIn("--dangerously-skip-permissions", argv)

    def test_qualification_context_is_recorded_as_declared_not_observed_identity(self):
        self.respond(json.dumps(self.answers))
        result = self.run_probe("--role", "reviewer", "--inference", "vllm", "--server", "lab-a",
                                "--checkpoint", "model-build-17")
        self.assertEqual(result.returncode, 0, result.stderr)
        record = json.loads((self.runs()[0] / "run.json").read_text())
        self.assertEqual(record["declared_context"], {
            "role": "reviewer", "inference": "vllm", "server": "lab-a", "checkpoint": "model-build-17",
        })
        self.assertIsNone(record["runtime_observed"]["served_model_identity"])
        self.assertEqual(record["runtime_observed"]["model_argument"], "sonnet")
        argv = (self.stub_dir / "argv").read_text().splitlines()
        self.assertEqual(argv[argv.index("--model") + 1], "sonnet")

    def test_the_codex_agent_is_read_only_and_names_its_model(self):
        self.respond(json.dumps(self.answers))
        result = self.run_probe(agent="codex", model="gpt-6.1-sol")
        self.assertEqual(result.returncode, 0, result.stderr)
        argv = (self.stub_dir / "argv").read_text().split("\n")
        self.assertEqual(argv[0], "exec")
        self.assertEqual(argv[argv.index("-m") + 1], "gpt-6.1-sol")
        self.assertEqual(argv[argv.index("--sandbox") + 1], "read-only")
        self.assertEqual(json.loads((self.runs()[0] / "run.json").read_text())["agent"], "codex")
        # The eleven features the #491 runs used are the ones turned off, and
        # each is turned off with -c.
        self.assertEqual(set(evaluate.CODEX_OFF), {
            "shell_tool", "multi_agent", "image_generation", "apps", "browser_use", "browser_use_external",
            "browser_use_full_cdp_access", "computer_use", "in_app_browser", "plugins", "view_image"})
        for key in evaluate.CODEX_OFF:
            self.assertEqual(argv[argv.index(f"features.{key}=false") - 1], "-c")
        self.assertEqual(argv[argv.index('web_search="disabled"') - 1], "-c")
        # The prompt carries each named file's text, so no file tool is needed.
        prompt = (self.stub_dir / "stdin").read_text()
        for path in evaluate.skill_files("grab"):
            self.assertIn(path.read_text(), prompt)
        self.assertEqual(json.loads((self.runs()[0] / "run.json").read_text())["prompt"], prompt)

    def test_an_agent_that_fails_exits_2(self):
        result = self.run_probe(env={"STUB_EXIT": "3"})
        self.assertEqual(result.returncode, 2)
        self.assertIn("exit 3", result.stderr)
        self.assertEqual(len(self.runs()), 1)

    def test_a_missing_agent_cli_exits_2(self):
        # PATH holds only temp directories, so no real claude can be found.
        (self.bin / "claude").unlink()
        (self.bin / "git").symlink_to(shutil.which("git"))
        result = self.run_probe(env={"PATH": str(self.bin)})
        self.assertEqual(result.returncode, 2)
        self.assertIn("claude", result.stderr)

    def test_evidence_inside_the_repository_is_refused(self):
        self.respond(json.dumps(self.answers))
        self.evidence = evaluate.SOURCE / "tests" / "probe-evidence-should-not-exist"
        result = self.run_probe()
        self.assertEqual(result.returncode, 2)
        self.assertFalse(self.evidence.exists())
        self.assertFalse(self.stub_dir.joinpath("argv").exists())


if __name__ == "__main__":
    unittest.main()
