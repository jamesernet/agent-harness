#!/usr/bin/env bash
set -euo pipefail

# The Claude gates judge another runner's tool names as the Claude tools they
# stand for (#698). Grok runs these gates through its Claude compatibility: it
# maps Claude's names when it matches a hook, and sends its own in the input.
# Each case below feeds a gate the same call twice, once under Claude Code's
# name and once under the runner's, and expects the same decision. The Claude
# name's decision is checked to be an ask or a deny first, so a case cannot
# pass by both answers being an allow.
#
# Names captured from a live Grok Build 1.0.122 run (#698): search_replace and
# run_terminal_command, with the fields used here. The rest come from the
# guide Grok ships (10-hooks.md, "Tool Name Aliases") and are not captured:
# hashline_edit, and Shell, StrReplace, Write and EditNotebook under its Cursor
# preset. Their fields are the guide's, or file_path where it names none.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOKS="$SRC/bin/claude-hooks"

# No "llmctx" in the name: the outward gate reads that word as a payload that
# may be covered, which would hide whether its no-library fallback fires.
tmp="$(mktemp -d "${TMPDIR:-/tmp}/runner-tool-names.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
unset CLAUDE_CONFIG_DIR
mkdir -p "$HOME/.claude" "$HOME/.claude-acme" "$HOME/repos/acme/app"
# The gates treat paths under $TMPDIR as scratch, and these fixtures live under
# the real one, so the hooks get a scratch root of their own.
scratch_root="$tmp/scratch-root"
mkdir -p "$scratch_root"

fail() {
  echo "runner tool names test failed: $*" >&2
  exit 1
}

# A repository on protected main, with a profile under which the branch gate
# denies, so its decision is visible.
repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com
git -C "$repo" config user.name T
git -C "$repo" commit -q --allow-empty -m root
printf '%s\n' '{"schemaVersion":1,"profile":"client"}' >"$repo/.llmctx.json"

# The literals are split so this file can be edited by an agent without the
# gates under test matching its own source.
PUSH="git"" push origin main"
RESET="git"" reset --hard"
COMMIT="git"" commit -m x"

decide() { # <gate, or a path to one> <payload> -> allow|ask|deny
  local out hook="$1"
  [[ "$hook" == /* ]] || hook="$HOOKS/$hook"
  out="$(printf '%s' "$2" | TMPDIR="$scratch_root" bash "$hook" 2>/dev/null || true)"
  if [[ -z "${out//[[:space:]]/}" ]]; then
    echo allow
    return
  fi
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || echo allow
}

reason() { # <gate, or a path to one> <payload>
  local hook="$1"
  [[ "$hook" == /* ]] || hook="$HOOKS/$hook"
  printf '%s' "$2" | TMPDIR="$scratch_root" bash "$hook" 2>/dev/null |
    jq -r '.hookSpecificOutput.permissionDecisionReason // ""' 2>/dev/null || true
}

call() { # <tool> <cwd> <tool_input json>
  jq -nc --arg t "$1" --arg c "$2" --argjson i "$3" \
    '{hook_event_name:"PreToolUse", session_id:"test", tool_name:$t, cwd:$c, tool_input:$i}'
}

same() { # <gate> <description> <claude payload> <runner payload>
  local want got
  want="$(decide "$1" "$3")"
  [[ "$want" == ask || "$want" == deny ]] ||
    fail "test setup: $1 gave $want for the Claude-named call in \"$2\""
  got="$(decide "$1" "$4")"
  [[ "$got" == "$want" ]] || fail "$1, $2: Claude's name gets $want, the runner's gets $got"
}

file_in() { jq -nc --arg f "$1" '{file_path:$f, old_string:"a", new_string:"b"}'; }
path_in() { jq -nc --arg f "$1" '{path:$f, old_string:"a", new_string:"b"}'; }
cmd_in() { jq -nc --arg c "$1" '{command:$c, description:"a description"}'; }

note="$repo/note.txt"
book="$repo/book.ipynb"

# ---------------------------------------------------------------- branch gate
G=branch-gate.sh
same "$G" "an edit on main, as search_replace" \
  "$(call Edit "$repo" "$(file_in "$note")")" "$(call search_replace "$repo" "$(file_in "$note")")"
same "$G" "an edit on main, as hashline_edit" \
  "$(call Edit "$repo" "$(file_in "$note")")" "$(call hashline_edit "$repo" "$(file_in "$note")")"
same "$G" "an edit on main, as StrReplace with path" \
  "$(call Edit "$repo" "$(file_in "$note")")" "$(call StrReplace "$repo" "$(path_in "$note")")"
same "$G" "a write on main, as Write with path" \
  "$(call Write "$repo" "$(file_in "$note")")" "$(call Write "$repo" "$(path_in "$note")")"
same "$G" "a notebook edit on main, as EditNotebook" \
  "$(call NotebookEdit "$repo" "$(jq -nc --arg f "$book" '{notebook_path:$f, new_source:"x"}')")" \
  "$(call EditNotebook "$repo" "$(jq -nc --arg f "$book" '{target_notebook:$f}')")"
same "$G" "a commit on main, as run_terminal_command" \
  "$(call Bash "$repo" "$(cmd_in "$COMMIT")")" "$(call run_terminal_command "$repo" "$(cmd_in "$COMMIT")")"
same "$G" "a commit on main, as Shell" \
  "$(call Bash "$repo" "$(cmd_in "$COMMIT")")" "$(call Shell "$repo" "$(cmd_in "$COMMIT")")"
# The path a runner names is the one judged: an edit outside any repository is
# not on main, whatever the session's directory is.
[[ "$(decide "$G" "$(call StrReplace "$repo" "$(path_in "$tmp/elsewhere.txt")")")" == allow ]] ||
  fail "$G judged a StrReplace by the session's directory instead of its path"
[[ "$(decide "$G" "$(call EditNotebook "$repo" "$(jq -nc --arg f "$tmp/book.ipynb" '{target_notebook:$f}')")")" == allow ]] ||
  fail "$G judged an EditNotebook by the session's directory instead of its target_notebook"

# -------------------------------------------------------------- outward gate
G=outward-gate.sh
same "$G" "a push, as run_terminal_command" \
  "$(call Bash "$repo" "$(cmd_in "$PUSH")")" "$(call run_terminal_command "$repo" "$(cmd_in "$PUSH")")"
same "$G" "a push, as Shell" \
  "$(call Bash "$repo" "$(cmd_in "$PUSH")")" "$(call Shell "$repo" "$(cmd_in "$PUSH")")"
same "$G" "an edit to the grants file, as search_replace" \
  "$(call Edit "$repo" "$(file_in "$repo/.git/config")")" \
  "$(call search_replace "$repo" "$(file_in "$repo/.git/config")")"
same "$G" "an edit to the grants file, as StrReplace with path" \
  "$(call Edit "$repo" "$(file_in "$repo/.git/config")")" \
  "$(call StrReplace "$repo" "$(path_in "$repo/.git/config")")"
same "$G" "a write to the grants file, as Write with path" \
  "$(call Write "$repo" "$(file_in "$repo/.git/config")")" \
  "$(call Write "$repo" "$(path_in "$repo/.git/config")")"

# Copied alone, with no libraries beside it, the outward gate cannot map a
# name. It still asks on a push under either name, as it does without jq.
lonely="$tmp/lonely"
mkdir -p "$lonely"
cp "$HOOKS/outward-gate.sh" "$lonely/"
same "$lonely/outward-gate.sh" "a push with no libraries, as run_terminal_command" \
  "$(call Bash "$repo" "$(cmd_in "$PUSH")")" "$(call run_terminal_command "$repo" "$(cmd_in "$PUSH")")"
[[ "$(decide "$lonely/outward-gate.sh" "$(call frobnicate "$repo" "$(cmd_in "$PUSH")")")" == ask ]] ||
  fail "outward-gate.sh with no libraries let an unknown tool's push through"
# The ask comes from the fallback, not from a judgment that found libraries.
[[ "$(reason "$lonely/outward-gate.sh" "$(call run_terminal_command "$repo" "$(cmd_in "$PUSH")")")" == *"one of its libraries is missing"* ]] ||
  fail "the copy of outward-gate.sh with no libraries did not ask through its fallback"
# A separate git dir's config names no covered command; an Edit to it asks, and
# so must the runner's edit.
# The fixture paths alone must not make the lonely gate ask, or the case below
# would pass whatever its fallback does: a word the gate watches for in the
# temporary directory's path would do it.
[[ "$(decide "$lonely/outward-gate.sh" "$(call search_replace "$repo" "$(file_in "$note")")")" == allow ]] ||
  fail "test setup: the fixture paths alone make the outward gate with no libraries ask"
same "$lonely/outward-gate.sh" "an edit to a separate git dir's config with no libraries, as search_replace" \
  "$(call Edit "$repo" "$(file_in "$tmp/gitdir/config")")" \
  "$(call search_replace "$repo" "$(file_in "$tmp/gitdir/config")")"

# ---------------------------------------------------------- irreversible gate
G=irreversible-gate.sh
same "$G" "a hard reset, as run_terminal_command" \
  "$(call Bash "$repo" "$(cmd_in "$RESET")")" "$(call run_terminal_command "$repo" "$(cmd_in "$RESET")")"
same "$G" "a hard reset, as Shell" \
  "$(call Bash "$repo" "$(cmd_in "$RESET")")" "$(call Shell "$repo" "$(cmd_in "$RESET")")"

# -------------------------------------------------------------- account gate
G=account-gate.sh
git config --global --add llmctx.claudeAccount "acme=$HOME/.claude-acme"
git config --global --add llmctx.accountRoute "acme=~/repos/acme"
routed="$HOME/repos/acme/app"
same "$G" "an edit in a routed tree, as search_replace" \
  "$(call Edit "$HOME" "$(file_in "$routed/x.py")")" "$(call search_replace "$HOME" "$(file_in "$routed/x.py")")"
same "$G" "an edit in a routed tree, as StrReplace with path" \
  "$(call Edit "$HOME" "$(file_in "$routed/x.py")")" "$(call StrReplace "$HOME" "$(path_in "$routed/x.py")")"
same "$G" "a command in a routed tree, as run_terminal_command" \
  "$(call Bash "$routed" "$(cmd_in "make")")" "$(call run_terminal_command "$routed" "$(cmd_in "make")")"
# The directory a runner's shell command names is the one judged, not the
# session's.
same "$G" "a cd into a routed tree from home, as run_terminal_command" \
  "$(call Bash "$HOME" "$(cmd_in "cd $routed && make")")" \
  "$(call run_terminal_command "$HOME" "$(cmd_in "cd $routed && make")")"

# ------------------------------------------------------------ unknown names
# A tool name no gate knows asks, and the reason names it, so a runner that
# renames a tool shows up as a prompt instead of an allow (owner's decision on
# #698). The account gate is judged with the routes above in place.
unknown="$(call frobnicate_file "$repo" "$(file_in "$note")")"
for G in branch-gate.sh outward-gate.sh irreversible-gate.sh account-gate.sh; do
  [[ "$(decide "$G" "$unknown")" == ask ]] || fail "$G did not ask for an unknown tool name"
  [[ "$(reason "$G" "$unknown")" == *'`frobnicate_file`'* ]] ||
    fail "$G's reason for an unknown tool does not name it"
done

# Claude Code's own tools that a gate does not judge stay silent, as before: a
# widened matcher must not make a gate ask before every Read.
for tool in Read Glob Grep WebFetch Task mcp__server__tool; do
  quiet="$(call "$tool" "$repo" "$(file_in "$note")")"
  for G in branch-gate.sh outward-gate.sh irreversible-gate.sh account-gate.sh; do
    [[ "$(decide "$G" "$quiet")" == allow ]] || fail "$G judged Claude Code's $tool"
  done
done

echo "runner tool names test passed"
