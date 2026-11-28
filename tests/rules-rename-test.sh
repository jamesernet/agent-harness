#!/usr/bin/env bash
set -euo pipefail

# global/ became rules/. The Claude adapter imports the rules BY PATH, and a
# missing @import target is silent: the session runs without the rules and
# nothing says so. An account installed by the previous release keeps naming
# <checkout>/global/... until its next install, so `global` stays for one
# release as a symlink to rules/. This takes such an account through the
# upgrade: its old imports still resolve, --check says it is stale, and one
# install moves it to the new paths.
#
# What this cannot prove is that Claude Code follows the link when it reads the
# file. That is checked by hand on a real account at release time.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# Installs into a throwaway home; see tests/build-adapters-test.sh. The account
# registry is read from global Git configuration, so HOME alone is not enough to
# keep a build away from real accounts when this file is run on its own.
export LLMCTX_ALLOW_WORKTREE_INSTALL=1
unset CLAUDE_CONFIG_DIR

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-rules-rename.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME/.claude"

fail() {
  echo "rules-rename test failed: $*" >&2
  exit 1
}

# --- the link itself ---------------------------------------------------------
# Relative, so it resolves wherever the checkout sits, including the installed
# runtime and a copy made by a test.
[[ -d "$SRC/rules" && ! -L "$SRC/rules" ]] || fail "rules/ is not a real directory"
[[ -L "$SRC/global" ]] || fail "global is not a symlink"
[[ "$(readlink "$SRC/global")" == "rules" ]] ||
  fail "global points at $(readlink "$SRC/global"), not at rules by a relative path"

# --- a fresh install names rules/ only ---------------------------------------
"$SRC/bin/build-adapters.sh" >/dev/null
claude_md="$HOME/.claude/CLAUDE.md"
grep -q "^@$SRC/rules/" "$claude_md" || fail "the adapter does not import from rules/"
if grep -q -F "$SRC/global/" "$claude_md"; then
  fail "a fresh adapter still names global/"
fi

# --- an account as the previous release left it ------------------------------
awk -v old="$SRC/rules/" -v new="$SRC/global/" '{
  out = ""
  while ((i = index($0, old)) > 0) {
    out = out substr($0, 1, i - 1) new
    $0 = substr($0, i + length(old))
  }
  print out $0
}' "$claude_md" >"$tmp/previous.md"
imports="$(grep -c "^@$SRC/global/" "$tmp/previous.md" || true)"
[[ "$imports" -ge 3 ]] || fail "the fixture has $imports imports from global/, expected the shared rules"
cp "$tmp/previous.md" "$claude_md"

# Every import the previous release wrote still resolves, to the same bytes.
out="$(bash -c "source '$SRC/bin/lib/accounts.sh'; llmctx_unresolved_imports '$claude_md'")"
unresolved="$(awk -F'\t' '$1 != "ok"' <<<"$out")"
[[ -z "$unresolved" ]] || fail "an import through global/ does not resolve: $unresolved"
[[ "$(grep -c '^ok' <<<"$out")" == "$imports" ]] ||
  fail "expected $imports resolving imports, got: $out"
for file in "$SRC"/rules/*.md; do
  cmp -s "$file" "$SRC/global/$(basename "$file")" ||
    fail "global/$(basename "$file") is not the file in rules/"
done

# The old adapter also names the Git workflow reference by path, outside any
# import, and tells the agent to stop if it cannot be read.
grep -q -F "<$SRC/global/git-workflow.md>" "$claude_md" ||
  fail "the fixture does not name the Git workflow reference under global/"
[[ -r "$SRC/global/git-workflow.md" ]] || fail "the Git workflow reference is not readable through global/"

# Resolving is not the same as current: the account must still read as stale,
# or nothing would ever send it to the install that moves it off the link.
if "$SRC/bin/build-adapters.sh" --check >/dev/null 2>&1; then
  fail "--check passed an account that still imports from global/"
fi

# --- one install moves it ----------------------------------------------------
"$SRC/bin/build-adapters.sh" >/dev/null
if grep -q -F "$SRC/global/" "$claude_md"; then
  fail "an install left a path under global/ in the adapter"
fi
"$SRC/bin/build-adapters.sh" --check >/dev/null || fail "--check reports drift straight after an install"

echo "rules-rename tests: passed"
