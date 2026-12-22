#!/usr/bin/env bash
set -euo pipefail

# A stand-in for `codex app-server`, for the tests of doctor's Codex hook trust
# check. It answers initialize and hooks/list in the shape codex-cli 0.177.4
# answers them, and reports the managed hook in $CODEX_HOME with the trust
# status in STUB_CODEX_TRUST: trusted (the default), untrusted, modified,
# `disabled` (trusted, and switched off in /hooks), `missing` (no such hook,
# with Codex's parse warning), `silent` (no answer) or `hang` (never answers
# and never exits, even when its input closes).

[[ "${1:-}" == "app-server" ]] || exit 2
trust="${STUB_CODEX_TRUST:-trusted}"
[[ "$trust" != "hang" ]] || exec sleep 600
enabled=true
if [[ "$trust" == "disabled" ]]; then
  trust=trusted
  enabled=false
fi

while IFS= read -r line; do
  id="$(jq -r '.id // empty' <<<"$line")"
  case "$(jq -r '.method // empty' <<<"$line")" in
    initialize)
      jq -nc --argjson id "$id" '{id: $id, result: {codexHome: env.CODEX_HOME}}'
      ;;
    hooks/list)
      case "$trust" in
        silent) ;;
        missing)
          jq -nc --argjson id "$id" --arg w "failed to parse hooks config $CODEX_HOME/hooks.json" \
            '{id: $id, result: {data: [{hooks: [], warnings: [$w], errors: []}]}}'
          ;;
        *)
          jq -nc --argjson id "$id" --arg c "$CODEX_HOME/hooks/codex-gate.sh" --arg t "$trust" --argjson e "$enabled" \
            --arg s "$CODEX_HOME/hooks/environment-notice.sh" --arg st "${STUB_CODEX_SESSION_TRUST:-$trust}" \
            '{id: $id, result: {data: [{hooks: [
              {command: $c, eventName: "preToolUse", enabled: $e, trustStatus: $t},
              {command: $s, eventName: "sessionStart", enabled: $e, trustStatus: $st}
            ], warnings: [], errors: []}]}}'
          ;;
      esac
      ;;
  esac
done
