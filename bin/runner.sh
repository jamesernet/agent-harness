#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  echo 'usage: agent-harness runner <render|describe> <claude|codex|grok|gemini>' >&2
  echo '       agent-harness runner hooks gemini' >&2
  echo '       agent-harness runner local-config <ollama|lmstudio>' >&2
  echo '       agent-harness runner discover grok --repo <disposable-repo> --expect <relative-path> [--executable <path>] [--timeout <seconds>]' >&2
  exit 2
}

if [[ "${1:-}" == discover && "${2:-}" == grok ]]; then
  shift 2
  exec python3 "$SCRIPT_DIR/runner-discover-grok.py" "$@"
fi
[[ "$#" -eq 2 ]] || usage
operation="$1" runner="$2"
if [[ "$operation" == local-config ]]; then
  case "$runner" in ollama | lmstudio) ;; *) usage ;; esac
  # This is stdout for a person to review, not a write to native configuration.
  # Endpoint, model and identity selection belong to the private workstation.
  cat <<EOF
# Review as a separate Codex profile file, using top-level config keys.
# Pass the model installed on your local server explicitly with --model.
# This selects local inference; it does not disable other tools or telemetry.
model_provider = "$runner"
oss_provider = "$runner"
approval_policy = "on-request"
sandbox_mode = "workspace-write"
web_search = "disabled"

[sandbox_workspace_write]
network_access = false
EOF
  exit 0
fi

case "$runner" in claude | codex | grok | gemini) ;; *) usage ;; esac
case "$operation" in
  hooks)
    [[ "$runner" == gemini ]] || usage
    command -v jq >/dev/null 2>&1 || {
      echo 'runner: jq is required' >&2
      exit 2
    }
    # jq @sh preserves literal paths, including spaces and apostrophes.
    jq -n --arg gate "$SCRIPT_DIR/gemini-hooks/gemini-gate.sh" \
      --arg notice "$SCRIPT_DIR/gemini-hooks/environment-notice.sh" '{hooks:{
        BeforeTool:[{matcher:"^run_shell_command$",hooks:[{name:"agent-harness-command-gate",
          type:"command",command:(["bash",$gate] | @sh),timeout:10000}]}],
        SessionStart:[{hooks:[{name:"agent-harness-environment-notice",
          type:"command",command:(["bash",$notice] | @sh),timeout:10000}]}]
      }}'
    ;;
  render)
    exec "$SCRIPT_DIR/build-adapters.sh" --render "$runner"
    ;;
  describe)
    command -v jq >/dev/null 2>&1 || {
      echo 'runner: jq is required' >&2
      exit 2
    }
    protected=behavioral outward=behavioral preflight=manual managed=false
    instruction=AGENTS.md runner_limit=
    case "$runner" in
      grok)
        runner_limit=" Grok's Claude compatibility reads ~/.claude whatever CLAUDE_CONFIG_DIR names, so in a tree routed to another Claude account it discovers the default account's entry instruction file, hooks, skills, agents and permission rules (observed on Grok 1.0.122, #692)."
        ;;
      claude)
        instruction=CLAUDE.md managed=true
        protected=policy-hook outward=policy-hook preflight=session-hook
        ;;
      codex)
        managed=true protected=trusted-hook preflight=trusted-session-hook
        ;;
      gemini)
        instruction=GEMINI.md
        protected=manual-hook-unverified preflight=manual-session-hook-unverified
        ;;
    esac
    jq -n --arg runner "$runner" --arg instruction "$instruction" \
      --arg protected "$protected" --arg outward "$outward" --arg preflight "$preflight" \
      --arg runner_limit "$runner_limit" --argjson managed "$managed" '{
        schemaVersion: 1, runner: $runner, instructionFile: $instruction,
        managedInstall: $managed, runtimeVerified: false,
        inference: "configured separately by the runner and private work context",
        controls: {protectedPush: $protected, outwardWrites: $outward, preflight: $preflight},
        limits: ("Implementation coverage only. Hook trust, active policy, sandbox, credentials, connector permissions and model capability require live verification." + $runner_limit)
      }'
    ;;
  *) usage ;;
esac
