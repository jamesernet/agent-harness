#!/usr/bin/env bash
set -euo pipefail
# The compatibility surface (#780): what a release within a major version may
# not break. The Release section of docs/operations.md states the rule; the
# list is SURFACE below, and nowhere else. A listed name that is gone fails
# here, so a deliberate break edits this list, where review and the tag subject
# see it. A deprecated name stays listed until it is removed.
#
# Read-only commands run, in an isolated home and Git configuration: the JSON
# fields come from real output, and the policy keys `explain` resolves are read
# back through it. The rest is checked in the code. No subcommand is run to see
# that it answers, because some act on any argument: `install --help` installs.
# A name that is still there but means something else passes.
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-compat-surface.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "compatibility surface test failed: $*" >&2
  exit 1
}

check() {
  python3 - "$1" "$2" <<'PYTHON'
import json
import os
import pathlib
import re
import subprocess
import sys

root = pathlib.Path(sys.argv[1]).resolve()
scratch = pathlib.Path(sys.argv[2]).resolve()

# The surface. Each name comes with what it promises: a subcommand with its
# words and flags, a policy key with the value `explain` reads back.
SURFACE = {
    "installer": {"install.sh": "install"},
    # subcommand -> the words and flags its `--help` lines promise
    "agent-harness": {
        "install": ["--account"],
        "version": ["--json"],
        "doctor": ["--json", "--quiet", "--account"],
        "runner": ["render", "describe", "hooks", "local-config", "discover",
                   "--repo", "--expect", "--executable", "--timeout"],
        "queue": ["overlap"],
        "explain": [],
        "account": ["list", "add", "remove", "--provider", "--json"],
        "skills": ["install", "--dev", "--bundle", "--account"],
        "agents": ["install", "--dev", "--provider", "--account"],
        "client": ["apply", "--check"],
        "context": ["apply", "--binding", "--check"],
        "vendor": ["check"],
        "env": ["check", "explain", "session"],
        "repo": ["diff", "--json"],
        "publish": ["sync", "--check", "--consumer", "--root", "--ref"],
        "msg": ["--from", "--print-from"],
        "delegate": ["--model", "--budget", "--timeout", "--local"],
        "session-title": [],
    },
    # subcommand -> the flags its header line promises
    "worktree.sh": {
        "new": [], "ls": [], "rm": [], "path": [],
        "status": ["--json"],
        "reclaim": ["--apply", "--idle-days", "--registered"],
        "sweep": [],
        "session-name": ["--unit"],
        "sessions": ["--json"],
    },
    ".llmctx.json": [
        "schemaVersion", "profile", "branchPolicy", "irreversiblePolicy",
        "outwardPolicy", "protectedBranches", "briefs", "claudeImport",
        "strandedExempt", "mergePolicy", "hooks", "environment",
    ],
    "git": [
        "llmctx.accountHook", "llmctx.accountRoute", "llmctx.branchPolicy",
        "llmctx.claudeAccount", "llmctx.codexAccount", "llmctx.contextProfile",
        "llmctx.irreversiblePolicy", "llmctx.mergePolicy", "llmctx.outwardPolicy",
        "llmctx.profile", "llmctx.protectedBranches", "llmctx.publish",
        "llmctx.repo", "llmctx.secretBoundCommand", "llmctx.sessionCode",
        "llmctx.skillBundle", "branch.<branch>.llmctxGrant",
    ],
    "work-context": [
        "context.id", "cloud.aws_profile", "cloud.aws_write_profile",
        "ai.agents_allowed", "ai.allow_code_egress", "providers.claude.policy",
        "providers.claude.account", "providers.claude.models",
        "providers.claude.max_effort",
        # legacy spellings, still read
        "aws.default_profile", "aws.write_profile", "providers.claude.mode",
    ],
    # JSON fields a consumer outside this repository reads (#780, 30 Dec 2026).
    # A field joins when a consumer starts reading it; adding one is allowed.
    "json": {
        "version --json": {"tag": None, "dirty": None},
        "doctor --json": {"healthy": None},
        "repo diff <repo> --json": {"repository": None, "compliant": None, "findings": list},
    },
}
# `explain` resolves these; the value is a non-default one, read back from
# .llmctx.json and from local Git configuration.
EXPLAINED = {
    "profile": ("client", "client"),
    "branchPolicy": ("ask", "ask"),
    "irreversiblePolicy": ("deny", "deny"),
    "outwardPolicy": ("deny", "deny"),
    "mergePolicy": ("queue", "queue"),
    "protectedBranches": (["trunk"], "trunk"),
}
CONTEXT_READERS = ("bin/lib/context-policy.sh", "bin/context-apply.sh")
DOC = "docs/operations.md"

problems = []


def text(relative):
    return (root / relative).read_text(encoding="utf-8", errors="replace")


def code(source):
    """The source without its heredocs, so usage text is not read as parsing."""
    return re.sub(r"<<-?\s*'?(\w+)'?.*?^\s*\1\s*$", "", source, flags=re.S | re.M)


BIN = {
    path.relative_to(root).as_posix(): path.read_text(encoding="utf-8", errors="replace")
    for path in sorted((root / "bin").rglob("*")) if path.is_file()
}


def tok(token):
    return rf"(?<![\w-]){re.escape(token)}(?![\w-])"


def parsed(token, sources):
    """A case pattern, a comparison or an argparse option that takes the token."""
    quoted = rf"[\"']?{re.escape(token)}[\"']?"
    pattern = (rf"(?:^|\|)\s*{quoted}\s*(?:\)|\|)|==\s*{quoted}(?![\w-])"
               rf"|add_argument\(\s*[\"']{re.escape(token)}[\"']")
    return any(re.search(pattern, code(body), re.M) for body in sources)


def isolated_env():
    home = scratch / "home"
    (home / ".config").mkdir(parents=True, exist_ok=True)
    gitconfig = scratch / "gitconfig"
    gitconfig.touch()
    env = {key: os.environ[key] for key in ("PATH", "TMPDIR", "LANG", "USER") if key in os.environ}
    env.update(HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"),
               GIT_CONFIG_GLOBAL=str(gitconfig), GIT_CONFIG_NOSYSTEM="1")
    return env


ENV = isolated_env()


def run(*args, cwd=None):
    return subprocess.run([str(root / "bin/agent-harness"), *args], cwd=cwd, env=ENV,
                          capture_output=True, text=True, timeout=120)


def git(*args):
    subprocess.run(["git", *args], env=ENV, check=True, capture_output=True)


# Installer: the root-level entry point still hands over to its subcommand.
for name, subcommand in SURFACE["installer"].items():
    path = root / name
    if not (path.is_file() and os.access(path, os.X_OK)):
        problems.append(f"`{name}` is not an executable file at the top of the tree")
    elif not re.search(rf'bin/agent-harness"?\s+{subcommand}\s+"\$@"', text(name)):
        problems.append(f"`{name}` no longer runs `agent-harness {subcommand}` with its arguments")

# agent-harness: dispatched to a script that exists, listed in --help with its
# words and flags, and each of those parsed somewhere under bin/.
dispatcher = text("bin/agent-harness")
help_text = run("--help").stdout
for name, tokens in SURFACE["agent-harness"].items():
    # The arm runs to the next line at the top-level arms' indent: the next arm or esac.
    arm = re.search(rf"^(\s*){re.escape(name)}\)\n(.*?)(?=^\1\S)", dispatcher, re.S | re.M)
    if not arm:
        problems.append(f"bin/agent-harness no longer dispatches `{name}`")
        continue
    targets = re.findall(r"\$SCRIPT_DIR/([\w.-]+)", arm.group(2))
    if not targets:
        problems.append(f"bin/agent-harness's `{name}` arm runs no script under bin/")
    for target in targets:
        if not os.access(root / "bin" / target, os.X_OK):
            problems.append(f"`{name}` runs bin/{target}, which is not an executable file")
    lines = "\n".join(l for l in help_text.splitlines() if re.match(rf"\s*agent-harness {re.escape(name)}(\s|$)", l))
    if not lines:
        problems.append(f"`agent-harness --help` no longer lists `{name}`")
        continue
    # The dispatcher arm, the scripts it runs and the scripts those name.
    scope = {"bin/agent-harness": arm.group(2)}
    for target in targets:
        body = BIN.get(f"bin/{target}", "")
        scope[f"bin/{target}"] = body
        for other, other_body in BIN.items():
            if re.search(tok(pathlib.PurePath(other).name), code(body)):
                scope[other] = other_body
    for token in tokens:
        if not re.search(tok(token), lines):
            problems.append(f"`agent-harness --help` no longer shows `{token}` for `{name}`")
        elif not parsed(token, scope.values()):
            problems.append(f"nothing `agent-harness {name}` runs parses `{token}`")

# worktree.sh: dispatched, in the header with its flags, each flag parsed.
worktree = text("bin/worktree.sh")
for name, flags in SURFACE["worktree.sh"].items():
    if not re.search(rf"^\s*{re.escape(name)}\)", worktree, re.M):
        problems.append(f"bin/worktree.sh no longer dispatches `{name}`")
    header = "\n".join(re.findall(rf"^#\s+worktree\.sh {re.escape(name)}(?:\s.*)?$", worktree, re.M))
    if not header:
        problems.append(f"bin/worktree.sh's header no longer lists `{name}`")
        continue
    for flag in flags:
        if not re.search(tok(flag), header):
            problems.append(f"bin/worktree.sh's header no longer shows `{flag}` for `{name}`")
        elif not parsed(flag, [worktree]):
            problems.append(f"bin/worktree.sh no longer parses `{flag}` (`{name}`)")

# .llmctx.json keys: read somewhere under bin/; the explained ones read back.
for key in SURFACE[".llmctx.json"]:
    if not any(re.search(rf"[.\"']{re.escape(key)}(?![\w])", body) for body in BIN.values()):
        problems.append(f"no script under bin/ reads the `.llmctx.json` key `{key}`")

# Git keys: read somewhere under bin/.
for key in SURFACE["git"]:
    needle = "llmctxGrant" if key == "branch.<branch>.llmctxGrant" else key
    if not any(re.search(rf"{re.escape(needle)}(?![\w])", body) for body in BIN.values()):
        problems.append(f"no script under bin/ reads the Git key `{key}`")


def explained(source, repo, wanted):
    for key, (_, shown) in EXPLAINED.items():
        result = run("explain", key, str(repo))
        line = result.stdout.strip()
        if result.returncode != 0 or line != f"{key} = {shown} (source: {wanted})":
            label = f"`.llmctx.json` key `{key}`" if source == "file" else f"Git key `llmctx.{key}`"
            problems.append(f"`explain {key}` does not read the {label} back: "
                            f"got {line or result.stderr.strip()!r}")


policy_repo = scratch / "policy-repo"
git("init", "-q", str(policy_repo))
policy = {"schemaVersion": 1, **{key: value for key, (value, _) in EXPLAINED.items()}}
(policy_repo / ".llmctx.json").write_text(json.dumps(policy) + "\n", encoding="utf-8")
explained("file", policy_repo, "repo-policy")

git_repo = scratch / "git-repo"
git("init", "-q", str(git_repo))
for key, (value, _) in EXPLAINED.items():
    git("-C", str(git_repo), "config", f"llmctx.{key}", " ".join(value) if isinstance(value, list) else value)
explained("git", git_repo, "git-local")

# Work-context keys: the section and the key both appear in a reader.
for name in SURFACE["work-context"]:
    section, key = name.rsplit(".", 1)
    table = section.rsplit(".", 1)[-1]
    readers = [text(r) for r in CONTEXT_READERS if (root / r).is_file()]
    if len(readers) != len(CONTEXT_READERS):
        problems.append("a work-context reader is missing; update CONTEXT_READERS in this test")
        break
    if not any(re.search(tok(key), r) and re.search(tok(table), r) for r in readers):
        problems.append(f"neither work-context reader reads `{name}`")

# JSON fields, from real output.
for command, fields in SURFACE["json"].items():
    args = [str(policy_repo) if word == "<repo>" else word for word in command.split()]
    result = run(*args)
    try:
        output = json.loads(result.stdout)
    except ValueError:
        problems.append(f"`{command}` printed no JSON (exit {result.returncode}): {result.stderr.strip()[:200]}")
        continue
    for field, kind in fields.items():
        if field not in output:
            problems.append(f"`{command}` no longer prints the field `{field}`")
        elif kind is not None and not isinstance(output[field], kind):
            problems.append(f"`{command}` prints `{field}` as {type(output[field]).__name__}, not {kind.__name__}")

if "tests/compatibility-surface-test.sh" not in text(DOC):
    problems.append(f"{DOC} no longer points at this test for the list")

if problems:
    sys.exit("\n".join(f"{p}. Restore it, or take it off the list in tests/compatibility-surface-test.sh "
                       "in the same change" for p in problems))
print("surface: " + ", ".join(f"{group}={len(names)}" for group, names in SURFACE.items()))
PYTHON
}

edit() {
  python3 - "$@" <<'PYTHON'
import pathlib
import sys

path, old, new = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
source = path.read_text(encoding="utf-8")
assert source.count(old) >= 1, f"{old!r} not found in {path}"
path.write_text(source.replace(old, new), encoding="utf-8")
PYTHON
}

# A fixture is a committed copy of the source, so `version --json` has a
# revision to report. Its Git runs with the isolated configuration and no hooks.
fixture() {
  rm -rf "$tmp/tree" "$tmp/scratch"
  mkdir -p "$tmp/scratch"
  copy_source_tree "$SRC" "$tmp/tree" bin docs install.sh standards rules skills templates vendor .llmctx.json
  : >"$tmp/gitconfig"
  GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 git -C "$tmp/tree" init -q
  GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 git -C "$tmp/tree" add -A
  GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 git -C "$tmp/tree" \
    -c user.name=fixture -c user.email=fixture@example.invalid -c core.hooksPath=/dev/null \
    -c commit.gpgsign=false commit -q -m fixture
}

# expect_failure <case> <expected text>: the fixture must fail, naming it.
expect_failure() {
  local out
  if out="$(check "$tmp/tree" "$tmp/scratch" 2>&1)"; then fail "$1 passed"; fi
  case "$out" in *"$2"*) ;; *) fail "$1 was not named: $out" ;; esac
}

mkdir -p "$tmp/real"
out="$(check "$SRC" "$tmp/real" 2>&1)" || fail "the tree does not keep its promised surface: $out"

# An untouched copy passes, so each failure below comes from its own edit.
fixture
out="$(check "$tmp/tree" "$tmp/scratch" 2>&1)" || fail "an untouched fixture failed: $out"

fixture
edit "$tmp/tree/bin/agent-harness" "  queue)" "  retired-queue)"
expect_failure "a removed subcommand" "no longer dispatches \`queue\`"

fixture
edit "$tmp/tree/bin/doctor.sh" "--quiet)" "--silent)"
expect_failure "a flag its subcommand no longer parses" "nothing \`agent-harness doctor\` runs parses \`--quiet\`"

fixture
edit "$tmp/tree/bin/worktree.sh" "#   worktree.sh sweep" "#   worktree.sh prune"
expect_failure "a worktree.sh subcommand gone from its header" "header no longer lists \`sweep\`"

fixture
find "$tmp/tree/bin" -type f -exec grep -l 'llmctx\.sessionCode' {} + | while IFS= read -r file; do
  edit "$file" "llmctx.sessionCode" "llmctx.sessionLabel"
done
expect_failure "a Git key no script reads" "\`llmctx.sessionCode\`"

fixture
edit "$tmp/tree/bin/lib/policy.sh" "'.mergePolicy // empty'" "'.mergeRule // empty'"
expect_failure "a policy key explain no longer reads" "\`explain mergePolicy\` does not read the \`.llmctx.json\` key"

fixture
edit "$tmp/tree/bin/lib/context-policy.sh" "allow_code_egress" "allow_egress"
expect_failure "a work-context key no reader reads" "\`ai.allow_code_egress\`"

fixture
edit "$tmp/tree/bin/repo-diff.sh" "compliant:\$compliant" "ok:\$compliant"
expect_failure "a dropped JSON field" "no longer prints the field \`compliant\`"

fixture
edit "$tmp/tree/docs/operations.md" "tests/compatibility-surface-test.sh" "tests/surface.sh"
expect_failure "a doc that no longer points here" "no longer points at this test"

echo "compatibility surface test passed"
