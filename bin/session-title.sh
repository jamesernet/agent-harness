#!/usr/bin/env bash
set -euo pipefail

# agent-harness session-title <name>: this Claude Code session takes <name> at
# the owner's next prompt, through its session-title hook (#333). An agent
# cannot rename its own session; this leaves the request the hook answers.
#
# It refuses, and says to ask the owner for /rename instead, outside a Claude
# Code session and where the account does not have the hook: a request no hook
# answers would only look like it worked.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/session-name.sh
source "$SCRIPT_DIR/lib/session-name.sh"

usage() {
  echo "usage: agent-harness session-title <name>" >&2
  exit 2
}

[[ $# -eq 1 ]] || usage
name="$1"
llmctx_session_valid_name "$name" || {
  echo "agent-harness session-title: '$name' is not a session name (letters, digits, '.', '_', '-')" >&2
  exit 2
}

sid="${CLAUDE_CODE_SESSION_ID:-}"
if ! llmctx_session_valid_id "$sid"; then
  echo "agent-harness session-title: not inside a Claude Code session, so no hook can name it; ask the owner to /rename $name" >&2
  exit 1
fi

account="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
account="${account%/}"
hook="$account/hooks/session-title.sh"
# The installer writes a hook under $HOME as the literal text $HOME/..., which
# Claude Code expands (llmctx_account_home_path), so expand it to compare.
if [[ ! -x "$hook" ]] || ! jq -e --arg h "$hook" --arg home "$HOME" \
  '[.hooks.UserPromptSubmit[]?.hooks[]?.command | strings | sub("^\\$HOME(?=/)"; $home)] | any(. == $h)' \
  "$account/settings.json" >/dev/null 2>&1; then
  echo "agent-harness session-title: the session-title hook is not installed in $account; ask the owner to /rename $name" >&2
  exit 1
fi

dir="$(llmctx_session_title_dir)"
mkdir -p "$dir"
printf '%s\n' "$name" >"$dir/$sid.tmp"
mv "$dir/$sid.tmp" "$dir/$sid"
echo "this session takes the name $name at the owner's next prompt"
