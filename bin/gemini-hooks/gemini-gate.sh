#!/usr/bin/env bash
# llmctx-hook: gemini-gate.sh from jamesernet/agent-harness
# Render-only Gemini BeforeTool protocol translation. No command is evaluated.
# The canonical command gates keep their existing parser and fail-open limits;
# this wrapper catches only failures it can observe. See docs/runner-adapters.md.
set -Eeuo pipefail
trap 'echo "Gemini command gate failed internally; stop and inspect the hook." >&2; exit 2' ERR

command -v jq >/dev/null 2>&1 || {
  echo 'Gemini command gate requires jq; tool execution refused.' >&2
  exit 2
}
deny() {
  jq -nc --arg reason "$1" '{decision:"deny",reason:$reason}'
  exit 0
}
allow() {
  printf '{"decision":"allow"}\n'
  exit 0
}

input="$(cat)"
jq -es 'length == 1 and (.[0] | type == "object") and
  (.[0] | (.hook_event_name | type == "string" and length > 0) and
  (.tool_name | type == "string" and length > 0))' <<<"$input" >/dev/null 2>&1 ||
  deny 'Gemini command gate received malformed input.'
event="$(jq -r '.hook_event_name // empty' <<<"$input")"
tool="$(jq -r '.tool_name // empty' <<<"$input")"
[[ "$event" == BeforeTool && "$tool" == run_shell_command ]] || allow
jq -e '
  def text: type == "string" and (explode | index(0) == null);
  def path: text and (explode | index(10) == null);
  (.cwd | path and startswith("/")) and
  (.tool_input | type == "object") and
  (.tool_input.command | text and length > 0) and
  ((.tool_input | has("dir_path") | not) or (.tool_input.dir_path | path and length > 0))
' <<<"$input" >/dev/null 2>&1 || deny 'Gemini shell input needs a command string and an absolute cwd; paths containing NUL or LF are unsupported.'
cwd="$(jq -r .cwd <<<"$input")"
dir_path="$(jq -r '.tool_input.dir_path // empty' <<<"$input")"
case "$dir_path" in
  '') ;;
  /*) cwd="$dir_path" ;;
  *)
    # Gemini resolves relative dir_path against the workspace root, not cwd.
    [[ "${GEMINI_PROJECT_DIR:-}" == /* ]] ||
      deny 'Cannot resolve relative dir_path without an absolute GEMINI_PROJECT_DIR.'
    [[ "$GEMINI_PROJECT_DIR" != *$'\n'* ]] || deny 'Paths containing LF are unsupported.'
    cwd="$GEMINI_PROJECT_DIR/$dir_path"
    ;;
esac
# Match Gemini's path.resolve before the filesystem follows any symlinks.
cwd="$(jq -nr --arg path "$cwd" '$path | split("/") |
  reduce .[] as $part ([];
    if $part == "" or $part == "." then .
    elif $part == ".." then .[:-1]
    else . + [$part] end) | "/" + join("/")')"
[[ -d "$cwd" ]] || deny 'Gemini shell working directory is unavailable.'
# Keep trailing LF intact until after validation: both command substitution and
# the shared gates otherwise trim it and can select a different repository.
cwd="$(cd -P -- "$cwd" && printf '%s.' "$PWD")"
cwd="${cwd%.}"
[[ "$cwd" != *$'\n'* ]] || deny 'Physical paths containing LF are unsupported.'
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATE="$SCRIPT_DIR/../codex-hooks/codex-gate.sh"
for dependency in "$GATE" "$SCRIPT_DIR/../claude-hooks/irreversible-gate.sh" \
  "$SCRIPT_DIR/../lib/policy.sh" "$SCRIPT_DIR/../lib/target.sh"; do
  [[ -r "$dependency" && -s "$dependency" ]] || deny 'Gemini command gate dependency is unavailable.'
done
command -v git >/dev/null 2>&1 || deny 'Gemini command gate requires git.'
translated="$(jq -c --arg cwd "$cwd" \
  '{hook_event_name:"PreToolUse",tool_name:"Bash",cwd:$cwd,tool_input:{command:.tool_input.command}}' <<<"$input")"
# Explicit invocation failure blocks; silence is the existing gate's allow
# contract and may also hide an internal fail-open case. Do not call that safe.
out="$(bash "$GATE" --runner-name 'Gemini CLI' <<<"$translated")" ||
  deny 'The shared command gate failed; stop and inspect the hook.'
[[ -n "${out//[[:space:]]/}" ]] || allow
jq -es 'length == 1 and (.[0].hookSpecificOutput |
  .hookEventName == "PreToolUse" and .permissionDecision == "deny" and
  (.permissionDecisionReason | type == "string" and length > 0))' <<<"$out" >/dev/null 2>&1 ||
  deny 'The shared command gate returned an invalid decision.'
jq -c '{decision:"deny",reason:.hookSpecificOutput.permissionDecisionReason}' <<<"$out"
