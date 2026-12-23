#!/usr/bin/env bash
# llmctx-hook: environment-notice.sh from jamesernet/agent-harness
# Gemini SessionStart is advisory only: no decision can block startup.
# Only the sanitized environment passed by Gemini is visible to this notice.
set -Eeuo pipefail
unavailable() {
  printf '%s\n' '{"systemMessage":"Environment preflight unavailable; run agent-harness env session explicitly. This notice cannot block startup."}'
  exit 0
}
trap unavailable ERR
command -v jq >/dev/null 2>&1 || unavailable
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
input="$(cat)"
jq -es 'length == 1 and (.[0] | type == "object")' <<<"$input" >/dev/null 2>&1 || unavailable
event="$(jq -er '.hook_event_name | select(type == "string")' <<<"$input")" || unavailable
[[ "$event" == SessionStart ]] || exit 0
cwd="$(jq -er '.cwd | select(type == "string" and startswith("/") and (contains("\u0000") | not))' <<<"$input")" || unavailable
[[ -d "$cwd" ]] || unavailable
# Reuse canonical notice composition and environment/policy helpers. The
# canonical notice already emits the two Gemini-supported context fields.
NOTICE="$SCRIPT_DIR/../claude-hooks/environment-notice.sh"
for dependency in "$NOTICE" "$SCRIPT_DIR/../lib/context-session.sh" \
  "$SCRIPT_DIR/../lib/context-policy.sh" "$SCRIPT_DIR/../lib/policy.sh"; do
  [[ -r "$dependency" && -s "$dependency" ]] || unavailable
done
out="$(bash "$NOTICE" <<<"$input")" || unavailable
[[ -n "${out//[[:space:]]/}" ]] || exit 0
jq -es 'length == 1 and (.[0] | (.systemMessage | type == "string") and
  (.hookSpecificOutput.additionalContext | type == "string"))' <<<"$out" >/dev/null 2>&1 || unavailable
jq -c '{systemMessage,hookSpecificOutput:{additionalContext:.hookSpecificOutput.additionalContext}}' <<<"$out"
