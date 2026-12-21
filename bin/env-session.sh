#!/usr/bin/env bash
# Portable preflight for Codex, a shell session, or any caller without hooks.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/context-session.sh
source "$SCRIPT_DIR/lib/context-session.sh"
# shellcheck source=lib/policy.sh
source "$SCRIPT_DIR/lib/policy.sh"
command -v jq >/dev/null 2>&1 || {
  echo 'env session: jq is required' >&2
  exit 2
}
[[ "$#" -le 1 ]] || {
  echo 'usage: agent-harness env session [directory]' >&2
  exit 2
}
root="${1:-$PWD}"
[[ -d "$root" ]] || {
  echo 'env session: no such directory' >&2
  exit 2
}
root="$(cd "$root" && pwd -P)"
production="$(llmctx_production_names_message)"
# A notice, not a finding: it does not change the exit status.
[[ -z "$production" ]] || printf '%s\n\n' "$production"
# Likewise a notice: a lowered guard is named, never refused (#401).
lowered="$(llmctx_policy_lowered_message "$root")"
[[ -z "$lowered" ]] || printf '%s\n\n' "$lowered"
message="$(llmctx_context_session_message "$root")"
if [[ -n "$message" ]]; then
  printf '%s\n' "$message"
  exit 1
fi
echo 'No AWS session finding (unbound contexts are not checked).'
