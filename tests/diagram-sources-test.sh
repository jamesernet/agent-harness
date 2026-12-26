#!/usr/bin/env bash
# bin/diagram-sources.sh against a fixture repository: a diagram whose cited
# source changed after its baseline is listed, with the commit that changed it,
# and one whose sources did not change is not (#632).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPORT="$SCRIPT_DIR/../bin/diagram-sources.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/diagram-sources-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.test
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.test
# The caller's signing or hook settings are not the fixture's business.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

fail() {
  printf 'diagram sources test failed: %s\n' "$*" >&2
  [[ ! -f "$work/out" ]] || sed 's/^/  | /' "$work/out" >&2
  exit 1
}
repo="$work/repo"
git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
commit() { g add -A && g commit -q -m "$1" && g rev-parse --short HEAD; }
run() {
  rc=0
  (cd "$repo/${1:-.}" && bash "$REPORT") >"$work/out" 2>&1 || rc=$?
}
listed() { grep -q -F -- "$1" "$work/out"; }

mkdir -p "$repo/src" "$repo/docs/guide"
echo one >"$repo/src/changed.sh"
echo one >"$repo/src/steady.sh"
echo one >"$repo/src/reverted.sh"
echo one >"$repo/src/removed.sh"
base="$(commit 'Sources as drawn')"

# shellcheck disable=SC2016 # Markdown backticks, not commands
{
  printf '# Fixture\n\n```mermaid\nflowchart LR\n  a --> b\n```\n\n'
  printf '*Baseline: `%s`, `src/changed.sh`.*\n' "$base"
} >"$repo/README.md"
# shellcheck disable=SC2016
{
  printf '# Guide\n\n![Flow](flow.svg)\n\n'
  printf '*Baseline: `%s`. Sources: [steady](../../src/steady.sh), `src/reverted.sh`.*\n\n' "$base"
  printf '~~~mermaid\nflowchart LR\n  c --> d\n~~~\n\n'
  printf '*Baseline: `%s`, [removed](../../src/removed.sh).*\n\n' "$base"
  printf '```mermaid\nflowchart LR\n  e --> f\n```\n\n'
  printf '*Baseline: `%s`, `src/steady.sh`.*\n' "deadbeef"
} >"$repo/docs/guide/page.md"
touch "$repo/docs/guide/flow.svg"
commit 'Diagrams with captions' >/dev/null

echo two >"$repo/src/changed.sh"
commit 'Change a cited source' >/dev/null
echo two >"$repo/src/reverted.sh"
commit 'Change and' >/dev/null
echo one >"$repo/src/reverted.sh"
commit 'revert a cited source' >/dev/null
g rm -q src/removed.sh
commit 'Remove a cited source' >/dev/null
echo two >"$repo/src/uncited.sh"
commit 'Change an uncited file' >/dev/null

run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc, not 0"
listed "2 of 4 diagrams cite a path changed since their baseline; 1 cannot be checked" || fail "the summary miscounts"
listed "README.md:3: baseline $base" || fail "a diagram whose source changed is not listed"
listed "changed: src/changed.sh" || fail "the changed source is not named"
listed "Change a cited source" || fail "the commit that changed the source is not listed"
listed "docs/guide/page.md:7: baseline $base" || fail "a diagram whose linked source was removed is not listed"
listed "changed: src/removed.sh" || fail "a link is not resolved from its page"
listed "Remove a cited source" || fail "the commit that removed the source is not listed"
listed "docs/guide/page.md:3:" && fail "a diagram whose sources did not change, or changed and reverted, is listed"
listed "Change an uncited file" && fail "a commit to an uncited file is listed"
listed "docs/guide/page.md:14: baseline deadbeef is not a commit" || fail "an unknown baseline is not reported"
listed "re-check each diagram listed" || fail "the report gives no next step"

# From a subdirectory, the report reads the whole repository.
run docs
listed "README.md:3: baseline $base" || fail "the report depends on the working directory"

# A link that leaves the repository cannot be compared; the report says so
# and still exits 0.
# shellcheck disable=SC2016
printf '![Out](guide/flow.svg)\n\n*Baseline: `%s`, [outside](../../outside.sh).*\n' "$base" >"$repo/docs/out.md"
run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc on a source outside the repository"
listed "docs/out.md:1: git cannot compare its sources (../outside.sh)" || fail "a source outside the repository is not reported"
rm "$repo/docs/out.md"

# Nothing changed: nothing is listed and no next step is given.
g rm -q docs/guide/page.md
g commit -q -m 'Drop the guide'
echo one >"$repo/src/changed.sh"
commit 'Restore' >/dev/null
run
[[ "$rc" -eq 0 ]] || fail "the report exited $rc on a clean repository"
listed "0 of 1 diagrams cite a path changed since their baseline; 0 cannot be checked" || fail "the clean summary miscounts"
listed "re-check" && fail "a clean report asks for a re-check"

(cd "$repo" && bash "$REPORT" extra) >"$work/out" 2>&1 && fail "an argument is accepted"
(cd "$work" && bash "$REPORT") >"$work/out" 2>&1 && fail "a directory outside git is accepted"

echo "diagram sources tests: passed"
