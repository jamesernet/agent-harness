#!/usr/bin/env bash
set -euo pipefail

# Cover for session self-naming (#333). `agent-harness session-title <name>`
# leaves a renaming request for this Claude Code session, and the
# UserPromptSubmit hook bin/claude-hooks/session-title.sh answers the owner's
# next prompt with it as `sessionTitle`, once. With no request, the hook names a
# session that has no name yet and works in a feature/ or fix/ worktree after
# its branch. It fails open: nothing it cannot read ever blocks a prompt.
#
# Every case runs under `bash` from PATH and, where it exists, /bin/bash.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOK="$SRC/bin/claude-hooks/session-title.sh"
CMD="$SRC/bin/agent-harness"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/session-title-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
export HOME="$tmp/home" XDG_STATE_HOME="$tmp/state"
mkdir -p "$HOME"
requests="$XDG_STATE_HOME/agent-harness/session-titles"

fail() {
  echo "session-title test failed: $*" >&2
  exit 1
}

shells=(bash)
[[ -x /bin/bash ]] && shells+=(/bin/bash)

# A main checkout, named ah, with a linked worktree on a feature branch.
repo="$tmp/org/ah"
mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m root
git -C "$repo" worktree add -q -b feature/41-name-me "$tmp/org/ah-worktrees/feature-41-name-me"
git -C "$repo" worktree add -q -b chore/tidy "$tmp/org/ah-worktrees/chore-tidy"
wt="$tmp/org/ah-worktrees/feature-41-name-me"
mkdir -p "$wt/sub"

# input <session-id> <cwd> [<session_title JSON, or "absent">]
input() {
  local title="${3:-null}"
  if [[ "$title" == absent ]]; then
    jq -cn --arg s "$1" --arg c "$2" '{hook_event_name: "UserPromptSubmit", session_id: $s, cwd: $c, prompt: "go"}'
  else
    jq -cn --arg s "$1" --arg c "$2" --argjson t "$title" \
      '{hook_event_name: "UserPromptSubmit", session_id: $s, cwd: $c, prompt: "go", session_title: $t}'
  fi
}

# hook <shell> <stdin>: sets out and rc
hook() {
  rc=0
  out="$("$1" "$HOOK" <<<"$2" 2>"$tmp/err")" || rc=$?
  [[ "$rc" == 0 ]] || fail "$1: the hook exited $rc: $(cat "$tmp/err")"
}

titled() { # titled <name>: the hook's answer names the session <name>
  [[ "$(jq -r '.hookSpecificOutput | select(.hookEventName == "UserPromptSubmit") | .sessionTitle' <<<"$out" 2>/dev/null)" == "$1" ]] ||
    fail "$sh: wanted the title '$1', got: ${out:-nothing}"
}
silent() { # silent <case>
  [[ -z "$out" ]] || fail "$sh: $1 answered: $out"
}

request() { # request <session-id> <name>
  mkdir -p "$requests"
  printf '%s\n' "$2" >"$requests/$1"
}

for sh in "${shells[@]}"; do
  rm -rf "$requests"

  # --- a request is answered once ---------------------------------------------
  request sid-1 ah-333-self-naming
  hook "$sh" "$(input sid-1 "$repo" '"ah-320-old"')"
  titled ah-333-self-naming
  [[ ! -e "$requests/sid-1" ]] || fail "$sh: the request was not used up"
  # The owner's own rename after it stands: the next prompt changes nothing.
  hook "$sh" "$(input sid-1 "$repo" '"owners-choice"')"
  silent "a prompt after the request was used"

  # A request for the name the session already has is used up, unanswered.
  request sid-2 ah-7-same
  hook "$sh" "$(input sid-2 "$repo" '"ah-7-same"')"
  silent "a request for the current name"
  [[ ! -e "$requests/sid-2" ]] || fail "$sh: a request for the current name was kept"

  # Another session's request is not this one's.
  request sid-other ah-9-theirs
  hook "$sh" "$(input sid-3 "$repo")"
  silent "a session with only another session's request"
  [[ -e "$requests/sid-other" ]] || fail "$sh: another session's request was used up"

  # A request whose name msg could not address is dropped.
  request sid-4 "not a name"
  hook "$sh" "$(input sid-4 "$repo" '"x"')"
  silent "a request with an unusable name"

  # --- with no request, an unnamed session in a feature worktree --------------
  hook "$sh" "$(input sid-5 "$wt/sub")"
  titled ah-41-name-me
  # ... but never one that has a name already,
  hook "$sh" "$(input sid-5 "$wt" '"owners-choice"')"
  silent "a named session in a feature worktree"
  # nor when the input does not say whether it has one,
  hook "$sh" "$(input sid-5 "$wt" absent)"
  silent "a feature worktree with session_title absent"
  # nor on main, nor on a branch outside feature/ and fix/.
  hook "$sh" "$(input sid-5 "$repo")"
  silent "an unnamed session on main"
  hook "$sh" "$(input sid-5 "$tmp/org/ah-worktrees/chore-tidy")"
  silent "an unnamed session on chore/tidy"
  hook "$sh" "$(input sid-5 "$tmp")"
  silent "an unnamed session outside any repository"

  # --- fails open ---------------------------------------------------------------
  hook "$sh" "not json"
  silent "unreadable input"
  # A session id that is a path is not followed out of the request folder.
  printf 'ah-6-escaped\n' >"$XDG_STATE_HOME/agent-harness/hook-escape"
  hook "$sh" "$(input "../hook-escape" "$repo" '"x"')"
  silent "a session id that is a path"
  [[ -e "$XDG_STATE_HOME/agent-harness/hook-escape" ]] || fail "$sh: a session id that is a path removed a file"
  hook "$sh" ""
  silent "empty input"
done

# --- agent-harness session-title -------------------------------------------------
# run_cmd <args...>: runs bin/session-title.sh under $sh; sets out, err and rc
run_cmd() {
  rc=0
  out="$("$sh" "$SRC/bin/session-title.sh" "$@" 2>"$tmp/err")" || rc=$?
  err="$(cat "$tmp/err")"
}
# settings_naming <command>: an account settings.json whose UserPromptSubmit
# hook runs <command>
settings_naming() {
  jq -n --arg c "$1" '{hooks: {UserPromptSubmit: [{hooks: [{type: "command", command: $c}]}]}}'
}

for sh in "${shells[@]}"; do
  rm -rf "$requests" "$HOME/.claude" "$tmp/other-account"
  unset CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR

  run_cmd ah-1-x
  [[ "$rc" == 1 ]] || fail "$sh: outside a Claude Code session the command exited $rc"
  [[ "$err" == *"/rename"* ]] || fail "$sh: outside a session the refusal does not point at /rename: $err"

  export CLAUDE_CODE_SESSION_ID=sid-9
  run_cmd ah-1-x
  [[ "$rc" == 1 ]] || fail "$sh: with no hook installed the command exited $rc"
  [[ "$err" == *"/rename ah-1-x"* ]] || fail "$sh: with no hook the refusal does not say what to ask for: $err"
  [[ ! -e "$requests/sid-9" ]] || fail "$sh: a request was left with no hook to answer it"

  # Installed means the hook is in the account's hooks/ and its settings run it.
  mkdir -p "$HOME/.claude/hooks"
  cp "$HOOK" "$HOME/.claude/hooks/session-title.sh"
  run_cmd ah-1-x
  [[ "$rc" == 1 ]] || fail "$sh: a hook file the settings do not name counted as installed"
  # The installer writes a command under $HOME as the literal text $HOME/...
  # shellcheck disable=SC2016 # the literal $HOME is the point
  settings_naming '$HOME/.claude/hooks/session-title.sh' >"$HOME/.claude/settings.json"
  run_cmd ah-1-x
  [[ "$rc" == 0 ]] || fail "$sh: with the hook installed as the installer writes it, the command exited $rc: $err"
  [[ "$(cat "$requests/sid-9")" == ah-1-x ]] || fail "$sh: the request does not hold the name"
  [[ "$out" == *"next prompt"* ]] || fail "$sh: the command does not say when the name lands: $out"

  # The account is CLAUDE_CONFIG_DIR where it is set, written out in full when
  # it is outside $HOME, and a trailing slash on it does not matter.
  export CLAUDE_CONFIG_DIR="$tmp/other-account/"
  run_cmd ah-1-y
  [[ "$rc" == 1 ]] || fail "$sh: another account's hook counted for this one"
  mkdir -p "$tmp/other-account/hooks"
  cp "$HOOK" "$tmp/other-account/hooks/session-title.sh"
  settings_naming "$tmp/other-account/hooks/session-title.sh" >"$tmp/other-account/settings.json"
  run_cmd ah-1-y
  [[ "$rc" == 0 ]] || fail "$sh: a hook installed in CLAUDE_CONFIG_DIR exited $rc: $err"
  unset CLAUDE_CONFIG_DIR

  for bad in "has space" "../x" "" "a/b"; do
    run_cmd "$bad"
    [[ "$rc" == 2 ]] || fail "$sh: the name '$bad' was not refused: rc $rc"
  done
  run_cmd
  [[ "$rc" == 2 ]] || fail "$sh: no name exited $rc"
  export CLAUDE_CODE_SESSION_ID="../escape"
  run_cmd ah-1-x
  [[ "$rc" == 1 ]] || fail "$sh: a session id that is a path exited $rc"
  [[ ! -e "$XDG_STATE_HOME/agent-harness/escape" ]] || fail "$sh: a session id escaped the request folder"
done

# The dispatcher reaches the command.
unset CLAUDE_CODE_SESSION_ID
rc=0
"$CMD" session-title ah-1-x 2>"$tmp/err" || rc=$?
[[ "$rc" == 1 && "$(cat "$tmp/err")" == *"/rename"* ]] || fail "agent-harness session-title did not reach the command: rc $rc"

echo "session-title: ok"
