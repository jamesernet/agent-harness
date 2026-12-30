#!/usr/bin/env bash
# agent-harness models: tiers for models outside Claude and Codex (#751).
#
# The subagent-model rule ranks Claude and Codex models in public. Any other
# model (Grok, Gemini, a local model) has a tier only where this machine's
# owner declares one, in a private TOML file named by the machine-local Git key
# llmctx.modelTiers. The file names models and tiers, never endpoints.
#
#   check <model> [--session <model>] [--repo <dir>]
#       The verdict for launching <model>: run, ask or refuse, then the
#       declaration and one reason per line. It applies the repository's
#       work-context data rule, and with --session the tier rule too.
#       Exit 0 with a verdict; exit 2 on a usage error.
#   list
#       Each declared model as name, family, hosting and tier, tab-separated.
#   pairing
#       The Claude and Codex tier pairing this command applies, which a test
#       holds to rules/subagent-models.md.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/context-policy.sh
source "$SCRIPT_DIR/lib/context-policy.sh"

usage() {
  cat <<'EOF'
usage: agent-harness models check <model> [--session <model>] [--repo <dir>]
       agent-harness models list
       agent-harness models pairing

check   the verdict for launching a model outside Claude and Codex: run, ask
        or refuse. It reads the tier this machine declares for the model, in
        the TOML file the Git key llmctx.modelTiers names, and the data rule
        of the repository's work context (llmctx.contextProfile). With
        --session, a declared model in a lower tier than the session's runs
        without asking.
list    the declared models: name, family, hosting, tier.
pairing the Claude and Codex tiers, as the subagent-model rule pairs them.
EOF
}

usage_error() {
  echo "agent-harness models: $*" >&2
  usage >&2
  exit 2
}

TIERS="fable opus sonnet haiku" # largest first

# The rule's Claude-Codex pairing as ranked_tier applies it, so that
# tests/models-test.sh, which compares it with the rule, tests the tiers used.
pairing() {
  local codex
  for codex in gpt-6.3 gpt-6.2 gpt-6.1 gpt-6-luna; do
    echo "$(ranked_tier "$codex") $codex"
  done
}

# The tier of a model the subagent-model rule ranks, or nothing. Codex
# versions newer than the rule names have no tier here, so the caller asks.
ranked_tier() {
  local model
  model="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$model" in
    fable | fable\[* | claude-fable*) echo fable ;;
    opus | opus\[* | claude-opus*) echo opus ;;
    sonnet | sonnet\[* | claude-sonnet*) echo sonnet ;;
    haiku | haiku\[* | claude-haiku*) echo haiku ;;
    gpt-6.3 | gpt-6.3-*) echo fable ;;
    gpt-6.2 | gpt-6.2-*) echo opus ;;
    gpt-6.1 | gpt-6.1-*) echo sonnet ;;
    gpt-6 | gpt-6-* | gpt-[0-5] | gpt-[0-5][.-]*) echo haiku ;;
  esac
}

# Is this a Claude or Codex model the rule ranks, known tier or not?
is_ranked_family() {
  local model
  model="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  [[ -n "$(ranked_tier "$model")" || "$model" == claude-* || "$model" =~ ^gpt-[0-9] ]]
}

tier_rank() {
  local i=0 t
  for t in $TIERS; do
    [[ "$t" != "$1" ]] || {
      echo "$i"
      return
    }
    i=$((i + 1))
  done
}

# Reads the declaration file into DECLARATIONS (one tab-separated line per
# model), or sets DECLARATIONS_ERROR. Unset key: no declarations.
DECLARATIONS=""
DECLARATIONS_ERROR=""
load_declarations() {
  local root="$1" file variable
  file="$(
    while IFS= read -r variable; do unset "$variable"; done < <(git rev-parse --local-env-vars)
    git -C "$root" config --path --get llmctx.modelTiers 2>/dev/null
  )" || {
    # Exit 1 is an unset key; any other failure is a config git cannot read.
    [[ $? -eq 1 ]] || DECLARATIONS_ERROR="cannot read llmctx.modelTiers: git config failed"
    return 0
  }
  if [[ "$file" != /* || ! -f "$file" ]]; then
    DECLARATIONS_ERROR="llmctx.modelTiers must name an existing absolute TOML path"
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    DECLARATIONS_ERROR="reading the file llmctx.modelTiers names requires Python 3.11 or newer"
    return 0
  fi
  if ! DECLARATIONS="$(
    python3 - "$file" 2>/dev/null <<'PYTHON'
import re
import sys

try:
    import tomllib
except ImportError:
    sys.exit(1)

TIERS = ("fable", "opus", "sonnet", "haiku")
IDENT = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:/@-]*")
RANKED = re.compile(r"(?i)(fable|opus|sonnet|haiku)(\[.*)?|claude-.*|gpt-[0-9].*")


def load(path):
    with open(path, "rb") as stream:
        data = tomllib.load(stream)
    if set(data) - {"model"}:
        raise ValueError("only [[model]] tables are allowed")
    models = data.get("model", [])
    if not isinstance(models, list):
        raise ValueError("model must be an array of tables")
    seen = set()
    rows = []
    for entry in models:
        if not isinstance(entry, dict) or set(entry) != {"family", "name", "hosting", "tier"}:
            raise ValueError("each model has exactly family, name, hosting and tier")
        family, name = entry["family"], entry["name"]
        for value in (family, name):
            if not isinstance(value, str) or IDENT.fullmatch(value) is None:
                raise ValueError("family and name must be plain identifiers")
        if family.lower() in ("claude", "codex") or RANKED.fullmatch(name):
            raise ValueError("Claude and Codex models are ranked by the rule")
        if entry["hosting"] not in ("hosted", "local") or entry["tier"] not in TIERS:
            raise ValueError("hosting is hosted or local; tier is a Claude tier")
        if name in seen:
            raise ValueError("a model is declared once")
        seen.add(name)
        rows.append("\t".join((name, family, entry["hosting"], entry["tier"])))
    return rows


try:
    print("\n".join(load(sys.argv[1])))
except (OSError, ValueError, TypeError, IndexError):
    # A parser error can quote the file. Never echo private contents.
    sys.exit(1)
PYTHON
  )"; then
    DECLARATIONS=""
    DECLARATIONS_ERROR="the file llmctx.modelTiers names is unreadable or invalid: it needs Python 3.11 or newer, and [[model]] tables of family, name, hosting (hosted or local) and tier (fable, opus, sonnet or haiku), with no other key"
  fi
}

verdict=run
reasons=()
raise() { # <ask|refuse> <reason>
  case "$1:$verdict" in
    refuse:*) verdict=refuse ;;
    ask:run) verdict=ask ;;
  esac
  reasons+=("$2")
}
note() { reasons+=("$1"); }

cmd_check() {
  local model="" session="" root="." name family hosting tier
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --session)
        [[ $# -ge 2 && -n "$2" ]] || usage_error "--session needs the session's model"
        session="$2"
        shift 2
        ;;
      --repo)
        [[ $# -ge 2 && -n "$2" ]] || usage_error "--repo needs a directory"
        root="$2"
        shift 2
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      -*) usage_error "unknown option '$1'" ;;
      *)
        [[ -z "$model" ]] || usage_error "one model at a time"
        model="$1"
        shift
        ;;
    esac
  done
  [[ -n "$model" ]] || usage_error "name the model to check"
  [[ -d "$root" ]] || usage_error "--repo needs a directory: $root"
  is_ranked_family "$model" &&
    usage_error "'$model' is a Claude or Codex model, ranked by the subagent-model rule; this command is for other models"

  load_declarations "$root"
  family="" hosting="" tier=""
  if [[ -n "$DECLARATIONS_ERROR" ]]; then
    raise refuse "$DECLARATIONS_ERROR"
  else
    while IFS=$'\t' read -r name family hosting tier; do
      [[ "$name" == "$model" ]] && break
      family="" hosting="" tier=""
    done <<<"$DECLARATIONS"
  fi

  # The data rule (#741 decision 4).
  llmctx_context_policy_load "$root"
  case "$LLMCTX_CONTEXT_POLICY_STATE" in
    absent) note "no work context: the data rule does not apply" ;;
    invalid) raise refuse "the work context llmctx.contextProfile names cannot be read: $LLMCTX_CONTEXT_POLICY_ERROR" ;;
    loaded)
      if [[ "$hosting" == local ]]; then
        note "declared local, so it may run where code egress is off, but only through an endpoint on this machine that fails closed"
      elif [[ "$LLMCTX_CONTEXT_POLICY_JSON" == *'"allowCodeEgress": true'* ]]; then
        note "the work context allows code egress"
      elif [[ "$LLMCTX_CONTEXT_POLICY_JSON" == *'"allowCodeEgress": false'* ]]; then
        if [[ "$hosting" == hosted ]]; then
          raise refuse "the work context turns code egress off, and $model is hosted"
        else
          raise refuse "the work context turns code egress off, and $model is not declared local on this machine"
        fi
      else
        raise ask "the work context does not say whether code may leave this machine ([ai] allow_code_egress)"
      fi
      ;;
  esac

  # The tier rule (#741 decision 3).
  local session_tier=""
  if [[ -z "$session" ]]; then
    note "tier not compared: no --session given"
  elif [[ -z "$tier" ]]; then
    raise ask "no tier is declared for $model on this machine"
  else
    session_tier="$(ranked_tier "$session")"
    if [[ -z "$session_tier" ]]; then
      raise ask "cannot tell the tier of the session model $session"
    elif [[ "$(tier_rank "$tier")" -gt "$(tier_rank "$session_tier")" ]]; then
      note "declared tier $tier is below the session's $session_tier"
    else
      raise ask "declared tier $tier is not below the session's $session_tier"
    fi
  fi

  echo "verdict: $verdict"
  if [[ -n "$tier" ]]; then
    echo "model: $model (declared: $family, $hosting, tier $tier)"
  else
    echo "model: $model (not declared)"
  fi
  local reason
  for reason in ${reasons[@]+"${reasons[@]}"}; do
    echo "reason: $reason"
  done
}

cmd_list() {
  [[ $# -eq 0 ]] || usage_error "list takes no arguments"
  load_declarations .
  if [[ -n "$DECLARATIONS_ERROR" ]]; then
    echo "agent-harness models: $DECLARATIONS_ERROR" >&2
    exit 1
  fi
  [[ -z "$DECLARATIONS" ]] || printf '%s\n' "$DECLARATIONS"
}

case "${1:-}" in
  check)
    shift
    cmd_check "$@"
    ;;
  list)
    shift
    cmd_list "$@"
    ;;
  pairing) pairing ;;
  -h | --help | help) usage ;;
  *) usage_error "unknown command '${1:-}'" ;;
esac
