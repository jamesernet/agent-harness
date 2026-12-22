#!/usr/bin/env bash
set -euo pipefail

# bin/git-hooks/pre-push-local.agent-harness, the hook that runs the full suite
# once per push rather than on every commit (#500). It runs against a scratch
# repository whose tests/run.sh is a stub that records each run.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$SCRIPT_DIR/../bin/git-hooks/pre-push-local.agent-harness"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-pre-push-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "pre-push hook test failed: $*" >&2
  exit 1
}

repo="$tmp/repo"
mkdir -p "$repo/tests"
git -C "$repo" init -q
printf '#!/bin/sh\necho run >>"%s/runs"\nexit "${SUITE_EXIT:-0}"\n' "$tmp" >"$repo/tests/run.sh"
chmod +x "$repo/tests/run.sh"
git -C "$repo" add tests/run.sh
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q -m init
sha="$(git -C "$repo" rev-parse HEAD)"
zero=0000000000000000000000000000000000000000

push() { # push <stdin text>: runs the hook from the repository, as git does
  rm -f "$tmp/runs"
  (cd "$repo" && printf '%s' "$1" | "$HOOK" origin git@example.invalid:r.git) 2>"$tmp/err"
}
runs() { if [[ -f "$tmp/runs" ]]; then wc -l <"$tmp/runs" | tr -d ' '; else echo 0; fi; }

push "refs/heads/x $sha refs/heads/x $zero"$'\n' || fail "a push of a new branch failed with a passing suite"
[[ "$(runs)" == 1 ]] || fail "a push of a new branch ran the suite $(runs) times, not once"

push "refs/heads/x $sha refs/heads/x $sha"$'\n'"(delete) $zero refs/heads/y $sha"$'\n' ||
  fail "a push of a branch and a deletion failed with a passing suite"
[[ "$(runs)" == 1 ]] || fail "a push that sends a commit beside a deletion ran the suite $(runs) times"

push "(delete) $zero refs/heads/y $sha"$'\n' || fail "a deletion-only push failed"
[[ "$(runs)" == 0 ]] || fail "a push that only deletes a branch ran the suite"

push "" || fail "a push with nothing to send failed"
[[ "$(runs)" == 0 ]] || fail "a push with nothing to send ran the suite"

status=0
SUITE_EXIT=1 push "refs/heads/x $sha refs/heads/x $zero"$'\n' || status=$?
[[ "$status" -ne 0 ]] || fail "a failing suite did not stop the push"

echo changed >>"$repo/tests/run.sh"
push "refs/heads/x $sha refs/heads/x $zero"$'\n' || fail "a push from a changed tree failed with a passing suite"
grep -q 'uncommitted changes' "$tmp/err" || fail "a push from a changed tree gave no warning: $(cat "$tmp/err")"
git -C "$repo" checkout -q -- tests/run.sh
push "refs/heads/x $sha refs/heads/x $zero"$'\n' || fail "a push from a clean tree failed"
[[ ! -s "$tmp/err" ]] || fail "a push from a clean tree printed: $(cat "$tmp/err")"

echo "pre-push hook tests: passed"
