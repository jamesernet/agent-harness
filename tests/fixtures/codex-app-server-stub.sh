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
            'def shell_path: if test("^[A-Za-z0-9_./:-]+$") then . else @sh end;
            def metadata($event; $key; $matcher):
              {eventName:$event, key:$key, matcher:$matcher, source:"user",
               sourcePath:(env.CODEX_HOME + "/hooks.json"), handlerType:"command",
               currentHash:"fixture-hash", displayOrder:0, isManaged:false, timeoutSec:10};
            [({command:($c | shell_path), enabled:$e, trustStatus:$t} + metadata("preToolUse"; "fixture-gate"; "Bash")),
             ({command:($s | shell_path), enabled:$e, trustStatus:$st} + metadata("sessionStart"; "fixture-notice"; null))]
            | if env.STUB_CODEX_VARIANT == "other-event-first" then
                [ (.[1] | .eventName="preToolUse" | .trustStatus="trusted"), .[] ]
              elif env.STUB_CODEX_VARIANT == "other-event-only" then map(if .eventName=="sessionStart" then .eventName="preToolUse" | .trustStatus="trusted" else . end)
              elif env.STUB_CODEX_VARIANT == "other-source" then map(.sourcePath="/other/hooks.json")
              elif env.STUB_CODEX_VARIANT == "no-source" then map(del(.sourcePath))
              elif env.STUB_CODEX_VARIANT == "duplicate" then . + [.[1]]
              elif env.STUB_CODEX_VARIANT == "reversed" then reverse
              else . end
            | {id:$id,result:{data:[{cwd:env.CODEX_HOME,hooks:.,warnings:[],errors:[]}]}}'
          ;;
      esac
      ;;
  esac
done
