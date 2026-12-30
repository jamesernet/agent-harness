#!/usr/bin/env bash
set -euo pipefail
# The release section of docs/operations.md names the surface a release within
# a major version may not break (#780). This test reads that list and fails when
# a name on it is gone from the tree, so removing one takes an edit to the list
# in the same change, where a reviewer sees it. A deprecated name stays listed
# until it is removed.
#
# It checks names only. A flag that is gone, a JSON field that is gone and a
# key whose meaning changed all pass here; the doc says so.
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
  python3 - "$1" <<'PYTHON'
import os
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
DOC = "docs/operations.md"
HEADING = "### What a release may change"
problems = []


def text(relative):
    return (root / relative).read_text(encoding="utf-8", errors="replace")


def bin_files():
    for path in sorted((root / "bin").rglob("*")):
        if path.is_file():
            yield path.relative_to(root).as_posix(), path.read_text(encoding="utf-8", errors="replace")


def word(name):
    return rf"(?<![A-Za-z0-9_]){re.escape(name)}(?![A-Za-z0-9_])"


def installer(name):
    path = root / name
    if not (path.is_file() and os.access(path, os.X_OK)):
        return f"`{name}` is not an executable file at the top of the tree"


def subcommand(name):
    source = text("bin/agent-harness")
    if not re.search(rf"^\s*{re.escape(name)}\)", source, re.M):
        return f"bin/agent-harness no longer dispatches `{name}`"
    if not re.search(rf"^\s*agent-harness {re.escape(name)}(\s|$)", source, re.M):
        return f"`agent-harness --help` no longer lists `{name}`"


def worktree(name):
    source = text("bin/worktree.sh")
    if not re.search(rf"^\s*{re.escape(name)}\)", source, re.M):
        return f"bin/worktree.sh no longer dispatches `{name}`"
    if not re.search(rf"^#\s+worktree\.sh {re.escape(name)}(\s|$)", source, re.M):
        return f"bin/worktree.sh's header no longer lists `{name}`"


def policy_key(name):
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", name):
        return f"`{name}` is not a key name"
    pattern = rf"[.\"']{re.escape(name)}(?![A-Za-z0-9_])"
    if not any(re.search(pattern, body) for _, body in bin_files()):
        return f"no script under bin/ reads the `.llmctx.json` key `{name}`"


def git_key(name):
    if name == "branch.<branch>.llmctxGrant":
        pattern = word("llmctxGrant")
    elif re.fullmatch(r"llmctx\.[A-Za-z][A-Za-z0-9]*", name):
        pattern = rf"{re.escape(name)}(?![A-Za-z0-9_])"
    else:
        return f"`{name}` is not an llmctx Git key"
    if not any(re.search(pattern, body) for _, body in bin_files()):
        return f"no script under bin/ reads the Git key `{name}`"


READERS = ("bin/lib/context-policy.sh", "bin/context-apply.sh")


def context_key(name):
    if not re.fullmatch(r"[a-z]+(\.[a-z]+)*\.[a-z_]+", name):
        return f"`{name}` is not a section.key name"
    section, key = name.rsplit(".", 1)
    table = section.rsplit(".", 1)[-1]
    for reader in READERS:
        if not (root / reader).is_file():
            return f"the work-context reader {reader} is missing; update this test"
    if not any(re.search(word(key), text(r)) and re.search(word(table), text(r)) for r in READERS):
        return f"neither work-context reader reads `{name}`"


CHECKS = {
    "Installer": installer,
    "`agent-harness` subcommands": subcommand,
    "`bin/worktree.sh` subcommands": worktree,
    "`.llmctx.json` keys": policy_key,
    "Git configuration keys": git_key,
    "Work-context file keys": context_key,
}
UNCHECKED = {"`--json` output"}

lines = text(DOC).splitlines()
if HEADING not in lines:
    sys.exit(f"{DOC} has no '{HEADING}' section")
section = []
for line in lines[lines.index(HEADING) + 1:]:
    if line.startswith("#"):
        break
    section.append(line)

bullets, current = [], None
for line in section:
    if line.startswith("- "):
        current = [line[2:]]
        bullets.append(current)
    elif current is not None and line.startswith("  ") and line.strip():
        current.append(line.strip())
    else:
        current = None

seen = {}
for bullet in (" ".join(parts) for parts in bullets):
    match = re.match(r"\*\*(.+?):\*\*(.*)", bullet)
    if not match:
        continue
    label, rest = match.groups()
    if label in seen:
        problems.append(f"the list has two '{label}' entries")
    seen[label] = re.findall(r"`([^`]+)`", rest)

for label in CHECKS:
    if not seen.get(label):
        problems.append(f"the list has no names under '{label}'")
for label in seen:
    if label not in CHECKS and label not in UNCHECKED:
        problems.append(f"'{label}' is listed but this test does not check it; add it to CHECKS or UNCHECKED")

for label, check in CHECKS.items():
    for name in seen.get(label, []):
        problem = check(name)
        if problem:
            problems.append(f"{problem}. {DOC} promises it: restore it, or take it off the list in the same change")

if problems:
    sys.exit("\n".join(problems))
print(" ".join(f"{label}={len(seen[label])}" for label in CHECKS))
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

fixture() {
  rm -rf "$tmp/tree"
  copy_source_tree "$SRC" "$tmp/tree" bin docs/operations.md install.sh
}

out="$(check "$SRC" 2>&1)" || fail "the tree does not keep its promised surface: $out"

# A subcommand dropped from the dispatcher fails, naming it.
fixture
edit "$tmp/tree/bin/agent-harness" "  queue)" "  retired-queue)"
if out="$(check "$tmp/tree" 2>&1)"; then fail "a removed subcommand passed"; fi
case "$out" in *"no longer dispatches \`queue\`"*) ;; *) fail "removed subcommand was not named: $out" ;; esac

# Taking the same name off the list in the same change passes.
edit "$tmp/tree/docs/operations.md" "\`queue\`, " ""
out="$(check "$tmp/tree" 2>&1)" || fail "a subcommand removed with its list entry failed: $out"

# A Git key no script reads any more fails, naming it.
fixture
find "$tmp/tree/bin" -type f -exec grep -l 'llmctx\.sessionCode' {} + | while IFS= read -r file; do
  edit "$file" "llmctx.sessionCode" "llmctx.sessionLabel"
done
if out="$(check "$tmp/tree" 2>&1)"; then fail "a removed Git key passed"; fi
case "$out" in *"\`llmctx.sessionCode\`"*) ;; *) fail "removed Git key was not named: $out" ;; esac

# A worktree.sh subcommand gone from its header fails.
fixture
edit "$tmp/tree/bin/worktree.sh" "#   worktree.sh sweep" "#   worktree.sh prune"
if out="$(check "$tmp/tree" 2>&1)"; then fail "an unlisted worktree.sh subcommand passed"; fi
case "$out" in *"header no longer lists \`sweep\`"*) ;; *) fail "unlisted worktree.sh subcommand was not named: $out" ;; esac

# A work-context key its readers no longer read fails.
fixture
edit "$tmp/tree/bin/lib/context-policy.sh" "allow_code_egress" "allow_egress"
if out="$(check "$tmp/tree" 2>&1)"; then fail "a removed work-context key passed"; fi
case "$out" in *"\`ai.allow_code_egress\`"*) ;; *) fail "removed work-context key was not named: $out" ;; esac

# A relabelled category, or the section renamed, fails rather than passing on nothing.
fixture
edit "$tmp/tree/docs/operations.md" "**\`.llmctx.json\` keys:**" "**\`.llmctx.json\` fields:**"
if out="$(check "$tmp/tree" 2>&1)"; then fail "a relabelled category passed"; fi
case "$out" in *"no names under '\`.llmctx.json\` keys'"*) ;; *) fail "relabelled category was not named: $out" ;; esac

fixture
edit "$tmp/tree/docs/operations.md" "### What a release may change" "### What a release changes"
if out="$(check "$tmp/tree" 2>&1)"; then fail "a missing section passed"; fi
case "$out" in *"has no '### What a release may change' section"*) ;; *) fail "missing section was unclear: $out" ;; esac

echo "compatibility surface test passed"
