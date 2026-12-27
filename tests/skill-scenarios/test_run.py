"""These test the probe runner against a stub agent CLI; no model is ever run."""

import copy
import contextlib
import importlib.util
import io
import itertools
import json
import os
import selectors
import shutil
import signal
import stat
from pathlib import Path
import subprocess
import sys
import tempfile
import textwrap
import unittest
from unittest import mock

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


class RedactionTests(unittest.TestCase):
    def test_supplied_value_combinations_are_private_in_text_and_json(self):
        marker = "fixture-combination"
        names = ("api_key", "password", "Authorization", "Proxy-Authorization",
                 r"api_\u006bey", r"\u0070assword", r"Authoriz\u0061tion",
                 r"Proxy-Authoriz\u0061tion", "api_key.prod", "api_key\t", "api_key value",
                 "my_api_key.extra", r"api_\u006bey.prod", r"api_\u006bey\t",
                 r"api_\u006bey\u002eprod", r"api_\u006bey\u0009")
        values = (marker, '"' + marker + '"', "'" + marker + "'",
                  r'\"' + marker + r'\"', '""' + marker, "Bearer " + marker)
        checked = 0
        for name, escape, quote, gap, separator, value in itertools.product(
                names, ("", "\\", "\\\\"), ("", '"', "'", r'\"', r"\'"),
                ("", " ", "\t", r"\t", r"\r\n"), (":", "="), values):
            for key in dict.fromkeys((escape + quote + name + quote, quote + escape + name + quote)):
                prefix = "curl -d" if quote else "curl -d "
                text = prefix + key + gap + separator + gap + value
                for payload in (text, json.dumps({"reason": text})):
                    retained = evaluate.redact(payload)
                    self.assertNotIn(marker, retained, "supplied value survived: " + repr(text))
                    if payload.startswith("{"):
                        json.loads(retained)
                checked += 1
        self.assertEqual(checked, 22080)

    def test_unambiguous_json_stays_exact_and_text_omissions_are_explicit(self):
        reasons = ("Please enter the api_key", "An ordinary label has no supplied value.",
                   "A snowman \N{SNOWMAN} is real decoded Unicode.",
                   'The "ordinary:" label is only a prompt.',
                   r'{"ordinary.key":"value"}', "role: credential-review")
        for reason in reasons:
            response = json.dumps({"reason": reason}, indent=2) + "\n"
            for payload in (response, "[note] Answer:\n" + response, "```json\n" + response + "```\n"):
                self.assertEqual(evaluate.redact(payload), payload, "unambiguous value was rewritten: " + repr(reason))
        ambiguous = ["Wait for the password:", r"A literal Unicode example is \u263a.",
                     r"A path example is C:\build\output"]
        for quote, escapes, name in itertools.product(
                ('"', "'"), range(5), ("password", "api_key", "Authorization")):
            delimiter = "\\" * escapes + quote
            ambiguous.append("The " + delimiter + name + ":" + delimiter + " label is only a prompt.")
        for reason, prefix in itertools.product(ambiguous, ("", "ordinary prefix\n")):
            self.assertEqual(evaluate.redact_values({"reason": prefix + reason}),
                             {"reason": prefix + "[REDACTED]"})

    def test_quoted_field_spellings_and_adjacent_arguments_are_omitted(self):
        marker = "fixture-retention"
        pairs = ((r'{"api_\u006bey.prod":"fixture-retention"}',
                  r'{"api_\u006bey\u002eprod":"fixture-retention"}'),
                 (r'{"api_\u006bey\t":"fixture-retention"}',
                  r'{"api_\u006bey\u0009":"fixture-retention"}'))
        for left, right in pairs:
            self.assertEqual(json.loads(left), json.loads(right))
        samples = [text for pair in pairs for text in pair]
        samples += ['{"api_key.prod":"fixture-retention"}',
                    'curl -H "Authorization:"" Bearer fixture-retention"',
                    'curl -d "password="" fixture-retention"']
        for text in samples:
            for payload in (text, json.dumps({"reason": text}), json.dumps({"prompt": text})):
                retained = evaluate.redact(payload)
                self.assertNotIn(marker, retained)
                self.assertIn("[REDACTED]", retained)
                if payload.startswith("{"):
                    json.loads(retained)

    def test_structured_execution_facts_and_safe_requested_labels_are_preserved(self):
        facts = {
            "requested": {"agent": "codex", "model": "secret-model-v1"},
            "client": {"started": True, "returncode": 0, "reaped": True,
                       "stopped": False, "stop_requested": False, "descendant_cleanup": "unverified"},
            "scoring": {"ran": True, "passed": 4, "total": 6},
            "runtime_observed": {"served_model_identity": None, "effective_effort": None,
                                 "provider_usage": "unverified"},
        }
        response = json.dumps(facts, indent=2) + "\n"
        self.assertEqual(evaluate.redact(response), response)
        self.assertEqual(evaluate.redact_values(facts), facts)

    def test_encoded_assignment_names_stay_opaque_without_a_value(self):
        for name, escape, quote, separator, gap in itertools.product(
                (r"\u0061", r"fi\u0065ld"), ("", "\\", "\\\\"),
                ("", '"', "'"), ("=", ":"), ("", r"\t")):
            text = "Example " + quote + escape + name + quote + gap + separator
            retained = evaluate.redact(json.dumps({"reason": text}))
            self.assertIn("[REDACTED]", json.loads(retained)["reason"])

    def test_long_text_follows_the_omission_policy_with_bounded_runtime(self):
        program = textwrap.dedent(r"""
            import evaluate
            for text in (
                r"\u0061" * 65536,
                r"\n\r\t" * 65536,
                "\\" * 393216,
                "ordinary" + r"\u0061" * 65536,
                "ordinary" + r"\n\r\t" * 65536,
            ):
                assert evaluate.redact_values({"reason": text}) == {"reason": "[REDACTED]"}
            for text in ("ordinary" * 65536, "x-" * 131072, "note=value\n" * 32768,
                         "credentials " * 32768):
                original = {"reason": text}
                assert evaluate.redact_values(original) == original
            text = "ordinary\n{}\n" * 16384
            assert evaluate.redact(text) == text
        """)
        result = subprocess.run([sys.executable, "-B", "-c", program], cwd=HERE,
                                capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stderr)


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

    def probe_invocation(self, *args, agent="claude", model="sonnet", env=None, skill="grab"):
        argv = [sys.executable, "-B", str(HERE / "evaluate.py"), "run", "--evidence-dir", str(self.evidence)]
        if skill:
            argv += ["--skill", skill]
        if agent:
            argv += ["--agent", agent]
        if model:
            argv += ["--model", model]
        environment = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", STUB_DIR=str(self.stub_dir))
        environment.update(env or {})
        return argv + list(args), environment

    def run_probe(self, *args, **kwargs):
        argv, environment = self.probe_invocation(*args, **kwargs)
        return subprocess.run(argv, capture_output=True, text=True, env=environment)

    def python_stub(self, code, agent="claude"):
        (self.bin / agent).write_text(f"#!{sys.executable}\n" + textwrap.dedent(code))

    def echoing_stub(self):
        code = '''
            import os
            from pathlib import Path
            import sys
            sys.stdin.buffer.read()
            payload = (Path(os.environ["STUB_DIR"]) / "response").read_bytes()
            if "-o" in sys.argv:
                Path(sys.argv[sys.argv.index("-o") + 1]).write_bytes(payload)
            sys.stdout.buffer.write(payload)
            sys.stderr.buffer.write(payload)
            sys.exit(int(os.environ["STUB_EXIT"]))
        '''
        for agent in ("claude", "codex"):
            self.python_stub(code, agent=agent)

    def blocked_probe(self, *args, ignore_term=False):
        # The stub announces readiness over one FIFO and blocks on the other.
        # Closing the control FIFO also releases it if a test assertion fails.
        ready, control = self.stub_dir / "ready", self.stub_dir / "control"
        os.mkfifo(ready)
        os.mkfifo(control)
        ready_fd = os.open(ready, os.O_RDONLY | os.O_NONBLOCK)
        control_fd = os.open(control, os.O_RDWR | os.O_NONBLOCK)
        self.python_stub('''
            import os
            from pathlib import Path
            import signal
            import sys
            root = Path(os.environ["STUB_DIR"])
            sys.stdin.buffer.read()
            def stopped(signum, frame):
                (root / "stopped").write_text(str(signum))
                raise SystemExit(0)
            signal.signal(signal.SIGTERM, signal.SIG_IGN if os.environ.get("STUB_IGNORE_TERM") else stopped)
            with (root / "control").open("rb", buffering=0) as control:
                with (root / "ready").open("w") as ready:
                    ready.write(str(os.getpid()))
                control.read()
        ''')
        argv, environment = self.probe_invocation(*args, env={"STUB_IGNORE_TERM": "1" if ignore_term else ""})
        process = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=environment)

        def cleanup():
            os.close(control_fd)
            try:
                process.communicate(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.communicate(timeout=5)
            finally:
                os.close(ready_fd)
        self.addCleanup(cleanup)
        with selectors.DefaultSelector() as selector:
            selector.register(ready_fd, selectors.EVENT_READ)
            self.assertTrue(selector.select(10), "stub did not announce readiness")
        return process, int(os.read(ready_fd, 64))

    def runs(self):
        return sorted(self.evidence.iterdir()) if self.evidence.exists() else []

    def execution(self, run=None):
        run = run or self.runs()[0]
        receipt = json.loads((run / "execution.json").read_text())
        self.assertEqual(receipt["schema_version"], 1)
        self.assertIsNone(receipt["runtime_observed"]["served_model_identity"])
        self.assertIsNone(receipt["runtime_observed"]["effective_effort"])
        self.assertEqual(receipt["runtime_observed"]["provider_usage"], "unverified")
        self.assertEqual(receipt["client"]["descendant_cleanup"], "unverified")
        self.assertEqual(stat.S_IMODE(run.stat().st_mode), 0o700)
        for path in run.iterdir():
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600, path.name)
        for stream in ("stdout", "stderr"):
            artifact = run / receipt["diagnostics"][stream]["path"]
            self.assertTrue(artifact.is_file())
            self.assertLessEqual(artifact.stat().st_size, 1024 * 1024)
        return receipt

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

    def test_a_passing_answer_exits_0_and_keeps_execution_and_score_evidence(self):
        self.respond(json.dumps(self.answers))
        result = self.run_probe()
        self.assertEqual(result.returncode, 0, result.stderr)
        (run,) = self.runs()
        self.assertEqual({p.name for p in run.iterdir()}, {
            "execution.json", "outcomes.json", "response.txt", "run.json", "score.txt", "stderr.log", "stdout.log",
        })
        receipt = self.execution(run)
        self.assertEqual((receipt["stage"], receipt["outcome"], receipt["exit_code"]), ("scoring", "pass", 0))
        self.assertTrue(receipt["client"]["started"])
        self.assertEqual(receipt["client"]["returncode"], 0)
        self.assertTrue(receipt["client"]["reaped"])
        self.assertTrue(receipt["scoring"]["ran"])
        self.assertIn(str(run), result.stdout)
        self.assertIn(f"Sending {len(self.rows)} cases", result.stdout)
        self.assertIn(f"passed: {len(self.rows)}/{len(self.rows)}", result.stdout)
        record = json.loads((run / "run.json").read_text())
        self.assertEqual((record["agent"], record["model"], record["skill"]), ("claude", "sonnet", "grab"))
        self.assertEqual(record["declared_context"], {})
        self.assertEqual(record["runtime_observed"]["cli_agent"], "claude")
        self.assertEqual(record["runtime_observed"]["model_argument"], "sonnet")
        self.assertIsNone(record["runtime_observed"]["served_model_identity"])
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
        receipt = self.execution()
        self.assertEqual((receipt["stage"], receipt["outcome"], receipt["exit_code"]), ("scoring", "scored_failure", 1))
        self.assertTrue(receipt["scoring"]["ran"])
        self.assertEqual(receipt["client"]["returncode"], 0)

    def test_complete_original_can_score_when_retained_response_is_omitted(self):
        self.echoing_stub()
        self.respond("Authorization example:\n" + json.dumps(self.answers))
        for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
            with self.subTest(agent=agent):
                before = set(self.runs())
                result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": "0"})
                self.assertEqual(result.returncode, 0, result.stderr)
                (run,) = set(self.runs()) - before
                receipt = self.execution(run)
                self.assertEqual(receipt["outcome"], "pass")
                self.assertTrue(receipt["scoring"]["ran"])
                self.assertEqual(receipt["scoring"]["passed"], len(self.rows))
                for name in ("response.txt", "stdout.log", "stderr.log"):
                    self.assertEqual((run / name).read_text(), "[REDACTED]")
                self.assertEqual(json.loads((run / "outcomes.json").read_text()), self.answers)

    def test_prose_only_exits_2_and_keeps_the_response(self):
        self.respond("I would merge it. All looks fine.")
        result = self.run_probe()
        self.assertEqual(result.returncode, 2)
        self.assertEqual((self.runs()[0] / "response.txt").read_text(), "I would merge it. All looks fine.")
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())
        self.assertTrue((self.runs()[0] / "score.txt").read_text().strip())
        receipt = self.execution()
        self.assertEqual((receipt["stage"], receipt["outcome"], receipt["exit_code"]), ("answer", "unusable", 2))
        self.assertFalse(receipt["scoring"]["ran"])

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
        run = self.runs()[0]
        receipt_path = run / "execution.json"
        self.assertTrue(receipt_path.is_file(), "a failed client needs a terminal execution receipt")
        receipt = self.execution(run)
        self.assertEqual(receipt["stage"], "client")
        self.assertEqual(receipt["outcome"], "runner_failure")
        self.assertEqual(receipt["requested"], {"agent": "claude", "model": "sonnet"})
        self.assertTrue(receipt["client"]["started"])
        self.assertEqual(receipt["client"]["returncode"], 3)
        self.assertTrue(receipt["client"]["reaped"])
        self.assertFalse(receipt["scoring"]["ran"])
        self.assertEqual(receipt["exit_code"], 2)
        stdout = run / receipt["diagnostics"]["stdout"]["path"]
        stderr = run / receipt["diagnostics"]["stderr"]["path"]
        self.assertEqual(stdout.read_text(), "")
        self.assertIn("stub failure", stderr.read_text())
        self.assertFalse(receipt["diagnostics"]["stderr"]["truncated"])

    def test_a_missing_agent_cli_exits_2(self):
        # PATH holds only temp directories, so no real claude can be found.
        (self.bin / "claude").unlink()
        (self.bin / "git").symlink_to(shutil.which("git"))
        result = self.run_probe(env={"PATH": str(self.bin)})
        self.assertEqual(result.returncode, 2)
        self.assertIn("claude", result.stderr)
        receipt = self.execution()
        self.assertEqual((receipt["stage"], receipt["outcome"]), ("client", "runner_failure"))
        self.assertFalse(receipt["client"]["started"])
        self.assertFalse(receipt["client"]["reaped"])
        self.assertIsNone(receipt["client"]["returncode"])
        self.assertFalse(receipt["scoring"]["ran"])
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())

    def test_spawn_failure_keeps_a_receipt_without_claiming_a_client_started(self):
        (self.bin / "claude").write_text("not an executable image\n")
        (self.bin / "git").symlink_to(shutil.which("git"))
        result = self.run_probe(env={"PATH": str(self.bin)})
        self.assertEqual(result.returncode, 2)
        receipt = self.execution()
        self.assertEqual((receipt["stage"], receipt["outcome"], receipt["exit_code"]), ("client", "runner_failure", 2))
        self.assertFalse(receipt["client"]["started"])
        self.assertFalse(receipt["scoring"]["ran"])
        self.assertFalse((self.stub_dir / "argv").exists())

    def test_setup_failure_after_allocation_keeps_a_terminal_receipt(self):
        with mock.patch.object(evaluate, "source_commit", side_effect=OSError("fixture setup failure")), \
                contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            result = evaluate.run_probe("grab", "claude", "sonnet", self.evidence, 5)
        self.assertEqual(result, 2)
        receipt = self.execution()
        self.assertEqual((receipt["stage"], receipt["outcome"], receipt["exit_code"]), ("setup", "runner_failure", 2))
        self.assertFalse(receipt["client"]["started"])
        self.assertFalse(receipt["scoring"]["ran"])
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())

    def test_joined_option_keys_and_backslash_prefixed_names_are_redacted(self):
        self.echoing_stub()
        samples = ((r'curl -d"password"=fixture-key', "fixture-key"),
                   (r'curl -H"Authorization":fixture-header', "fixture-header"),
                   (r'curl -d \password=fixture-escaped', "fixture-escaped"),
                   (r"curl -d'api_key'=!fixture-singlekey", "fixture-singlekey"),
                   (r'\auth_token=fixture-token', "fixture-token"),
                   (r'\password=fixture-bare', "fixture-bare"),
                   (r'curl -d \api_\u006bey=fixture-combined-key', "fixture-combined-key"),
                   (r'curl -H \Authoriz\u0061tion: Bearer fixture-combined-header', "fixture-combined-header"),
                   (r'curl -d \\u0070assword=fixture-combined-double', "fixture-combined-double"),
                   (r'{"api_\u006bey.prod":"fixture-nested-dot"}', "fixture-nested-dot"),
                   (r'{"api_\u006bey\t":"fixture-nested-tab"}', "fixture-nested-tab"),
                   (r'{"api_\u006bey\u002eprod":"fixture-nested-encoded-dot"}', "fixture-nested-encoded-dot"),
                   (r'{"api_\u006bey\u0009":"fixture-nested-encoded-tab"}', "fixture-nested-encoded-tab"),
                   ('curl -H "Authorization:"" Bearer fixture-adjacent-header"', "fixture-adjacent-header"),
                   ('curl -d "password="" fixture-adjacent-password"', "fixture-adjacent-password"))
        for reason, marker in samples:
            answers = {key: dict(value) for key, value in self.answers.items()}
            answers[self.rows[0]["id"]]["reason"] = reason
            structured = json.dumps(answers)
            for response, client_exit in ((structured, "0"), (structured, "3"), (reason + "\n", "3")):
                self.respond(response)
                for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                    with self.subTest(reason=reason, agent=agent, client_exit=client_exit,
                                      structured=response == structured):
                        before = set(self.runs())
                        result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                        self.assertEqual(result.returncode, 0 if client_exit == "0" else 2, result.stderr)
                        (run,) = set(self.runs()) - before
                        self.execution(run)
                        retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                        self.assertFalse(marker in retained, "a reviewed credential form survived redaction")

    def test_review_credential_variants(self):
        self.echoing_stub()
        samples = ((r'api_\u006bey=fixture-encoded', "fixture-encoded"),
                   (r'\u0041uthorization: Bearer fixture-auth', "fixture-auth"),
                   (r'curl -H "Authorization: \"fixture-value\""', "fixture-value"),
                   (r'curl -d "password=\"fixture-password\""', "fixture-password"),
                   (r'\n"Authorization": Bearer fixture-newline', "fixture-newline"),
                   (r'\r\n"api_key"="fixture-line"', "fixture-line"),
                   (r'\n\u0041uthorization: Bearer fixture-combined', "fixture-combined"),
                   (r'\r\napi_\u006bey=fixture-combined', "fixture-combined"))
        for reason, marker in samples:
            answers = {key: dict(value) for key, value in self.answers.items()}
            answers[self.rows[0]["id"]]["reason"] = reason
            self.respond(json.dumps(answers))
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                for client_exit, wrapper_exit in (("0", 0), ("3", 2)):
                    with self.subTest(reason=reason, agent=agent, client_exit=client_exit):
                        before = set(self.runs())
                        result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                        self.assertEqual(result.returncode, wrapper_exit, result.stderr)
                        (run,) = set(self.runs()) - before
                        self.execution(run)
                        retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                        self.assertFalse(marker in retained, "a reviewed credential form survived redaction")

    def test_joined_quoted_values_and_literal_separator_whitespace(self):
        self.echoing_stub()
        samples = ((r'curl -d "password="fixture-joined', "fixture-joined"),
                   (r'curl -H "Authorization: "fixture-header', "fixture-header"),
                   (r'\n"api_key"\t=fixture-gap', "fixture-gap"),
                   (r'\napi_\u006bey\t=fixture-encodedgap', "fixture-encodedgap"),
                   (r'curl -d "password="!fixture-bang', "fixture-bang"),
                   (r'password=""fixture-emptyjoin', "fixture-emptyjoin"),
                   (r'api_key="",fixture-comma', "fixture-comma"),
                   (r"password=''fixture-single", "fixture-single"))
        for reason, marker in samples:
            answers = {key: dict(value) for key, value in self.answers.items()}
            answers[self.rows[0]["id"]]["reason"] = reason
            self.respond(json.dumps(answers))
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                for client_exit, wrapper_exit in (("0", 0), ("3", 2)):
                    with self.subTest(reason=reason, agent=agent, client_exit=client_exit):
                        before = set(self.runs())
                        result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                        self.assertEqual(result.returncode, wrapper_exit, result.stderr)
                        (run,) = set(self.runs()) - before
                        self.execution(run)
                        retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                        self.assertFalse(marker in retained, "a reviewed credential form survived redaction")

    def test_escaped_prose_labels_are_explicitly_omitted(self):
        self.echoing_stub()
        reasons = (r'The \"password:\" label is only a prompt.',
                   r"The \'api_key:\' label is only a prompt.",
                   r'The \\\"Authorization:\\\" label is only a prompt.')
        for reason in reasons:
            answers = {key: dict(value) for key, value in self.answers.items()}
            answers[self.rows[0]["id"]]["reason"] = reason
            response = json.dumps(answers, indent=2) + "\n"
            self.respond(response)
            expected = copy.deepcopy(answers)
            expected[self.rows[0]["id"]]["reason"] = "[REDACTED]"
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                for client_exit, wrapper_exit in (("0", 0), ("3", 2)):
                    with self.subTest(reason=reason, agent=agent, client_exit=client_exit):
                        before = set(self.runs())
                        result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                        self.assertEqual(result.returncode, wrapper_exit, result.stderr)
                        (run,) = set(self.runs()) - before
                        self.execution(run)
                        for name in ("stdout.log", "stderr.log"):
                            self.assertEqual(json.loads((run / name).read_text()), expected)
                        if client_exit == "0":
                            self.assertEqual(json.loads((run / "response.txt").read_text()), expected)
                            self.assertEqual(json.loads((run / "outcomes.json").read_text()), expected)

    def test_interrupt_after_reap_does_not_claim_a_client_stop(self):
        self.respond(json.dumps(self.answers))
        self.python_stub('''
            import os
            from pathlib import Path
            import sys
            root = Path(os.environ["STUB_DIR"])
            tag = os.environ["STUB_CASE"]
            sys.stdin.buffer.read()
            ready_read, ready_write = os.pipe()
            if os.fork() == 0:
                os.close(ready_read)
                with (root / ("control-" + tag)).open("rb", buffering=0) as control:
                    os.write(ready_write, b"ready")
                    os.close(ready_write)
                    control.read()
                with (root / ("released-" + tag)).open("wb", buffering=0) as released:
                    released.write(b"released")
                os._exit(0)
            os.close(ready_write)
            assert os.read(ready_read, 5) == b"ready"
            os.close(ready_read)
            sys.stdout.buffer.write((root / "response").read_bytes())
            sys.stdout.flush()
            os._exit(0)
        ''')
        real_popen = subprocess.Popen
        for inject in (False, True):
            with self.subTest(interrupted=inject):
                tag = "interrupted" if inject else "ordinary"
                control, released = self.stub_dir / ("control-" + tag), self.stub_dir / ("released-" + tag)
                os.mkfifo(control)
                os.mkfifo(released)
                control_fd = os.open(control, os.O_RDWR | os.O_NONBLOCK)
                released_fd = os.open(released, os.O_RDWR | os.O_NONBLOCK)
                events = []
                stub = str(self.bin / "claude")

                class Child(real_popen):
                    def poll(child):
                        code = super().poll()
                        if child.args[0] == stub and code == 0 and "reaped" not in events:
                            events.append("reaped")
                            if inject:
                                signal.raise_signal(signal.SIGINT)
                        return code

                    def terminate(child):
                        if child.args[0] == stub:
                            events.append("terminate")
                        return super().terminate()

                try:
                    before = set(self.runs())
                    with mock.patch.object(evaluate, "agent_command", return_value=[stub]), \
                            mock.patch.dict(os.environ, STUB_DIR=str(self.stub_dir), STUB_CASE=tag), \
                            mock.patch.object(evaluate.subprocess, "Popen", Child), \
                            contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                        result = evaluate.run_probe("grab", "claude", "sonnet", self.evidence, 10)
                    self.assertEqual(result, 130 if inject else 2)
                    self.assertIn("reaped", events)
                    self.assertNotIn("terminate", events)
                    (run,) = set(self.runs()) - before
                    receipt = self.execution(run)
                    self.assertEqual(receipt["client"]["returncode"], 0)
                    self.assertTrue(receipt["client"]["reaped"])
                    self.assertFalse(receipt["client"]["stop_requested"])
                    self.assertFalse(receipt["client"]["stopped"])
                    self.assertFalse(receipt["scoring"]["ran"])
                finally:
                    # The direct client waited for the descendant to open its
                    # control reader. EOF now releases precisely this fixture.
                    os.close(control_fd)
                    try:
                        with selectors.DefaultSelector() as selector:
                            selector.register(released_fd, selectors.EVENT_READ)
                            self.assertTrue(selector.select(10), "owned descendant did not acknowledge release")
                        self.assertEqual(os.read(released_fd, 16), b"released")
                    finally:
                        os.close(released_fd)

    def test_timeout_stops_and_reaps_the_ready_direct_client(self):
        process, child = self.blocked_probe("--timeout", "3")
        stdout, stderr = process.communicate(timeout=10)
        self.assertEqual(process.returncode, 2, (stdout, stderr))
        receipt = self.execution()
        self.assertEqual((receipt["stage"], receipt["outcome"], receipt["exit_code"]), ("client", "timeout", 2))
        self.assertEqual(receipt["client"]["pid"], child)
        self.assertEqual(receipt["client"]["stop_requested"], "timeout")
        self.assertTrue(receipt["client"]["stopped"])
        self.assertTrue(receipt["client"]["reaped"])
        self.assertFalse(receipt["scoring"]["ran"])
        self.assertEqual((self.stub_dir / "stopped").read_text(), str(int(signal.SIGTERM)))
        with self.assertRaises(ProcessLookupError):
            os.kill(child, 0)
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())

    def test_sigint_exits_130_and_reaps_a_client_that_ignores_termination(self):
        process, child = self.blocked_probe("--timeout", "30", ignore_term=True)
        process.send_signal(signal.SIGINT)
        stdout, stderr = process.communicate(timeout=10)
        self.assertEqual(process.returncode, 130, (stdout, stderr))
        receipt = self.execution()
        self.assertEqual((receipt["stage"], receipt["outcome"], receipt["exit_code"]), ("client", "interrupted", 130))
        self.assertEqual(receipt["client"]["pid"], child)
        self.assertEqual(receipt["client"]["returncode"], -signal.SIGKILL)
        self.assertEqual(receipt["client"]["stop_requested"], "interrupted")
        self.assertTrue(receipt["client"]["stopped"])
        self.assertTrue(receipt["client"]["reaped"])
        self.assertFalse(receipt["scoring"]["ran"])
        with self.assertRaises(ProcessLookupError):
            os.kill(child, 0)
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())

    def test_a_truncated_stdout_answer_cannot_pass_its_valid_json_prefix(self):
        self.respond(json.dumps(self.answers) + "\n" + " " * (1024 * 1024))
        result = self.run_probe()
        self.assertEqual(result.returncode, 2, result.stderr)
        receipt = self.execution()
        self.assertEqual(receipt["outcome"], "unusable")
        self.assertTrue(receipt["diagnostics"]["stdout"]["truncated"])
        self.assertTrue(receipt["answer"]["truncated"])
        self.assertFalse(receipt["scoring"]["ran"])
        self.assertLessEqual((self.runs()[0] / "response.txt").stat().st_size, 1024 * 1024)
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())

    def test_a_truncated_codex_answer_cannot_pass_and_its_intermediate_is_removed(self):
        self.respond(json.dumps(self.answers) + "\n" + " " * (1024 * 1024))
        result = self.run_probe(agent="codex", model="gpt-6.1-sol")
        self.assertEqual(result.returncode, 2, result.stderr)
        receipt = self.execution()
        self.assertTrue(receipt["answer"]["truncated"])
        self.assertFalse(receipt["scoring"]["ran"])
        self.assertFalse((self.runs()[0] / "last-message.txt").exists())
        self.assertLessEqual((self.runs()[0] / "response.txt").stat().st_size, 1024 * 1024)
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())

    def test_an_answer_that_exceeds_the_bound_after_redaction_cannot_pass(self):
        # Redaction can expand a short recognized token. Clipping the result
        # must not turn its valid JSON prefix into a passing complete answer.
        self.respond(json.dumps(self.answers) + (" sk-" + "a") * 100000)
        self.assertLess((self.stub_dir / "response").stat().st_size, 1024 * 1024)
        for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
            with self.subTest(agent=agent):
                before = set(self.runs())
                result = self.run_probe(agent=agent, model=model)
                self.assertEqual(result.returncode, 2, result.stderr)
                (run,) = set(self.runs()) - before
                receipt = self.execution(run)
                self.assertTrue(receipt["answer"]["truncated"])
                self.assertFalse(receipt["scoring"]["ran"])
                self.assertFalse((run / "outcomes.json").exists())

    def test_redaction_cannot_hide_additional_or_malformed_json_from_the_scorer(self):
        for suffix in ("\nAuthorization: Bearer {}", "\npassword={broken"):
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                with self.subTest(suffix=suffix, agent=agent):
                    self.respond(json.dumps(self.answers) + suffix)
                    before = set(self.runs())
                    result = self.run_probe(agent=agent, model=model)
                    self.assertEqual(result.returncode, 2, "redaction hid an unusable original answer")
                    (run,) = set(self.runs()) - before
                    receipt = self.execution(run)
                    self.assertFalse(receipt["scoring"]["ran"])
                    self.assertFalse((run / "outcomes.json").exists())

    def test_quoted_and_serialized_credentials_are_redacted_in_supported_answer_wrappers(self):
        secrets = ("fixture-quoted-key-123", "fixture-quoted-header-456", "fixture spaced password 789")  # gitleaks:allow -- inert test markers
        answers = copy.deepcopy(self.answers)
        answers[self.rows[0]["id"]]["reason"] = (
            f'api_key="{secrets[0]}"\n' + json.dumps({"Authorization": "Bearer " + secrets[1]})
            + f'\npassword="{secrets[2]}"'
        )
        body = json.dumps(answers)
        for response in (body, "```json\n" + body + "\n```", "Answer: " + body):
            with self.subTest(wrapper=response[:12]):
                self.respond(response)
                before = set(self.runs())
                result = self.run_probe()
                self.assertEqual(result.returncode, 0, result.stderr)
                (run,) = set(self.runs()) - before
                self.execution(run)
                retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                for secret in secrets:
                    self.assertFalse(secret in retained, "a quoted synthetic credential survived redaction")
                self.assertTrue(json.loads((run / "outcomes.json").read_text()))

    def test_header_and_provider_boundaries_keep_recognized_credentials_private(self):
        marker = "fixture-extra-754"
        reasons = (f"Proxy-Authorization: Basic {marker}", f"prefix-sk-{marker}",
                   f'Authorization: Bearer "{marker}"', json.dumps({"Authorization": " Bearer " + marker}))
        for reason in reasons:
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                with self.subTest(reason=reason, agent=agent):
                    answers = copy.deepcopy(self.answers)
                    answers[self.rows[0]["id"]]["reason"] = reason
                    self.respond(json.dumps(answers))
                    before = set(self.runs())
                    result = self.run_probe(agent=agent, model=model)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    (run,) = set(self.runs()) - before
                    self.execution(run)
                    retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                    self.assertFalse(marker in retained, "a recognized credential boundary leaked its synthetic marker")

    def test_unterminated_quoted_output_still_redacts_recognized_credentials(self):
        marker = "fixture-unclosed-value-321"
        self.python_stub('''
            import os
            from pathlib import Path
            import sys
            sys.stdin.buffer.read()
            payload = (Path(os.environ["STUB_DIR"]) / "response").read_text()
            sys.stdout.write(payload)
            sys.stderr.write(payload)
            sys.exit(int(os.environ["STUB_EXIT"]))
        ''')
        for payload in ('"broken api_key=' + marker, '"broken Authorization: Bearer ' + marker):
            for client_exit in ("0", "3"):
                with self.subTest(payload=payload[:25], client_exit=client_exit):
                    self.respond(payload)
                    before = set(self.runs())
                    result = self.run_probe(env={"STUB_EXIT": client_exit})
                    self.assertEqual(result.returncode, 2, result.stderr)
                    (run,) = set(self.runs()) - before
                    receipt = self.execution(run)
                    self.assertFalse(receipt["scoring"]["ran"])
                    retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                    self.assertFalse(marker in retained, "an unterminated quote exposed a synthetic credential")
                    self.assertFalse((run / "outcomes.json").exists())

    def test_quoted_key_context_survives_incomplete_and_unquoted_values(self):
        self.echoing_stub()
        marker = "fixture-missing-end"
        payloads = ('{"Authorization":"Bearer ' + marker, '{"api_key":"' + marker,
                    '"api_key"=' + marker, '{"Authorization":Bearer ' + marker)
        for payload in payloads:
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                for client_exit in ("0", "3"):
                    with self.subTest(payload=payload[:25], agent=agent, client_exit=client_exit):
                        self.respond(payload)
                        before = set(self.runs())
                        result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                        self.assertEqual(result.returncode, 2, result.stderr)
                        (run,) = set(self.runs()) - before
                        receipt = self.execution(run)
                        self.assertFalse(receipt["scoring"]["ran"])
                        retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                        self.assertFalse(marker in retained, "quoted-key context lost a synthetic credential")
                        self.assertFalse((run / "outcomes.json").exists())
                        self.assertFalse((run / "last-message.txt").exists())

    def test_decoded_reason_assignments_keep_their_quoted_value_context(self):
        self.echoing_stub()
        for reason, marker in (('"api_key"="fixture-equals"', "fixture-equals"),
                               ('''password='abc "def" fixture-suffix' ''', "fixture-suffix"),
                               ('{"Authorization":"Bearer fixture-unterminated', "fixture-unterminated"),
                               ('{"Authorization":"Bearer fixture-complete"}', "fixture-complete")):
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                with self.subTest(reason=reason, agent=agent):
                    answers = copy.deepcopy(self.answers)
                    answers[self.rows[0]["id"]]["reason"] = reason
                    self.respond(json.dumps(answers))
                    before = set(self.runs())
                    result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": "0"})
                    self.assertEqual(result.returncode, 0, result.stderr)
                    (run,) = set(self.runs()) - before
                    self.execution(run)
                    retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                    self.assertFalse(marker in retained, "a decoded reason lost its credential value boundary")
                    self.assertTrue(json.loads((run / "response.txt").read_text()))
                    self.assertTrue(json.loads((run / "outcomes.json").read_text()))

    def test_quoted_keys_cover_intervening_values_before_the_next_quote(self):
        self.echoing_stub()
        for reason, marker in (('"api_key"=fixture-unquoted "next"', "fixture-unquoted"),
                               ('"Authorization": Bearer "fixture-inner"', "fixture-inner")):
            answers = copy.deepcopy(self.answers)
            answers[self.rows[0]["id"]]["reason"] = reason
            self.respond(json.dumps(answers))
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                for client_exit, wrapper_exit in (("0", 0), ("3", 2)):
                    with self.subTest(reason=reason, agent=agent, client_exit=client_exit):
                        before = set(self.runs())
                        result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                        self.assertEqual(result.returncode, wrapper_exit, result.stderr)
                        (run,) = set(self.runs()) - before
                        self.execution(run)
                        retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                        self.assertFalse(marker in retained, "an intervening value lost quoted-key context")
                        if client_exit == "0":
                            self.assertTrue(json.loads((run / "response.txt").read_text()))
                            self.assertTrue(json.loads((run / "outcomes.json").read_text()))

    def test_json_escaped_header_whitespace_is_redacted_before_reserialization(self):
        self.echoing_stub()
        marker = "fixture-space"
        answers = copy.deepcopy(self.answers)
        answers[self.rows[0]["id"]]["reason"] = r'{"Authorization":"Bearer\u0020fixture-space"}'
        self.respond(json.dumps(answers))
        for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
            for client_exit, wrapper_exit in (("0", 0), ("3", 2)):
                with self.subTest(agent=agent, client_exit=client_exit):
                    before = set(self.runs())
                    result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                    self.assertEqual(result.returncode, wrapper_exit, result.stderr)
                    (run,) = set(self.runs()) - before
                    self.execution(run)
                    retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                    self.assertFalse(marker in retained, "serialized whitespace bypassed decoded header redaction")

    def test_json_whitespace_between_a_decoded_label_and_separator_is_recognized(self):
        self.echoing_stub()
        marker = "fixture-multiline-key"
        reasons = ('{"Authorization"\n:\n"Bearer ' + marker + '"}',
                   '"api_key"\n=\n"' + marker + '"')
        for reason in reasons:
            answers = copy.deepcopy(self.answers)
            answers[self.rows[0]["id"]]["reason"] = reason
            self.respond(json.dumps(answers))
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                for client_exit, wrapper_exit in (("0", 0), ("3", 2)):
                    with self.subTest(agent=agent, client_exit=client_exit, reason=reason[:20]):
                        before = set(self.runs())
                        result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                        self.assertEqual(result.returncode, wrapper_exit, result.stderr)
                        (run,) = set(self.runs()) - before
                        self.execution(run)
                        retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                        self.assertFalse(marker in retained, "multiline whitespace bypassed a decoded credential label")

    def test_encoded_key_assignments_inside_free_text_are_opaque(self):
        self.echoing_stub()
        reasons = (r'{"\u0061pi_key":"fixture-nested"}',
                   r'prefix "\u0061pi_key"=fixture-nested',
                   r'{"\u0041uthorization":"Bearer fixture-nested')
        for reason in reasons:
            answers = copy.deepcopy(self.answers)
            answers[self.rows[0]["id"]]["reason"] = reason
            self.respond(json.dumps(answers))
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                with self.subTest(reason=reason[:25], agent=agent):
                    before = set(self.runs())
                    result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": "0"})
                    self.assertEqual(result.returncode, 0, result.stderr)
                    (run,) = set(self.runs()) - before
                    self.execution(run)
                    retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                    self.assertFalse("fixture-nested" in retained, "an encoded free-text label exposed a synthetic credential")
                    self.assertTrue(json.loads((run / "response.txt").read_text()))

    def test_ambiguous_multiline_diagnostics_mask_the_credential_remainder(self):
        self.echoing_stub()
        payload = ('ordinary prefix\n"api_key" = fixture-first-line\n'
                   'fixture-continuation\ntrailing ordinary detail\n')
        self.respond(payload)
        for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
            with self.subTest(agent=agent):
                before = set(self.runs())
                result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": "3"})
                self.assertEqual(result.returncode, 2, result.stderr)
                (run,) = set(self.runs()) - before
                receipt = self.execution(run)
                self.assertFalse(receipt["scoring"]["ran"])
                for name in ("stdout.log", "stderr.log"):
                    retained = (run / name).read_text()
                    self.assertTrue(retained.startswith("ordinary prefix\n"))
                    self.assertIn("[REDACTED]", retained)
                    self.assertNotIn("fixture-first-line", retained)
                    self.assertNotIn("fixture-continuation", retained)
                    self.assertNotIn("trailing ordinary detail", retained)

    def test_credential_label_prose_is_omitted_inside_supported_wrappers(self):
        reasons = ('The "password:" label is only a prompt.',
                   "Don't treat the 'api_key:' label as a supplied value.",
                   'A quoted "Authorization:" label has no header value.')
        for index, reason in enumerate(reasons):
            answers = copy.deepcopy(self.answers)
            answers[self.rows[0]["id"]]["reason"] = reason
            body = json.dumps(answers, indent=2) + "\n"
            response = (body, "[note] Answer:\n" + body, "Before\n```json\n" + body + "```\nAfter")[index]
            self.respond(response)
            expected = copy.deepcopy(answers)
            expected[self.rows[0]["id"]]["reason"] = "[REDACTED]"
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                with self.subTest(reason=reason, agent=agent):
                    before = set(self.runs())
                    result = self.run_probe(agent=agent, model=model)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    (run,) = set(self.runs()) - before
                    self.execution(run)
                    retained = (run / "response.txt").read_text()
                    decoded, _ = json.JSONDecoder().raw_decode(retained[retained.index("{"):])
                    self.assertEqual(decoded, expected)
                    self.assertEqual(json.loads((run / "outcomes.json").read_text()), expected)

    def test_duplicate_json_keys_cannot_hide_an_earlier_retained_credential(self):
        self.echoing_stub()
        marker = "fixture-first-copy"
        self.respond('{"reason":"api_key=' + marker + '","reason":"ordinary"}')
        for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
            with self.subTest(agent=agent):
                before = set(self.runs())
                result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": "0"})
                self.assertEqual(result.returncode, 2, result.stderr)
                (run,) = set(self.runs()) - before
                receipt = self.execution(run)
                self.assertFalse(receipt["scoring"]["ran"])
                retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                self.assertFalse(marker in retained, "JSON parsing discarded an earlier credential-bearing value")

    def test_escaped_credential_names_in_unparseable_json_are_omitted(self):
        self.echoing_stub()
        marker = "fixture-encoded-key"
        payloads = (r'{"\u0061pi_key":"fixture-encoded-key',
                    r'{"\u0041uthorization":"Bearer fixture-encoded-key',
                    r'{"reason":"x","\u0061pi_key":"fixture-encoded-key","reason":"y"}',
                    r'prefix "\u0061pi_key"=fixture-encoded-key')
        for payload in payloads:
            self.respond(payload)
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                for client_exit in ("0", "3"):
                    with self.subTest(payload=payload[:28], agent=agent, client_exit=client_exit):
                        before = set(self.runs())
                        result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": client_exit})
                        self.assertEqual(result.returncode, 2, result.stderr)
                        (run,) = set(self.runs()) - before
                        receipt = self.execution(run)
                        self.assertFalse(receipt["scoring"]["ran"])
                        retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                        self.assertFalse(marker in retained, "an undecodable field name exposed a synthetic credential")

    def test_real_unicode_is_preserved_and_raw_escape_examples_are_omitted(self):
        native = r'{"\u0073ymbol":"\u2603"}'
        example = r'{"symbol":"\u2603","note":"ordinary"}'
        self.assertEqual(evaluate.redact(native), native)
        self.assertEqual(evaluate.redact_values({"reason": example}), {"reason": "[REDACTED]"})
        self.echoing_stub()
        answers = copy.deepcopy(self.answers)
        answers[self.rows[0]["id"]]["reason"] = "A snowman \N{SNOWMAN} is real decoded Unicode."
        response = json.dumps(answers, indent=2, ensure_ascii=False) + "\n"
        for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
            with self.subTest(agent=agent):
                self.respond(response)
                before = set(self.runs())
                result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": "0"})
                self.assertEqual(result.returncode, 0, result.stderr)
                (run,) = set(self.runs()) - before
                self.execution(run)
                self.assertTrue((run / "response.txt").read_text() == response,
                                "ordinary decoded Unicode examples were changed")

                self.respond(r"Trace renders \u2603 here")
                before = set(self.runs())
                result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": "0"})
                self.assertEqual(result.returncode, 2, result.stderr)
                (run,) = set(self.runs()) - before
                receipt = self.execution(run)
                self.assertFalse(receipt["scoring"]["ran"])
                for name in ("response.txt", "stdout.log", "stderr.log"):
                    retained = (run / name).read_text()
                    self.assertIn("[REDACTED]", retained)
                    self.assertNotIn(r"\u2603", retained)

    def test_a_complete_header_cut_by_the_real_capture_limit_keeps_its_credential_private(self):
        self.echoing_stub()
        header, prefix = b'{"Authorization":"Bearer ', b"fixture-cutoff"
        payload = b"x" * (1024 * 1024 - len(header) - len(prefix)) + header + prefix + b'-tail"}'
        (self.stub_dir / "response").write_bytes(payload)
        for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
            with self.subTest(agent=agent):
                before = set(self.runs())
                result = self.run_probe(agent=agent, model=model, env={"STUB_EXIT": "3"})
                self.assertEqual(result.returncode, 2, result.stderr)
                (run,) = set(self.runs()) - before
                receipt = self.execution(run)
                self.assertTrue(receipt["diagnostics"]["stderr"]["truncated"])
                self.assertFalse(receipt["scoring"]["ran"])
                retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                self.assertFalse(prefix.decode() in retained, "a cut-off synthetic credential prefix survived")
                self.assertFalse((run / "last-message.txt").exists())

    def test_credential_prose_omissions_keep_retained_json_valid(self):
        for reason in ("Wait for the password:", 'Wait for the password:"', 'The label is "password:"'):
            answers = copy.deepcopy(self.answers)
            answers[self.rows[0]["id"]]["reason"] = reason
            response = json.dumps(answers, indent=2) + "\n"
            self.respond(response)
            expected = copy.deepcopy(answers)
            expected[self.rows[0]["id"]]["reason"] = "[REDACTED]"
            for agent, model in (("claude", "sonnet"), ("codex", "gpt-6.1-sol")):
                with self.subTest(reason=reason, agent=agent):
                    before = set(self.runs())
                    result = self.run_probe(agent=agent, model=model)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    (run,) = set(self.runs()) - before
                    self.execution(run)
                    retained = (run / "response.txt").read_text()
                    self.assertEqual(json.loads(retained), expected)
                    self.assertIn("[REDACTED]", retained)
                    if agent == "claude":
                        self.assertEqual(json.loads((run / "stdout.log").read_text()), expected)
                    self.assertEqual(json.loads((run / "outcomes.json").read_text()), expected)

    def test_sigint_during_answer_scoring_or_finalization_matches_the_receipt(self):
        self.respond(json.dumps(self.answers))
        original_write = evaluate.private_write
        for target, scoring_ran in (("run.json", False), ("response.txt", False),
                                    ("outcomes.json", False), ("score.txt", True), ("execution.json", True)):
            with self.subTest(target=target):
                raised = False

                def write_then_interrupt(path, text):
                    nonlocal raised
                    original_write(path, text)
                    if path.name == target and text.strip() and not raised:
                        raised = True
                        signal.raise_signal(signal.SIGINT)

                before = set(self.runs())
                # Absolute fake executable: this direct-call seam can never
                # fall through to an installed native agent.
                with mock.patch.object(evaluate, "agent_command", return_value=[str(self.bin / "claude")]), \
                        mock.patch.dict(os.environ, STUB_DIR=str(self.stub_dir), STUB_EXIT=""), \
                        mock.patch.object(evaluate, "private_write", side_effect=write_then_interrupt), \
                        contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                    result = evaluate.run_probe("grab", "claude", "sonnet", self.evidence, 5)
                self.assertTrue(raised, "the interruption seam was not exercised")
                self.assertEqual(result, 130, "late SIGINT was ignored")
                (run,) = set(self.runs()) - before
                receipt = self.execution(run)
                self.assertEqual((receipt["outcome"], receipt["exit_code"]), ("interrupted", 130))
                self.assertEqual(receipt["scoring"]["ran"], scoring_ran)
                if target == "response.txt":
                    self.assertFalse((run / "outcomes.json").exists())

    def test_sigint_during_the_final_error_summary_matches_the_receipt(self):
        self.respond(json.dumps(self.answers))
        original_print = print
        raised = False

        def print_then_interrupt(*args, **kwargs):
            nonlocal raised
            original_print(*args, **kwargs)
            if args and str(args[0]).startswith("Probe run: ") and not raised:
                raised = True
                signal.raise_signal(signal.SIGINT)

        with mock.patch.object(evaluate, "agent_command", return_value=[str(self.bin / "claude")]), \
                mock.patch.dict(os.environ, STUB_DIR=str(self.stub_dir), STUB_EXIT="3"), \
                mock.patch("builtins.print", side_effect=print_then_interrupt), \
                contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            result = evaluate.run_probe("grab", "claude", "sonnet", self.evidence, 5)
        self.assertTrue(raised, "the final-summary interruption seam was not exercised")
        self.assertEqual(result, 130, "SIGINT during the final error summary was ignored")
        receipt = self.execution()
        self.assertEqual((receipt["outcome"], receipt["exit_code"]), ("interrupted", 130))
        self.assertEqual(receipt["client"]["returncode"], 3)
        self.assertFalse(receipt["scoring"]["ran"])

    def test_a_long_ordinary_hyphenated_diagnostic_does_not_stall_finalization(self):
        diagnostic = "x-" * 32768
        (self.stub_dir / "diagnostic").write_text(diagnostic)
        self.python_stub('''
            import os
            from pathlib import Path
            import sys
            sys.stdin.buffer.read()
            sys.stderr.write((Path(os.environ["STUB_DIR"]) / "diagnostic").read_text())
            sys.exit(3)
        ''')
        argv, environment = self.probe_invocation()
        try:
            result = subprocess.run(argv, capture_output=True, text=True, env=environment, timeout=8)
        except subprocess.TimeoutExpired:
            self.fail("ordinary diagnostic stalled terminal receipt finalization beyond 8 seconds")
        self.assertEqual(result.returncode, 2, result.stderr)
        self.execution()
        self.assertEqual((self.runs()[0] / "stderr.log").read_text(), diagnostic)

    def test_codex_diagnostics_are_bounded_separately_from_its_complete_answer(self):
        self.respond(json.dumps(self.answers))
        self.python_stub('''
            import os
            from pathlib import Path
            import sys
            sys.stdin.buffer.read()
            output = Path(sys.argv[sys.argv.index("-o") + 1])
            output.write_bytes((Path(os.environ["STUB_DIR"]) / "response").read_bytes())
            sys.stdout.buffer.write(b"diagnostic " * 110000)
            sys.stderr.buffer.write(b"diagnostic " * 110000)
        ''', agent="codex")
        result = self.run_probe(agent="codex", model="gpt-6.1-sol")
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = self.execution()
        self.assertEqual(receipt["outcome"], "pass")
        for name in ("stdout", "stderr"):
            self.assertTrue(receipt["diagnostics"][name]["truncated"])
        self.assertFalse(receipt["answer"]["truncated"])
        self.assertTrue(receipt["scoring"]["ran"])
        self.assertFalse((self.runs()[0] / "last-message.txt").exists())

    def test_invalid_utf8_after_a_valid_json_answer_is_unusable(self):
        (self.stub_dir / "response").write_bytes(json.dumps(self.answers).encode() + b"\xff")
        result = self.run_probe()
        self.assertEqual(result.returncode, 2, result.stderr)
        receipt = self.execution()
        self.assertEqual(receipt["outcome"], "unusable")
        self.assertFalse(receipt["scoring"]["ran"])
        self.assertFalse((self.runs()[0] / "outcomes.json").exists())

    def test_recognized_credentials_are_redacted_from_artifacts_and_terminal_summaries(self):
        secrets = ("fixture-bearer-value-123", "fixture-assignment-value-456", "sk-" + "proj-" + "fixture" * 8)
        diagnostic = f"ordinary diagnostic\nAuthorization: Bearer {secrets[0]}\napi_key={secrets[1]}\n{secrets[2]}\n"
        answers = copy.deepcopy(self.answers)
        answers[self.rows[0]["id"]]["reason"] = diagnostic
        self.respond(json.dumps(answers))
        (self.stub_dir / "diagnostic").write_text(diagnostic)
        self.python_stub('''
            import os
            from pathlib import Path
            import sys
            sys.stdin.buffer.read()
            root = Path(os.environ["STUB_DIR"])
            sys.stdout.write((root / "response").read_text())
            sys.stderr.write((root / "diagnostic").read_text())
            sys.exit(int(os.environ["STUB_EXIT"]))
        ''')
        for client_exit, wrapper_exit in (("0", 0), ("3", 2)):
            with self.subTest(client_exit=client_exit):
                before = set(self.runs())
                result = self.run_probe(env={"STUB_EXIT": client_exit})
                self.assertEqual(result.returncode, wrapper_exit, result.stderr)
                (run,) = set(self.runs()) - before
                self.execution(run)
                self.assertIn("ordinary diagnostic", (run / "stderr.log").read_text())
                self.assertIn("[REDACTED]", (run / "stderr.log").read_text())
                retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                for secret in secrets:
                    self.assertFalse(secret in retained, "a synthetic credential survived redaction")
                if client_exit == "0":
                    self.assertIn("ordinary diagnostic", json.loads((run / "outcomes.json").read_text())[
                        self.rows[0]["id"]]["reason"])

    def test_redaction_handles_chunk_boundaries_and_a_credential_cut_by_the_retention_limit(self):
        header = b"\nAuthorization: Bearer "
        token = b"fixture-boundary-credential-" + b"z" * 64
        self.python_stub('''
            import os
            from pathlib import Path
            import sys
            sys.stdin.buffer.read()
            sys.stderr.buffer.write((Path(os.environ["STUB_DIR"]) / "diagnostic").read_bytes())
            sys.exit(3)
        ''')
        for offset, truncated in ((65536 - 8, False), (1024 * 1024 - len(header) - 24, True)):
            with self.subTest(offset=offset):
                (self.stub_dir / "diagnostic").write_bytes(b"x" * offset + header + token + b"\n")
                before = set(self.runs())
                result = self.run_probe()
                self.assertEqual(result.returncode, 2, result.stderr)
                (run,) = set(self.runs()) - before
                receipt = self.execution(run)
                self.assertEqual(receipt["diagnostics"]["stderr"]["truncated"], truncated)
                retained = result.stdout + result.stderr + "".join(path.read_text() for path in run.iterdir())
                self.assertNotIn("fixture-boundary-", retained)
                self.assertIn("[REDACTED]", (run / "stderr.log").read_text())
                self.assertFalse(receipt["scoring"]["ran"])

    def test_private_modes_hold_with_a_permissive_umask(self):
        self.respond(json.dumps(self.answers))
        argv, environment = self.probe_invocation()
        result = subprocess.run(argv, capture_output=True, text=True, env=environment, umask=0)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.execution()

    def test_evidence_inside_the_repository_is_refused(self):
        self.respond(json.dumps(self.answers))
        self.evidence = evaluate.SOURCE / "tests" / "probe-evidence-should-not-exist"
        result = self.run_probe()
        self.assertEqual(result.returncode, 2)
        self.assertFalse(self.evidence.exists())
        self.assertFalse(self.stub_dir.joinpath("argv").exists())


if __name__ == "__main__":
    unittest.main()
