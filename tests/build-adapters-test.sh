#!/usr/bin/env bash
set -euo pipefail

# Regression cover for the settings merge. jq's `*` replaces arrays rather than
# merging them, so the previous merge deleted every locally-added hook entry and
# kept only the one this repository declares — silently, and in a way `--check`
# then reported as drift, sending you to the very command that caused it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
# Standalone runs must not find the caller's registered provider accounts.
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME

# This suite installs into a throwaway $HOME and writes nothing real, so it is as
# exempt from the linked-worktree guard as `--check` is. Without this, running
# tests/run.sh from a linked worktree -- the layout this repo's own guidance
# recommends -- hit the refusal and `set -e` aborted the suite, putting two
# documented rules in direct conflict. Silent from the primary checkout: the
# guard returns before reading this when $SRC is not a linked worktree.
export LLMCTX_ALLOW_WORKTREE_INSTALL=1

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-adapters-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
test_home="$tmp/home"
mkdir -p "$test_home/.claude"
export GIT_CONFIG_GLOBAL="$test_home/.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "build-adapters test failed: $*" >&2
  exit 1
}

settings="$test_home/.claude/settings.json"
foreign='$HOME/.claude/hooks/local-guard.sh'

# A machine that already carries its own PreToolUse guard alongside a stale copy
# of the managed one, plus a local key this repository has no opinion about.
jq -n --arg foreign "$foreign" '{
  theme: "dark",
  hooks: {
    PreToolUse: [
      {matcher: "Edit|Write|NotebookEdit|Bash",
       hooks: [{type: "command", command: "$HOME/.claude/hooks/branch-gate.sh"}]},
      {matcher: "Edit|Write|NotebookEdit|Bash",
       hooks: [{type: "command", command: $foreign, statusMessage: "local"}]}
    ]
  }
}' >"$settings"

HOME="$test_home" "$SRC/bin/build-adapters.sh" >/dev/null

# The generated instructions keep the outward gate's operating rules and name
# the writes it judges as a set, with the path of the reference that lists each
# one. The list itself is not repeated in what every session loads (#486), so
# it must not come back; docs/repository-policy.md still has to hold it.
claude_adapter="$test_home/.claude/CLAUDE.md"
if grep -Fq 'other `gh` writes (`gh issue delete`' "$claude_adapter"; then
  fail "generated Claude instructions still exclude the covered issue delete"
fi
policy_reference="$SRC/docs/repository-policy.md"
for kept in \
  'default `ask` everywhere; `remind` means `ask`' \
  '`push`, `pr:new`, `pr:N`, `issue:N` or `merge:N`' \
  'Writing one asks under every policy but `off`' \
  'No grant counts on a protected branch' \
  'Run the push and each `gh` write as its own command' \
  'a named set of `gh pr`, `gh issue` and `gh api` writes' \
  "[repository policy reference](<$policy_reference>)"; do
  grep -Fq -- "$kept" "$claude_adapter" || fail "generated Claude instructions omit: $kept"
done
[[ -s "$policy_reference" ]] || fail "the policy reference the adapter names does not exist: $policy_reference"
for listed in \
  'gh pr create|comment|edit|review|ready|close|merge|reopen|lock|unlock|update-branch|revert' \
  'gh issue create|comment|edit|close|reopen|lock|unlock|pin|unpin|delete|transfer|develop' \
  'No grant covers `gh pr revert` or `gh issue delete|transfer|develop`' \
  'Known literal `gh issue develop N --list` forms'; do
  grep -Fq -- "$listed" "$policy_reference" || fail "the policy reference omits: $listed"
  if grep -Fq -- "$listed" "$claude_adapter"; then
    fail "the always-loaded Claude instructions repeat what the policy reference lists: $listed"
  fi
done

jq -e --arg foreign "$foreign" \
  '[.hooks.PreToolUse[].hooks[].command] | index($foreign) != null' "$settings" >/dev/null ||
  fail "a locally-added hook entry was deleted by the merge"
jq -e '[.hooks.PreToolUse[].hooks[].command] | index("$HOME/.claude/hooks/branch-gate.sh") != null' \
  "$settings" >/dev/null || fail "the managed hook entry is missing"
jq -e '.theme == "dark"' "$settings" >/dev/null || fail "an undeclared local key was lost"

# The managed entry must not accumulate a duplicate on every rebuild.
before="$(jq '.hooks.PreToolUse | length' "$settings")"
HOME="$test_home" "$SRC/bin/build-adapters.sh" >/dev/null
[[ "$(jq '.hooks.PreToolUse | length' "$settings")" == "$before" ]] ||
  fail "rebuild duplicated hook entries"

# A foreign entry is not this repository's business, so it is not drift.
HOME="$test_home" "$SRC/bin/build-adapters.sh" --check >/dev/null ||
  fail "a foreign hook entry was reported as drift"

# An edited MANAGED entry still is.
jq '(.hooks.PreToolUse[] | select(.hooks[0].command | test("branch-gate")) | .matcher) = "Bash"' \
  "$settings" >"$settings.tmp" && mv "$settings.tmp" "$settings"
if HOME="$test_home" "$SRC/bin/build-adapters.sh" --check >/dev/null 2>&1; then
  fail "an edited managed hook entry was not reported as drift"
fi

# An unresolvable @import is reported as its own failure, not as drift. The
# vocabulary is the assertion: `drift` means the installed file differs from
# what would be generated, and this is the case where it does not differ and is
# still wrong -- so calling it drift would send the reader to a remedy that
# cannot fix it. $SRC/rules cannot be renamed from here, so the dead target is
# introduced by hand instead; that also makes it drift, which is why the test
# looks for the import line rather than merely a non-zero exit.
HOME="$test_home" "$SRC/bin/build-adapters.sh" >/dev/null
printf '@%s\n' "$tmp/not-a-real-file.md" >>"$test_home/.claude/CLAUDE.md"
out="$(HOME="$test_home" "$SRC/bin/build-adapters.sh" --check 2>&1)" &&
  fail "--check accepted an unresolvable @import target"
case "$out" in
  *"missing import:"*) ;;
  *) fail "--check did not report an unresolved import: $out" ;;
esac
case "$out" in
  *"those rules load as nothing, silently."*) ;;
  *) fail "--check did not explain what an unresolved import costs" ;;
esac

# A home path holding an apostrophe (#723). install_rendered's cleanup trap
# used to wrap the staged file's path in single quotes; with an apostrophe in
# it the trap was no longer valid shell, and under set -e that syntax error
# ended the whole build with status 2 right after the first adapter was moved
# into place.
quote_home="$tmp/o'neil/home"
mkdir -p "$quote_home/.claude"
status=0
out="$(HOME="$quote_home" "$SRC/bin/build-adapters.sh" 2>&1)" || status=$?
[[ "$status" == 0 ]] || fail "a home path with an apostrophe failed the build (status $status): $out"
case "$out" in
  *"return trap"*) fail "a cleanup trap failed under a home path with an apostrophe: $out" ;;
esac
[[ -s "$quote_home/.claude/CLAUDE.md" && -s "$quote_home/.codex/AGENTS.md" ]] ||
  fail "a home path with an apostrophe did not get both adapters"
leftover="$(find "$quote_home" -name '.llmctx-adapter.*' -print)"
[[ -z "$leftover" ]] || fail "a staged adapter file was left behind: $leftover"

rm -rf "$tmp"
echo "build-adapters tests passed."
