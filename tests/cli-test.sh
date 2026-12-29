#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
CLI="$SRC/bin/agent-harness"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-cli-test.XXXXXX")"
repo="$tmp/repo"
mkdir -p "$repo"
git -C "$repo" init -q
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"

fail() {
  echo "cli test failed: $*" >&2
  exit 1
}

printf '%s\n' '{"schemaVersion":1,"profile":"client","protectedBranches":["main","stage"]}' >"$repo/.llmctx.json"

output="$($CLI explain profile "$repo")"
[[ "$output" == "profile = client (source: repo-policy)" ]] || fail "$output"
output="$($CLI explain branchPolicy "$repo")"
[[ "$output" == "branchPolicy = deny (source: built-in:client)" ]] || fail "$output"
output="$($CLI explain protectedBranches "$repo")"
[[ "$output" == "protectedBranches = main stage (source: repo-policy)" ]] || fail "$output"

# The second tenant on the same ladder. Note the profile is `client` here and
# branchPolicy resolved to deny above, while this stays `ask` — the default is
# deliberately not profile-derived.
output="$($CLI explain irreversiblePolicy "$repo")"
[[ "$output" == "irreversiblePolicy = ask (source: built-in)" ]] || fail "$output"

git -C "$repo" config --local llmctx.branchPolicy off
output="$($CLI explain branchPolicy "$repo")"
[[ "$output" == "branchPolicy = off (source: git-local)" ]] || fail "$output"

git -C "$repo" config --local llmctx.irreversiblePolicy deny
output="$($CLI explain irreversiblePolicy "$repo")"
[[ "$output" == "irreversiblePolicy = deny (source: git-local)" ]] || fail "$output"
git -C "$repo" config --local --unset llmctx.irreversiblePolicy

output="$($CLI explain mergePolicy "$repo")"
[[ "$output" == "mergePolicy = hold (source: built-in)" ]] || fail "unexpected mergePolicy explain: $output"
git -C "$repo" config --local llmctx.mergePolicy review-and-merge
output="$($CLI explain mergePolicy "$repo")"
[[ "$output" == "mergePolicy = review-and-merge (source: git-local)" ]] ||
  fail "a repo-local mergePolicy was not reported: $output"
git -C "$repo" config --local --unset llmctx.mergePolicy

output="$($CLI explain outwardPolicy "$repo")"
[[ "$output" == "outwardPolicy = ask (source: built-in)" ]] || fail "unexpected outwardPolicy explain: $output"
git -C "$repo" config --local llmctx.outwardPolicy deny
output="$($CLI explain outwardPolicy "$repo")"
[[ "$output" == "outwardPolicy = deny (source: git-local)" ]] ||
  fail "a repo-local outwardPolicy was not reported: $output"
git -C "$repo" config --local --unset llmctx.outwardPolicy

# An invalid outwardPolicy is reported for that key and for no other.
git -C "$repo" config --local llmctx.outwardPolicy sometimes
if "$CLI" explain outwardPolicy "$repo" >/dev/null 2>"$tmp/explain.err"; then
  fail "explain reported an invalid outwardPolicy as if it were valid"
fi
grep -q 'outwardPolicy' "$tmp/explain.err" || fail "explain did not name the invalid key: $(cat "$tmp/explain.err")"
output="$($CLI explain branchPolicy "$repo")" || fail "an invalid outwardPolicy stopped explain branchPolicy"
[[ "$output" == "branchPolicy = "* ]] || fail "unexpected branchPolicy explain: $output"
git -C "$repo" config --local --unset llmctx.outwardPolicy

if "$CLI" explain unknown "$repo" >/dev/null 2>&1; then
  fail "unknown setting was accepted"
fi

# The old name forwards with the same output and exit status, since callers
# outside this repository still run bin/llmctx.
OLD="$SRC/bin/llmctx"
[[ "$(cd "$tmp" && "$OLD" explain profile "$repo")" == "$($CLI explain profile "$repo")" ]] ||
  fail "bin/llmctx output differs from bin/agent-harness"
status=0
"$OLD" frobnicate >/dev/null 2>&1 || status=$?
[[ "$status" == 2 ]] || fail "bin/llmctx exit status for an unknown subcommand was $status, not 2"
# ...and by the relative path the installed pre-commit.local hook uses.
(cd "$SRC" && bin/llmctx version >/dev/null) || fail "bin/llmctx did not run by relative path from the repository root"

"$CLI" --help | grep -F 'agent-harness queue overlap' >/dev/null || fail 'help does not name queue overlap'
for args in queue 'queue unknown'; do
  status=0
  # These fixed test words intentionally exercise missing/invalid subcommands.
  # shellcheck disable=SC2086
  "$CLI" $args >/dev/null 2>&1 || status=$?
  [[ "$status" == 2 ]] || fail "invalid queue command returned $status"
done

echo "cli tests: passed"
