"""Execute the invented fragment walkthrough with existing native consumers.

This checks example/configuration compatibility, not a model's interview choices.
"""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1]


class SetupWalkthrough(unittest.TestCase):
    def test_private_fragment_resolves_without_activating_live_fixture(self):
        with tempfile.TemporaryDirectory(prefix="setup-walkthrough-") as temporary:
            root = Path(temporary)
            home = root / "home"
            home.mkdir()
            provider = home / ".claude"
            provider.mkdir()
            (provider / "owner-file").write_text("invented owner state\n")
            live = home / ".gitconfig"
            first, last = root / "first.gitconfig", root / "last.gitconfig"
            first.write_text('[alias]\n    owner = status\n')
            last.write_text('[llmctx]\n    repo = /invented/existing-project\n'
                            '    claudeAccount = existing=~/.claude-existing\n'
                            '    codexAccount = existing=~/.codex-existing\n'
                            '[llmctx "skillBundle.claude.existing"]\n    value = website\n'
                            '[llmctx "skillBundle.codex.existing"]\n    value = fintech\n')
            env = {key: value for key, value in os.environ.items()
                   if not key.startswith("GIT_CONFIG_") and key not in ("GIT_DIR", "GIT_WORK_TREE")}
            env.update(HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"),
                       XDG_DATA_HOME=str(home / ".local/share"), XDG_CACHE_HOME=str(home / ".cache"),
                       XDG_STATE_HOME=str(home / ".local/state"), GIT_CONFIG_NOSYSTEM="1",
                       GIT_CONFIG_GLOBAL=str(live), PYTHONDONTWRITEBYTECODE="1")

            def run(*args, expected=0):
                result = subprocess.run(args, env=env, cwd=root, capture_output=True, text=True)
                self.assertEqual(result.returncode, expected, result.stderr)
                return result.stdout

            run("git", "config", "--file", str(live), "--add", "include.path", str(first))
            run("git", "config", "--file", str(live), "--add", "include.path", str(last))
            before = {path: path.read_bytes() for path in home.rglob("*") if path.is_file()}
            before.update({first: first.read_bytes(), last: last.read_bytes()})

            # These two files are the approved invented private output, outside HOME.
            private = root / "Private config's worktree"
            private.mkdir(mode=0o700)
            fragment, note = private / "setup.gitconfig", private / "setup.md"
            example = (SOURCE / "skills/setup-harness/EXAMPLE.md").read_text()
            fragment.write_text(re.search(r"```gitconfig\n(.*?)\n```", example, re.S).group(1) + "\n")
            note.write_text(example[example.index("## Proposed setup note"):])
            fragment.chmod(0o600)
            note.chmod(0o600)
            staged = {fragment: fragment.read_bytes(), note: note.read_bytes()}
            self.assertEqual(before, {path: path.read_bytes() for path in before})

            # Validation selects a separate global file, preserving the original includes.
            validation = root / "validation.gitconfig"
            validation.write_bytes(live.read_bytes())
            run("git", "config", "--file", str(validation), "--add", "include.path", str(fragment))
            env["GIT_CONFIG_GLOBAL"] = str(validation)
            initial_includes = run("git", "config", "--global", "--includes", "--get-all", "include.path")
            self.assertEqual(initial_includes.splitlines(), [str(first), str(last), str(fragment)])

            # Repeated reads verify stable resolution, not an executed model interview.
            for _ in range(2):
                for provider_name in ("claude", "codex"):
                    output = run("bash", str(SOURCE / "bin/account.sh"), "list", "--provider", provider_name, "--json")
                    accounts = [json.loads(line) for line in output.splitlines()]
                    self.assertEqual([row["name"] for row in accounts], ["default", "existing", "acme"])
                    self.assertEqual(accounts[2]["dir"], str(home / "Agent Homes" / ("Acme's " + provider_name)))
                    self.assertEqual(accounts[1]["dir"], str(home / ("." + provider_name + "-existing")))
                    self.assertFalse(accounts[2]["exists"])
                selections = run("bash", "-c", 'source "$1/bin/lib/skills.sh"; '
                                 'for spec in "claude acme" "codex acme" "claude default" "codex default" "claude existing" "codex existing"; do '
                                 'read -r provider account <<<"$spec"; '
                                 'llmctx_bundle_selection "$provider" "$account" "" "$1/skills/bundles.conf"; done',
                                 "walkthrough", str(SOURCE))
                self.assertEqual(selections.splitlines(), ["website", "platform", "core", "core", "website", "fintech"])
                self.assertEqual(run("git", "config", "--global", "--includes", "alias.owner").strip(), "status")
                self.assertEqual(run("git", "config", "--global", "--includes", "llmctx.repo").strip(), "/invented/existing-project")
                self.assertEqual(run("git", "config", "--global", "--includes", "--get-all", "include.path"), initial_includes)
                self.assertEqual(staged, {path: path.read_bytes() for path in staged})
            self.assertEqual(before, {path: path.read_bytes() for path in before})
            self.assertEqual({path for path in home.rglob("*") if path.is_file()}, set(before) - {first, last})
            self.assertFalse((home / ".codex").exists())
            self.assertFalse((home / "Agent Homes").exists())

            # The documented argument-based writer preserves apostrophes and shell syntax as data.
            writer = root / "writer.gitconfig"
            value = "acme=" + str(home / "Agent Homes" / "Acme's $(touch should-not-exist)")
            run("git", "config", "--file", str(writer), "--add", "llmctx.codexAccount", value)
            self.assertEqual(run("git", "config", "--file", str(writer), "--get", "llmctx.codexAccount").rstrip("\n"), value)
            self.assertFalse((root / "should-not-exist").exists())


if __name__ == "__main__":
    unittest.main()
