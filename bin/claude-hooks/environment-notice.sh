#!/usr/bin/env bash
# llmctx-hook: environment-notice.sh from jamesernet/agent-harness
# SessionStart can notify the person and agent, but cannot refuse execution.
set -euo pipefail
trap 'exit 0' ERR
command -v jq >/dev/null 2>&1 || exit 0
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$SCRIPT_DIR/llmctx-context-session.sh"
[[ -f "$LIB" ]] || LIB="$SCRIPT_DIR/../lib/context-session.sh"
# shellcheck source=../lib/context-session.sh
source "$LIB"
POLICY_LIB="$SCRIPT_DIR/llmctx-policy.sh"
[[ -f "$POLICY_LIB" ]] || POLICY_LIB="$SCRIPT_DIR/../lib/policy.sh"
# shellcheck source=../lib/policy.sh
source "$POLICY_LIB"
cwd="$(jq -er '.cwd | select(type == "string" and startswith("/"))' 2>/dev/null)" || exit 0
[[ -d "$cwd" ]] || exit 0
cwd="$(cd "$cwd" && pwd -P)"
message="$(llmctx_context_session_message "$cwd")"
production="$(llmctx_production_names_message)"
lowered="$(llmctx_policy_lowered_message "$cwd")"
[[ -n "$message$production$lowered" ]] || exit 0
jq -n --arg aws "$message" --arg production "$production" --arg lowered "$lowered" \
  '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:([
      (if $aws != "" then "AWS environment notice: \($aws) Stop work in this context and explain the mismatch to the person before continuing." else empty end),
      (if $production != "" then "Production credential notice: \($production)" else empty end),
      (if $lowered != "" then $lowered else empty end)
    ] | join("\n\n"))},
    systemMessage:([$aws, $production, $lowered] | map(select(. != "")) | join("\n\n"))}'
