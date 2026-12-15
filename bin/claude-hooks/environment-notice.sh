#!/usr/bin/env bash
# SessionStart can notify the person and agent, but cannot refuse execution.
set -euo pipefail
trap 'exit 0' ERR
command -v jq >/dev/null 2>&1 || exit 0
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$SCRIPT_DIR/llmctx-context-session.sh"
[[ -f "$LIB" ]] || LIB="$SCRIPT_DIR/../lib/context-session.sh"
# shellcheck source=../lib/context-session.sh
source "$LIB"
cwd="$(jq -er '.cwd | select(type == "string" and startswith("/"))' 2>/dev/null)" || exit 0
[[ -d "$cwd" ]] || exit 0
cwd="$(cd "$cwd" && pwd -P)"
message="$(llmctx_context_session_message "$cwd")"
production="$(llmctx_production_names_message)"
[[ -n "$message$production" ]] || exit 0
jq -n --arg aws "$message" --arg production "$production" \
  '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:([
      (if $aws != "" then "AWS environment notice: \($aws) Stop work in this context and explain the mismatch to the person before continuing." else empty end),
      (if $production != "" then "Production credential notice: \($production)" else empty end)
    ] | join("\n\n"))},
    systemMessage:([$aws, $production] | map(select(. != "")) | join("\n\n"))}'
