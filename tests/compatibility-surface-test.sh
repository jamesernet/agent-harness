#!/usr/bin/env bash
set -euo pipefail
# The compatibility surface (#780): what a release within a major version may
# not break. The Release section of docs/operations.md states the rule; the
# list is SURFACE below, and nowhere else. A listed name that is gone fails
# here, so a deliberate break edits this list, where review and the tag subject
# see it. A deprecated name stays listed until it is removed.
#
# Read-only commands run, in an isolated home and Git configuration: the JSON
# fields come from real output, the policy keys `explain` resolves are read
# back through it, and each work-context key bin/lib/context-policy.sh loads is
# written alone to a file and read back through that library. The rest is
# checked in the code, only in the forms the scripts read with, and read
# without comments or double-quoted strings with a space in them, reading
# quotes roughly as the shell does; a substitution inside such a string stays
# code. Heredocs are dropped too, except for the work-context check, since
# context-policy.sh reads its keys in one. So a comment, a double-quoted message
# with a space in it or, outside that check, a heredoc that names a key is not
# a reader; a single-quoted or unquoted message still counts as one. A jq
# filter in double quotes with a space in it, such as ".key // empty", reads as
# a message and does not count either: write the filter in single quotes. The
# quote reading is approximate. It does not follow backticks or a `"` nested in
# a substitution inside a message. A message opened with nothing before the
# line's end, as in x=" followed by lines of text, reads as code. Text before a
# substitution that runs over lines, as in x="a $( followed by the command,
# makes the command read as prose, and so does a `case` inside a substitution
# inside a message.
# No subcommand is run to see that it answers, because some act on any
# argument: `install --help` installs. A name that is still there but means
# something else passes, and a flag two `worktree.sh` subcommands share is
# checked once, against the whole file.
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
  python3 - "$1" "$2" "${3:-full}" <<'PYTHON'
import json
import os
import pathlib
import re
import subprocess
import sys

root = pathlib.Path(sys.argv[1]).resolve()
scratch = pathlib.Path(sys.argv[2]).resolve()
# `static` skips the commands; a failure case that edits only code uses it.
RUN_COMMANDS = sys.argv[3] != "static"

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
# The work-context keys bin/lib/context-policy.sh loads, with the field it
# loads each into and the values written alone to a file, one at a time, then
# read back. A flag is written both ways, so one hard-coded either way fails.
LOADED = {
    "context.id": ("contextId", ("surface-context",)),
    "cloud.aws_profile": ("awsReadProfile", ("surface-read",)),
    "cloud.aws_write_profile": ("awsWriteProfile", ("surface-write",)),
    "aws.default_profile": ("awsReadProfile", ("surface-read",)),
    "aws.write_profile": ("awsWriteProfile", ("surface-write",)),
    "ai.allow_code_egress": ("allowCodeEgress", (True, False)),
    "ai.agents_allowed": ("agentsAllowed", (True, False)),
}
DOC = "docs/operations.md"

problems = []


def text(relative):
    return (root / relative).read_text(encoding="utf-8", errors="replace")


def _substitution_end(line, start):
    """The index just past the `)` that closes the `$(` at start."""
    depth, k, quote = 1, start + 2, None
    while k < len(line) and depth:
        c = line[k]
        if quote:
            if c == "\\" and quote == '"':
                k += 1
            elif c == quote:
                quote = None
        elif c in "'\"":
            quote = c
        elif c == "\\":
            k += 1
        else:
            depth += {"(": 1, ")": -1}.get(c, 0)
        k += 1
    return k


def _messages_dropped(line, in_message):
    """One line, read left to right as the shell reads quotes, with each
    double-quoted message replaced by "" and the substitutions in it kept as
    code. A `"` inside single quotes opens nothing. in_message says a message
    runs on from the line before; the result says whether one runs on past
    this line."""
    if not in_message and '"' not in line:
        return line, False
    out, i, n = [], 0, len(line)
    start, literal, subs, prose = (0, [], [], True) if in_message else (None, [], [], False)
    while i < n:
        c = line[i]
        if start is None:
            if c == "\\":
                out.append(line[i:i + 2])
                i += 2
            elif c == "'":
                end = line.find("'", i + 1)
                end = n if end < 0 else end + 1
                out.append(line[i:end])
                i = end
            elif c == '"':
                start, literal, subs, prose = i, [], [], False
                i += 1
            else:
                out.append(c)
                i += 1
            continue
        if c == "\\":
            literal.append(line[i:i + 2])
            i += 2
        elif line.startswith("$(", i):
            end = _substitution_end(line, i)
            subs.append(line[i:end])
            i = end
        elif c == '"':
            if prose or re.search(r"\s", "".join(literal)):
                out.append('""' + "".join(" " + sub for sub in subs))
            else:
                out.append(line[start:i + 1])
            start = None
            i += 1
        else:
            literal.append(c)
            i += 1
    if start is None:
        return "".join(out), False
    # A string left open runs on to the next line, so it holds a newline and
    # is a message, one word before it or more.
    if prose or "".join(literal).strip():
        out.append("".join(" " + sub for sub in subs))
        return "".join(out), True
    out.append(line[start:])
    return "".join(out), False


def code(source, heredocs=False):
    """The source as a reader sees it: no comments or prose messages, and no
    heredocs unless asked, since most hold usage text (some hold a program).
    A double-quoted string with a space in it is a message, also where it runs
    on over the next lines."""
    if not heredocs:
        source = re.sub(r"<<-?\s*'?(\w+)'?.*?^\s*\1\s*$", "", source, flags=re.S | re.M)
    lines, in_message = [], False
    for line in source.splitlines():
        if not in_message and line.lstrip().startswith("#"):
            continue
        line, in_message = _messages_dropped(line, in_message)
        lines.append(re.sub(r"\s#\s.*$", "", line))
    return "\n".join(lines)


BIN = {
    path.relative_to(root).as_posix(): path.read_text(encoding="utf-8", errors="replace")
    for path in sorted((root / "bin").rglob("*")) if path.is_file()
}
CODE = {path: code(body) for path, body in BIN.items()}


def tok(token):
    return rf"(?<![\w-]){re.escape(token)}(?![\w-])"


def parsed(token, sources):
    """A case pattern, a comparison or an argparse option that takes the token."""
    quoted = rf"[\"']?{re.escape(token)}[\"']?"
    pattern = (rf"(?:^|\|)\s*{quoted}\s*(?:\)|\|)|==\s*{quoted}(?![\w-])"
               rf"|add_argument\(\s*[\"']{re.escape(token)}[\"']")
    return any(re.search(pattern, body, re.M) for body in sources)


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
dispatcher_code = code(dispatcher)
for name, tokens in SURFACE["agent-harness"].items():
    # The arm runs to the next line at the top-level arms' indent: the next arm or esac.
    arm = re.search(rf"^(\s*){re.escape(name)}\)\n(.*?)(?=^\1\S)", dispatcher_code, re.S | re.M)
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
    # The dispatcher arm, the scripts it runs and the scripts those run, by
    # name in their code. Where the arm itself reads the next word, a word
    # must be parsed there: a script further down never sees one it refused.
    scope = {"bin/agent-harness": arm.group(2)}
    for target in targets:
        body = CODE.get(f"bin/{target}", "")
        scope[f"bin/{target}"] = body
        for other, other_body in CODE.items():
            if re.search(tok(pathlib.PurePath(other).name), body):
                scope[other] = other_body
    arm_reads_word = re.search(r"\$\{?2(?!\d)", arm.group(2)) is not None
    for token in tokens:
        where = [arm.group(2)] if arm_reads_word and not token.startswith("-") else scope.values()
        if not re.search(tok(token), lines):
            problems.append(f"`agent-harness --help` no longer shows `{token}` for `{name}`")
        elif not parsed(token, where):
            problems.append(f"nothing `agent-harness {name}` runs parses `{token}`")

# worktree.sh: dispatched, in the header with its flags, each flag parsed.
worktree = text("bin/worktree.sh")
worktree_code = CODE["bin/worktree.sh"]
for name, flags in SURFACE["worktree.sh"].items():
    if not re.search(rf"^\s*{re.escape(name)}\)", worktree_code, re.M):
        problems.append(f"bin/worktree.sh no longer dispatches `{name}`")
    header = "\n".join(re.findall(rf"^#\s+worktree\.sh {re.escape(name)}(?:\s.*)?$", worktree, re.M))
    if not header:
        problems.append(f"bin/worktree.sh's header no longer lists `{name}`")
        continue
    for flag in flags:
        if not re.search(tok(flag), header):
            problems.append(f"bin/worktree.sh's header no longer shows `{flag}` for `{name}`")
        elif not parsed(flag, [worktree_code]):
            problems.append(f"bin/worktree.sh no longer parses `{flag}` (`{name}`)")

# .llmctx.json keys: read, as a jq path, `declared <key>` or has("<key>"), by a
# script that opens .llmctx.json. The explained ones are read back below too.
policy_readers = [body for body in CODE.values() if "llmctx.json" in body]
for key in SURFACE[".llmctx.json"]:
    form = (rf"(?<![\w.])\.{re.escape(key)}(?![\w])|declared\s+[\"']?{re.escape(key)}(?![\w])"
            rf"|has\(\s*\"{re.escape(key)}\"\s*\)")
    if not any(re.search(form, body) for body in policy_readers):
        problems.append(f"no script that opens .llmctx.json reads its key `{key}`")

# Git keys: named in code under bin/, outside comments and messages.
for key in SURFACE["git"]:
    needle = "llmctxGrant" if key == "branch.<branch>.llmctxGrant" else key
    if not any(re.search(rf"(?<![\w]){re.escape(needle)}(?![\w-])", body) for body in CODE.values()):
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
if RUN_COMMANDS:
    git("init", "-q", str(policy_repo))
    policy = {"schemaVersion": 1, **{key: value for key, (value, _) in EXPLAINED.items()}}
    (policy_repo / ".llmctx.json").write_text(json.dumps(policy) + "\n", encoding="utf-8")
    explained("file", policy_repo, "repo-policy")

    git_repo = scratch / "git-repo"
    git("init", "-q", str(git_repo))
    for key, (value, _) in EXPLAINED.items():
        git("-C", str(git_repo), "config", f"llmctx.{key}", " ".join(value) if isinstance(value, list) else value)
    explained("git", git_repo, "git-local")

# Work-context keys: a reader asks for the key by name. A [providers.claude]
# key is read as `claude_key <key>`; any other as a quoted name or an awk
# `<key>[[:space:]]*=`, in a reader that also names its table.
readers = [code(BIN[r], heredocs=True) for r in CONTEXT_READERS if r in BIN]
if len(readers) != len(CONTEXT_READERS):
    problems.append("a work-context reader is missing; update CONTEXT_READERS in this test")
for name in SURFACE["work-context"] if len(readers) == len(CONTEXT_READERS) else []:
    section, key = name.rsplit(".", 1)
    table = section.rsplit(".", 1)[-1]
    if section == "providers.claude":
        reads = [r for r in readers if re.search(rf"claude_key\s+[\"']?{re.escape(key)}[\"']?(?![\w])", r)]
    else:
        key_form = rf"[\"']{re.escape(key)}[\"']|(?<![\w]){re.escape(key)}\[\[:space:\]\]\*="
        table_form = rf"[\"']{re.escape(table)}[\"']|\\\[{re.escape(table)}\\\]|(?<![\w])in_{re.escape(table)}(?![\w])"
        reads = [r for r in readers if re.search(key_form, r) and re.search(table_form, r)]
    if not reads:
        problems.append(f"neither work-context reader reads `{name}`")

# Matching a key and its table in the code cannot tell whether they are still
# read together, so each key the library loads is read back through it (#804).
for name in set(LOADED) - set(SURFACE["work-context"]):
    problems.append(f"LOADED names `{name}`, which is not on the work-context list")
for name, (field, values) in LOADED.items() if RUN_COMMANDS else []:
    section, key = name.split(".")
    for index, value in enumerate(values):
        repo = scratch / f"context-{name}-{index}"
        git("init", "-q", str(repo))
        profile = scratch / f"context-{name}-{index}.toml"
        profile.write_text(f"[{section}]\n{key} = {json.dumps(value)}\n", encoding="utf-8")
        git("-C", str(repo), "config", "llmctx.contextProfile", str(profile))
        result = subprocess.run(
            ["bash", "-c", 'source "$1"; llmctx_context_policy_load "$2"; '
             'printf "%s\\n%s\\n%s" "$LLMCTX_CONTEXT_POLICY_STATE" "$LLMCTX_CONTEXT_POLICY_ERROR" '
             '"$LLMCTX_CONTEXT_POLICY_JSON"',
             "load", str(root / "bin/lib/context-policy.sh"), str(repo)],
            env=ENV, capture_output=True, text=True, timeout=60)
        state, error, loaded = (result.stdout.split("\n", 2) + ["", ""])[:3]
        try:
            output = json.loads(loaded)
        except ValueError:
            output = None
        got = output.get(field) if isinstance(output, dict) else None
        if state != "loaded" or got != value:
            problems.append(f"bin/lib/context-policy.sh does not read the work-context key `{name}` = "
                            f"{json.dumps(value)} back: state {state!r}, "
                            f"error {(error or result.stderr.strip())!r}, `{field}` = {got!r}")

# JSON fields, from real output.
for command, fields in SURFACE["json"].items() if RUN_COMMANDS else []:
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

# The fixture is a committed copy of the source, so `version --json` has a
# revision to report, built once and reset between cases. Its Git runs with the
# isolated configuration and no hooks.
fixture_git() {
  GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 git -C "$tmp/tree" "$@"
}
copy_source_tree "$SRC" "$tmp/tree" bin docs install.sh standards rules skills templates vendor .llmctx.json
: >"$tmp/gitconfig"
fixture_git init -q
fixture_git add -A
fixture_git -c user.name=fixture -c user.email=fixture@example.invalid -c core.hooksPath=/dev/null \
  -c commit.gpgsign=false commit -q -m fixture

fixture() {
  fixture_git checkout -q -- .
  fixture_git clean -fdxq
  rm -rf "$tmp/scratch"
  mkdir -p "$tmp/scratch"
}

# expect_failure <mode> <case> <expected text>: the edited fixture must fail,
# naming it. A case whose edit touches only code runs `static`.
expect_failure() {
  local out
  if out="$(check "$tmp/tree" "$tmp/scratch" "$1" 2>&1)"; then fail "$2 passed"; fi
  case "$out" in *"$3"*) ;; *) fail "$2 was not named: $out" ;; esac
}

# expect_pass <case>: a refactor that keeps every reader must still pass.
expect_pass() {
  local out
  out="$(check "$tmp/tree" "$tmp/scratch" static 2>&1)" || fail "$1 failed: $out"
}

mkdir -p "$tmp/real"
out="$(check "$SRC" "$tmp/real" 2>&1)" || fail "the tree does not keep its promised surface: $out"

# An untouched copy passes, so each failure below comes from its own edit.
fixture
out="$(check "$tmp/tree" "$tmp/scratch" 2>&1)" || fail "an untouched fixture failed: $out"

fixture
edit "$tmp/tree/bin/agent-harness" "  queue)" "  retired-queue)"
expect_failure static "a removed subcommand" "no longer dispatches \`queue\`"

fixture
edit "$tmp/tree/bin/agent-harness" '[[ "${2:-}" == "sync" ]]' '[[ "${2:-}" == "run" ]]'
expect_failure static "a word the dispatcher no longer takes" "nothing \`agent-harness publish\` runs parses \`sync\`"

# The arm reads the next word however `$2` is spelled (#804).
fixture
edit "$tmp/tree/bin/agent-harness" '[[ "${2:-}" == "sync" ]]' '[[ "${2-}" == "run" ]]'
expect_failure static "a word dropped from an arm that spells \$2 another way" "nothing \`agent-harness publish\` runs parses \`sync\`"

fixture
edit "$tmp/tree/bin/agent-harness" "check | explain | session) ;;" "check | session) ;;"
expect_failure static "a word dropped from a nested case" "nothing \`agent-harness env\` runs parses \`explain\`"

fixture
edit "$tmp/tree/bin/doctor.sh" "--quiet)" "--silent)"
expect_failure static "a flag its subcommand no longer parses" "nothing \`agent-harness doctor\` runs parses \`--quiet\`"

# build-adapters.sh parses its own --check, and context-apply.sh names it only in a comment.
fixture
edit "$tmp/tree/bin/context-apply.sh" "    --check) check=1 ;;" "    --dry-run) check=1 ;;"
expect_failure static "a flag parsed only by a script a comment names" "nothing \`agent-harness client\` runs parses \`--check\`"

fixture
edit "$tmp/tree/bin/worktree.sh" "#   worktree.sh sweep" "#   worktree.sh prune"
expect_failure static "a worktree.sh subcommand gone from its header" "header no longer lists \`sweep\`"

fixture
find "$tmp/tree/bin" -type f -exec grep -l 'llmctx\.sessionCode' {} + | while IFS= read -r file; do
  edit "$file" "llmctx.sessionCode" "llmctx.sessionLabel"
done
expect_failure static "a Git key no script reads" "\`llmctx.sessionCode\`"

# Its other mentions are error messages.
fixture
edit "$tmp/tree/bin/env-check.sh" "--get llmctx.secretBoundCommand 2>" "--get llmctx.secretBound 2>"
expect_failure static "a Git key left only in messages" "\`llmctx.secretBoundCommand\`"

# The grant key's one reader renamed; a hint that runs on over two lines,
# opening with one word, still names it (#804).
fixture
edit "$tmp/tree/bin/claude-hooks/outward-gate.sh" '--get-all "branch.$BRANCH.llmctxGrant"' '--get-all "branch.$BRANCH.llmctxAllow"'
expect_failure static "a Git key left only in a message that runs on" "\`branch.<branch>.llmctxGrant\`"

# Harmless refactors of that one reader still pass (#804): a substitution
# inside a longer double-quoted word is code, and a `"` inside single quotes
# on the line before opens no message.
fixture
edit "$tmp/tree/bin/env-check.sh" \
  '  git -C "$root" config --global --includes --path --get llmctx.secretBoundCommand 2>/dev/null' \
  '  printf %s "${LLMCTX_BOUND:-$(git -C "$root" config --global --includes --path --get llmctx.secretBoundCommand 2>/dev/null)}"'
expect_pass "a reader inside \${X:-\$(...)}"

fixture
edit "$tmp/tree/bin/env-check.sh" \
  '  git -C "$root" config --global --includes --path --get llmctx.secretBoundCommand 2>/dev/null' \
  "  printf '%s' \"\$root\" | tr -d '\"' >/dev/null
  git -C \"\$root\" config --global --includes --path --get llmctx.secretBoundCommand 2>/dev/null"
expect_pass "a reader after a line with a quote in single quotes"

# A comment and an error message still name these.
fixture
edit "$tmp/tree/bin/worktree.sh" "(.strandedExempt // [])" "(.strandedExempted // [])"
expect_failure static "a policy key left only in a comment" "reads its key \`strandedExempt\`"

fixture
edit "$tmp/tree/bin/repo-diff.sh" 'briefs="$(declared briefs)"' 'briefs="$(declared briefing)"'
expect_failure static "a policy key left only in messages" "reads its key \`briefs\`"

# session-title.sh reads .hooks from Claude settings, not from .llmctx.json.
fixture
edit "$tmp/tree/bin/install-git-hooks.sh" "then .hooks else" "then .hookz else"
edit "$tmp/tree/bin/repo-diff.sh" 'hooks_owner="$(declared hooks)"' 'hooks_owner="$(declared hookz)"'
expect_failure static "a policy key read only from another file" "reads its key \`hooks\`"

fixture
edit "$tmp/tree/bin/lib/policy.sh" "'.mergePolicy // empty'" "'.mergeRule // empty'"
expect_failure full "a policy key explain no longer reads" "\`explain mergePolicy\` does not read the \`.llmctx.json\` key"

fixture
edit "$tmp/tree/bin/lib/context-policy.sh" "allow_code_egress" "allow_egress"
expect_failure static "a work-context key no reader reads" "\`ai.allow_code_egress\`"

# `policy` is a common word in the reader.
fixture
edit "$tmp/tree/bin/context-apply.sh" 'policy_raw="$(claude_key policy)"' 'policy_raw="$(claude_key policies)"'
expect_failure static "a common-named work-context key no reader reads" "\`providers.claude.policy\`"

# The key and its table are both still named, in the validation and the call,
# but the legacy table is no longer read (#804).
fixture
edit "$tmp/tree/bin/lib/context-policy.sh" 'old = name("aws", legacy)' 'old = None'
expect_failure full "a legacy work-context table no longer read" "\`aws.default_profile\`"

fixture
edit "$tmp/tree/bin/repo-diff.sh" "compliant:\$compliant" "ok:\$compliant"
expect_failure full "a dropped JSON field" "no longer prints the field \`compliant\`"

fixture
edit "$tmp/tree/docs/operations.md" "tests/compatibility-surface-test.sh" "tests/surface.sh"
expect_failure static "a doc that no longer points here" "no longer points at this test"

# A file a case creates does not outlive the case (#804).
fixture
: >"$tmp/tree/bin/created-by-a-case"
fixture
[[ ! -e "$tmp/tree/bin/created-by-a-case" ]] || fail "the fixture reset kept a file a case created"

echo "compatibility surface test passed"
