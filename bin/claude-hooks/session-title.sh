#!/usr/bin/env bash
set -euo pipefail

# Claude Code UserPromptSubmit hook: a session takes its work's name without
# the owner typing /rename (#333).
#
# An agent cannot rename its own session, but a hook's `sessionTitle` can, and
# only this event's reaches `claude agents --json`, which msg, sessions and
# `claude attach` read: a SessionStart title is stored but never listed
# (spike on #333). So the name lands on the owner's next prompt.
#
#   1. A request left by `agent-harness session-title <name>` for this session
#      is answered once and used up. A hook title replaces a name the owner
#      gave, so answering it on every prompt would undo the owner's /rename.
#   2. With no request, a session with no name yet (session_title null, not
#      absent) working in a feature/ or fix/ worktree is named after its
#      branch, as `worktree.sh session-name` would name it.
#
# Fails OPEN on any error: it never blocks or delays a prompt it cannot read.
trap 'exit 0' ERR

command -v jq >/dev/null 2>&1 || exit 0
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$SCRIPT_DIR/llmctx-session-name.sh"
[[ -f "$LIB" ]] || LIB="$SCRIPT_DIR/../lib/session-name.sh"
[[ -f "$LIB" ]] || exit 0
# shellcheck source=../lib/session-name.sh
source "$LIB"

input="$(cat)"
sid="$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null)" || exit 0
llmctx_session_valid_id "$sid" || exit 0
current="$(jq -r '.session_title // empty' <<<"$input")"

request="$(llmctx_session_title_dir)/$sid"
if [[ -f "$request" ]]; then
  name="$(head -n 1 "$request")"
  rm -f "$request"
else
  jq -e 'has("session_title") and .session_title == null' <<<"$input" >/dev/null 2>&1 || exit 0
  cwd="$(jq -r '.cwd // empty' <<<"$input")"
  [[ -d "$cwd" ]] || exit 0
  branch="$(git -C "$cwd" symbolic-ref --quiet HEAD 2>/dev/null)" || exit 0
  branch="${branch#refs/heads/}"
  case "$branch" in
    feature/* | fix/*) ;;
    *) exit 0 ;;
  esac
  common="$(cd "$cwd" && git rev-parse --git-common-dir 2>/dev/null)" || exit 0
  common="$(cd "$cwd" && cd "$common" && pwd -P)" || exit 0
  [[ "$(basename "$common")" == .git ]] || exit 0
  name="$(llmctx_session_name "$(dirname "$common")" "$branch" 2>/dev/null)" || exit 0
fi

llmctx_session_valid_name "$name" || exit 0
[[ "$name" != "$current" ]] || exit 0
jq -cn --arg t "$name" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", sessionTitle: $t}}'
