#!/usr/bin/env bash
set -euo pipefail

# Generates local per-tool adapters from the canonical context files in this
# repo. Edit the source here, then run this script. Never edit generated output.
#
#   bin/build-adapters.sh                    regenerate local adapters
#   bin/build-adapters.sh --check            report drift and exit non-zero
#   bin/build-adapters.sh --account <name>   restrict to one Claude account
#   bin/build-adapters.sh --render <runner>  print instructions without installing
#
# Adapters (from rules/):
#   <account>/CLAUDE.md   Claude Code — supports @import, so it references the files.
#   ~/.codex/AGENTS.md    Codex — no @import, so the files are concatenated inline.
#   stdout GEMINI.md     Gemini CLI — render-only, no managed installation.
#
# Deliverable standards (from standards/) are linked by path from both
# adapters and never imported or concatenated: an agent reads one when it is
# about to make that kind of deliverable, not in every session.
#
# Claude output is built into EVERY registered account (bin/lib/accounts.sh),
# not just ~/.claude, because the alternative is what actually happened: a
# second account was created, the installer kept writing only to the first, and
# nothing reported a problem. Codex has no account concept, so its adapter is
# built once.
#
# Each Codex home gets the command gate and shared startup notice, plus their
# libraries under <home>/hooks/ and managed entries in <home>/hooks.json,
# merged the way the Claude settings are.
#
# Each account gets its OWN hooks/ rather than referencing the default
# account's. A cross-account path works until that directory is reset or moved,
# and then leaves a silently unwired safety hook — which is indistinguishable
# from a working one until the day it should have fired.
#
# Public website copies are a separate concern. Use
# bin/publish-sync.sh so installing agent configuration never creates
# or edits unrelated repository paths.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
RULES_DIR="$SRC/rules"
STANDARDS_DIR="$SRC/standards"
# The command rules and skills tell an agent to run. They are read in every
# repository, where neither `bin/agent-harness` nor a bare `agent-harness`
# resolves, so the adapter names it by absolute path and they refer to that.
HARNESS_COMMAND="$SRC/bin/agent-harness"
# shellcheck source=bin/lib/accounts.sh
source "$SCRIPT_DIR/lib/accounts.sh"

check_only=0
account=""
account_given=0
render_only=""
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --check)
      check_only=1
      shift
      ;;
    --account)
      account_given=1
      account="${2:-}"
      shift 2
      ;;
    --account=*)
      account_given=1
      account="${1#--account=}"
      shift
      ;;
    --render)
      [[ "$#" -ge 2 ]] || {
        echo 'error: --render needs claude, codex, grok or gemini' >&2
        exit 2
      }
      case "$2" in claude | codex | grok | gemini) ;; *)
        echo 'error: unknown render target' >&2
        exit 2
        ;;
      esac
      render_only="$2"
      shift 2
      ;;
    *)
      echo "usage: build-adapters.sh [--check] [--account <name>] | --render <claude|codex|grok|gemini>" >&2
      exit 2
      ;;
  esac
done
if [[ -n "$render_only" ]]; then
  case "$render_only" in claude | codex | grok | gemini) ;; *)
    echo 'error: unknown render target' >&2
    exit 2
    ;;
  esac
  [[ "$check_only" -eq 0 && "$account_given" -eq 0 ]] || {
    echo 'error: --render cannot be combined with --check or --account' >&2
    exit 2
  }
fi

# rules/ files loaded into every agent session, in order. Other rules are
# linked by the render_* helpers with their task-specific reading triggers.
# tests/rule-delivery-test.sh fails on a rule that is neither.
SHARED=(
  behavioral-guidelines.md
  communication-style.md
  handoff-and-briefs.md
)

# standards/ files an agent reads on demand: file|link text|what it is about to do.
# No field may contain "|". Keep at least one entry: "${STANDARDS[@]}" on an
# empty array is an unbound variable under `set -u` in bash 3.2.
STANDARDS=(
  "visualization.md|visualization standard|producing a chart, a diagram or other visual documentation"
  "findings-and-evidence.md|findings and evidence standard|recording a finding or a severity, or labelling the evidence for a claim, in a review, an audit or a report"
  "written-deliverables.md|written deliverables standard|writing a report, an audit, a review, a proposal or another document someone else will read"
  "accessibility.md|accessibility standard|building a user interface, a web page or other output a person uses or reads"
  "security.md|security standard|changing code, configuration, CI or dependencies that cross a trust boundary or handle secrets or personal data, or making a page or message that asks a person to consent, pay or cancel, or that speaks for an organization"
)

# Per-account destinations. Empty until use_account() points them at one config
# directory; the run walks the registry and re-points them for each.
CLAUDE_MD=""
CLAUDE_SETTINGS_DEST=""
CLAUDE_HOOKS_DEST=""
CLAUDE_CONFIG_PREFIX=""
CLAUDE_CONFIG_DISPLAY=""
CODEX_MD=""
CODEX_DIR=""
CODEX_HOOKS_DEST=""
CODEX_HOOKS_JSON=""

# Versioned Claude Code settings (portable safety hooks). Source of truth for the
# keys it DECLARES; ~/.claude/settings.json is merged from it, not overwritten.
#
# The distinction matters. This file previously ended in `cp src dest`, which
# destroyed every local key the repo did not declare — `theme`, `statusLine`,
# anything Claude Code writes about its own UI. Those are machine-local
# preferences (a dark theme is right in an office and wrong in a bright hotel
# room), so versioning them is wrong, but silently deleting them on every
# rebuild is worse.
#
# So: repo values win for keys the repo declares; every other local key is left
# alone, and --check only compares the declared ones. The invariant is unchanged
# — this repo is still the single source of truth for what it manages — it just
# no longer claims ownership of things it never had an opinion about.
CLAUDE_SETTINGS_SRC="$SRC/claude/settings.json"

# PreToolUse hook scripts. Real scripts on disk, referenced by path from
# settings.json, rather than shell escaped into JSON: the previous inline form
# was unreadable, untestable, and invisible to both lint-skills.sh and the
# linter itself.
CLAUDE_HOOKS_SRC="$SRC/bin/claude-hooks"

# Libraries an installed hook may source. An installed hook cannot reach
# bin/lib, so whatever it needs has to be copied next to it — and this used to
# be one hardcoded path, which is why two hooks kept private copies of the same
# command parsing instead of sharing a library. A hook is installed by listing
# bin/claude-hooks (below); a library is now installed by naming it here.
#
#   bin/lib/<name>.sh  ->  <account>/hooks/llmctx-<name>.sh
HOOK_LIBS=(policy target routes context-policy context-session session-name)
hook_lib_src() { printf '%s\n' "$SRC/bin/lib/$1.sh"; }
hook_lib_dest() { printf '%s\n' "$CLAUDE_HOOKS_DEST/llmctx-$1.sh"; }

# The Codex command gate reuses the irreversible gate; its startup notice
# reuses the canonical environment notice. Install their libraries beside them.
# Hook registrations live in <home>/hooks.json.
CODEX_HOOKS_SRC="$SRC/bin/codex-hooks"
CODEX_HOOK_SCRIPTS=("$CODEX_HOOKS_SRC/codex-gate.sh" "$CLAUDE_HOOKS_SRC/irreversible-gate.sh" "$CLAUDE_HOOKS_SRC/environment-notice.sh")
CODEX_HOOK_LIBS=(policy target context-policy context-session)
codex_hook_lib_dest() { printf '%s\n' "$CODEX_HOOKS_DEST/llmctx-$1.sh"; }

# Explicit markers permit future content updates; exact hashes recognize the
# unmarked canonical files shipped at c60be1c and 83a680a/08e101b. A name or
# registration alone never authorizes replacing a file. Symlinks are unowned.
codex_hook_owned() { # <destination> <canonical source>
  local dest="$1" source="$2" legacy hash
  [[ -f "$dest" && ! -L "$dest" ]] || return 1
  grep -qxF "# llmctx-hook: $(basename "$source") from jamesernet/agent-harness" "$dest" && return 0
  cmp -s "$dest" "$source" && return 0
  case "$(basename "$source")" in
    codex-gate.sh) legacy="16b0cb8ac95ac766c993ae3614e9b041cd85529eb3a8399f236341a33fe3698c 98ca36751eec4dbd132ad588a5d8bb7e10eaa187a66a9aa658b53473f6702bd3" ;;
    irreversible-gate.sh) legacy="5c5047bd9ac252bc9d3910ddd1abdbfc195fcc51acbe6b082ef607b2d206550a 7f00ff4486ad0b3cf68d36cbf1219cd85dc8fe8c66f255ca927d92af7213dbe8" ;;
    environment-notice.sh) legacy="6081f08f144a9f562e6776477e35239634bd4502b5725c91766e4f09b13c035e" ;;
    policy.sh) legacy="d8becb701dbfad3da0abd378972216e1eba314dbaaaa24fa6607da2013d6c826" ;;
    target.sh) legacy="07fb16ee88f8f832e7ad3ab549fab5bbc55dd4c6340d433da3979bf733f472a3 557e95bd0008ca53ad7af92ceabc1e4c4fe0cad6dd0879f0c98e1f87a2c492f9" ;;
    context-policy.sh) legacy="a0189f4f1e043a3b24495ab30e6a1c113f15721d4b0ebcc0e36a629f80e9264b" ;;
    context-session.sh) legacy="5ceffb99fd24bf1f6c39659295a3167f41f0d1fc5c118b8f913d78b7c3533d7e" ;;
    *) return 1 ;;
  esac
  if command -v shasum >/dev/null 2>&1; then
    hash="$(shasum -a 256 "$dest")"
  else
    hash="$(sha256sum "$dest")"
  fi
  hash="${hash%% *}"
  [[ " $legacy " == *" $hash "* ]]
}

# Only a configured source home plus a proven local managed copy authorizes
# repointing an old registration. The source home need not still exist.
codex_hook_aliases() {
  local event name source dest account_name account_dir
  for event in PreToolUse SessionStart; do
    name=codex-gate.sh
    source="$CODEX_HOOKS_SRC/$name"
    if [[ "$event" == SessionStart ]]; then
      name=environment-notice.sh
      source="$CLAUDE_HOOKS_SRC/$name"
    fi
    dest="$CODEX_HOOKS_DEST/$name"
    jq -nc --arg e "$event" --arg p "$dest" '{event:$e, path:$p}'
    if codex_hook_owned "$dest" "$source"; then
      while IFS=$'\t' read -r account_name account_dir; do
        [[ -n "$account_name" ]] || continue
        jq -nc --arg e "$event" --arg p "$account_dir/hooks/$name" '{event:$e,path:$p}'
      done <<<"$codex_accounts"
    fi
  done | jq -sc 'group_by(.event) | map({key:.[0].event,value:([.[].path | ., @sh] | unique)}) | from_entries'
}

codex_hook_files_safe() {
  local source dest
  for source in "${CODEX_HOOK_SCRIPTS[@]}"; do
    dest="$CODEX_HOOKS_DEST/$(basename "$source")"
    if [[ -e "$dest" || -L "$dest" ]]; then
      codex_hook_owned "$dest" "$source" || {
        echo "unowned Codex hook destination: $dest" >&2
        return 1
      }
    fi
  done
  for source in "${CODEX_HOOK_LIBS[@]}"; do
    dest="$(codex_hook_lib_dest "$source")"
    if [[ -e "$dest" || -L "$dest" ]]; then
      codex_hook_owned "$dest" "$(hook_lib_src "$source")" || {
        echo "unowned Codex hook library destination: $dest" >&2
        return 1
      }
    fi
  done
}

# Hook file names this repository used to ship; the file says why they are
# listed. RETIRED_HOOKS holds the `old|new` lines that apply to the account
# use_account() last pointed at.
RETIRED_HOOKS_FILE="$CLAUDE_HOOKS_SRC/retired.conf"
RETIRED_HOOKS=""

# The old names, as the JSON array the settings filters take.
retired_json() {
  if [[ -z "$RETIRED_HOOKS" ]]; then
    echo '[]'
    return
  fi
  cut -d'|' -f1 <<<"$RETIRED_HOOKS" | jq -R . | jq -sc .
}

# Point every per-account destination at one config directory.
use_account() {
  local dir="$1"
  # The account NAME, for the identifying line render_claude emits. Optional so a
  # caller holding only a directory still works; the line is then omitted rather
  # than printed with an empty name.
  CLAUDE_ACCOUNT_NAME="${2:-}"
  CLAUDE_MD="$dir/CLAUDE.md"
  CLAUDE_SETTINGS_DEST="$dir/settings.json"
  CLAUDE_HOOKS_DEST="$dir/hooks"
  CLAUDE_CONFIG_PREFIX="$(llmctx_account_home_path "$dir")"
  RETIRED_HOOKS="$(llmctx_retired_hooks "$RETIRED_HOOKS_FILE" "$CLAUDE_ACCOUNT_NAME")"
  # A LITERAL tilde: this one is prose inside the generated CLAUDE.md, read by a
  # human, not a path this script ever opens.
  # shellcheck disable=SC2088
  case "$dir" in
    "$HOME"/*) CLAUDE_CONFIG_DISPLAY="~/${dir#"$HOME"/}" ;;
    *) CLAUDE_CONFIG_DISPLAY="$dir" ;;
  esac
}

use_codex_account() {
  local dir="$1"
  CODEX_DIR="$dir"
  CODEX_MD="$dir/AGENTS.md"
  CODEX_HOOKS_DEST="$dir/hooks"
  CODEX_HOOKS_JSON="$dir/hooks.json"
}

# jq's `*` is recursive for OBJECTS only. For every other type — arrays
# included — the right operand simply replaces the left. `hooks.PreToolUse` is
# an array, so `local * repo` silently discarded every locally-added hook entry
# and left only the one this repo declares.
#
# That is not theoretical. A machine-local account guard sat second in that
# array; the next `install.sh` would have deleted it, and `doctor` was already
# recommending exactly that command to clear the drift the extra entry caused.
# An unwired safety hook fails silently and looks identical to a working one.
#
# So hook arrays are merged by UNION on the hook SCRIPT NAME: this repo's
# entries are authoritative and come first, and any local entry naming a script
# this repo does not ship survives untouched. Same invariant as the top-level
# keys — the repo owns what it declares and nothing else — applied one level
# deeper.
#
# On the script NAME rather than the full path, because an account created by
# copying another carries the original's hook paths. Those entries are this
# repo's own, just pointing at the wrong account, and matching on the full path
# would leave the stale one in place beside the corrected one — the same guard
# wired twice. Matching on the basename re-points it instead.
#
# Not on the MATCHER, because two entries legitimately share one: that is how
# you attach two independent guards to the same tools.
#
# A RETIRED name ($retired, from retired.conf) is the one exception to "a script
# this repo does not ship survives": it is our own previous name, and kept by
# that rule it would run beside its successor in every account. Only the hook
# object naming it is removed, and its group goes only if that leaves it empty,
# because a foreign hook can share the group and is not ours to delete.
#
# A command is read for its script name only when it is a string. The array form
# used to reach split() and abort the whole merge, leaving that account's
# settings as they were with nothing said.
HOOK_MERGE_JQ='
def cmd_name: (.command // empty) | if type == "string" then split("/") | last else empty end;
def entry_cmds: [.hooks[]? | cmd_name];
def without_retired:
  if (entry_cmds | any(IN($retired[]))) then
    .hooks = [.hooks[]? | select(([cmd_name] | any(IN($retired[]))) | not)]
    | select((.hooks | length) > 0)
  else . end;
. as $local
| ($local * $repo)
| if ($repo | has("hooks")) then
    .hooks = (
      reduce ($repo.hooks | keys_unsorted[]) as $e (($local.hooks // {});
        ([$repo.hooks[$e][]? | entry_cmds[]] | unique) as $rc
        | .[$e] = (($repo.hooks[$e] // [])
                   + [($local.hooks[$e][]?)
                      | select((entry_cmds | any(IN($rc[]))) | not)
                      | without_retired]))
    )
  else . end
'

# The mirror image, for --check: the part of the live file this repo manages, so
# a local `theme` or a foreign hook entry never reports as drift. An entry naming
# a retired hook counts as managed here, which is what makes one that is still
# registered show up as drift instead of passing as somebody else's.
HOOK_SUBSET_JQ='
def cmd_name: (.command // empty) | if type == "string" then split("/") | last else empty end;
def entry_cmds: [.hooks[]? | cmd_name];
. as $local
| ($repo | keys) as $rk
| ($local | with_entries(select(.key as $k | $rk | index($k))))
| if ($repo | has("hooks")) then
    .hooks = (
      reduce ($repo.hooks | keys_unsorted[]) as $e ({};
        ([$repo.hooks[$e][]? | entry_cmds[]] | unique) as $rc
        | .[$e] = [($local.hooks[$e][]?) | select(entry_cmds | any(IN($rc[]), IN($retired[])))])
    )
  else . end
'

# Whether any hook command in a settings file still names the script $2, under
# any event and as any word of the command: what doctor's own reader sees. The
# merge only rewrites events this repository ships and reads a command's last
# path segment as its name, so an owner's registration under another event, or
# with an argument, survives it. A shim must outlive such a registration, or the
# entry is left naming a file that is gone. Unreadable settings count as naming
# it, so the shim stays. grep reads all of its input: stopping at the first match
# would end the pipeline early, and under pipefail that reads as "not named".
settings_names_hook() { # <settings.json> <script name>
  local commands
  commands="$(jq -r '[(.hooks // {}) | .[]? | .[]? | (.hooks // [])[]? | .command]
    | map(if type == "array" then .[] else . end)
    | .[] | select(type == "string")' "$1" 2>/dev/null)" || return 0
  # Each word loses surrounding quotes and shell punctuation (`'…;'`, `(…)`,
  # `…&&`) before its last path segment is compared.
  printf '%s\n' "$commands" | tr -s '[:space:]' '\n' |
    sed -e "s/^[\"'(]*//" -e "s/[\"';&|)]*\$//" -e 's#.*/##' | grep -xF -- "$2" >/dev/null
}

# claude/settings.json names its hook scripts through a {{CLAUDE_CONFIG_DIR}}
# placeholder, resolved per account here. A literal $HOME/.claude would point
# every account's settings at the DEFAULT account's hooks, which is a dependency
# nobody would notice until the day it broke.
render_settings_src() {
  jq --arg prefix "$CLAUDE_CONFIG_PREFIX" \
    'walk(if type == "string" then gsub("\\{\\{CLAUDE_CONFIG_DIR\\}\\}"; $prefix) else . end)' \
    "$CLAUDE_SETTINGS_SRC"
}

# The merged settings that SHOULD be on disk: local file as the base, repo
# values layered on top, hook arrays unioned rather than replaced.
render_settings() {
  local current="{}"
  [[ -f "$CLAUDE_SETTINGS_DEST" ]] && current="$(cat "$CLAUDE_SETTINGS_DEST")"
  printf '%s' "$current" |
    jq --argjson repo "$(render_settings_src)" --argjson retired "$(retired_json)" "$HOOK_MERGE_JQ"
}

# The subset of the live file that this repo actually manages — used by --check
# so a local `theme` never reports as drift.
managed_subset() {
  [[ -f "$CLAUDE_SETTINGS_DEST" ]] || {
    echo '{}'
    return
  }
  jq --argjson repo "$(render_settings_src)" --argjson retired "$(retired_json)" "$HOOK_SUBSET_JQ" \
    "$CLAUDE_SETTINGS_DEST"
}
# The Codex hooks.json entries this repository manages. Codex trusts a user hook
# against a hash of its entry, not of the script, so the entry is kept stable:
# a change to it here makes every Codex home ask for the hook to be trusted
# again, and a change to the script does not. No onFailure: Codex's default
# lets a command run when the hook itself fails, which is how the Claude Code
# gates fail too (codex-gate.sh says why).
render_codex_hooks_src() {
  jq -n --arg c "$CODEX_HOOKS_DEST/codex-gate.sh" --arg e "$CODEX_HOOKS_DEST/environment-notice.sh" \
    'def shell_path: if test("^[A-Za-z0-9_./:-]+$") then . else @sh end;
    {hooks: {
      PreToolUse: [{matcher: "Bash", hooks: [{type: "command", command: ($c | shell_path), timeout: 30}]}],
      SessionStart: [{hooks: [{type: "command", command: ($e | shell_path), timeout: 10}]}]
    }}'
}

# Match the installed command exactly (including the old unquoted spelling).
# A basename cannot establish ownership of an owner's startup hook. Preserve
# group metadata and every handler position; duplicate registrations are
# ambiguous, so refuse them rather than shifting an owner's trust identities.
CODEX_HOOK_MERGE_JQ='
def owned($e; $h):
  ($h.type == "command") and
  ($h.command | IN($paths[$e][]));
def suspicious($e; $h):
  ($repo.hooks[$e][0].hooks[0].command | split("/") | last | rtrimstr(([39]|implode))) as $name
  | ($h.command // "") as $c
  | ($c | type == "string") and
    any(["", ([39]|implode), ([34]|implode)][]; . as $q | $c | endswith("/hooks/" + $name + $q));
reduce ($repo.hooks | keys_unsorted[]) as $e (. ;
  ([.hooks[$e][]? | .hooks[]? | select(owned($e; .))] | length) as $n
  | if any(.hooks[$e][]?.hooks[]?; suspicious($e; .) and (owned($e; .) | not))
      then error("unproven copied hook registration for " + $e)
    elif any(.hooks[$e][]?; any(.hooks[]?; owned($e; .)) and
        ((.matcher // null) != ($repo.hooks[$e][0].matcher // null)))
      then error("managed hook has an unexpected matcher for " + $e)
    elif $n > 1 then error("ambiguous managed hook registrations for " + $e)
    elif $n == 0 then .hooks[$e] = ((.hooks[$e] // []) + $repo.hooks[$e])
    else .hooks[$e] |= map(.hooks |= map(
      if owned($e; .) then $repo.hooks[$e][0].hooks[0] else . end))
    end)
'

# The hooks.json that SHOULD be on disk: the owner's file as the base, the
# managed entry merged in place. Fails on a file that does not parse rather
# than writing over it.
render_codex_hooks() {
  local current="{}"
  [[ -s "$CODEX_HOOKS_JSON" ]] && current="$(cat "$CODEX_HOOKS_JSON")"
  printf '%s' "$current" | jq --argjson repo "$(render_codex_hooks_src)" \
    --argjson paths "$(codex_hook_aliases)" \
    "$CODEX_HOOK_MERGE_JQ"
}

# Compare the complete merge result with the current file: this uses the same
# ownership rules as installation, while ignoring unrelated owner settings.
codex_hooks_in_sync() {
  [[ -s "$CODEX_HOOKS_JSON" ]] || return 1
  diff <(jq -S . "$CODEX_HOOKS_JSON") <(render_codex_hooks | jq -S .) >/dev/null 2>&1
}

# Codex drops every hook in a hooks.json it cannot parse (openai/codex#64486),
# the owner's included. Rewriting such a file from nothing would remove theirs
# for good, so an install stops before writing anything and says which file.
# Missing files are new installs. Existing files must contain exactly one
# configuration object: jq otherwise accepts empty or multi-document streams.
codex_hooks_parse() {
  [[ ! -e "$CODEX_HOOKS_JSON" && ! -L "$CODEX_HOOKS_JSON" ]] ||
    jq -es 'length == 1 and (.[0] | type == "object")' "$CODEX_HOOKS_JSON" >/dev/null 2>&1
}

GEN_NOTE="GENERATED by jamesernet/agent-harness/bin/build-adapters.sh — edit the source files in agent-harness, not here."

die() {
  echo "error: $*" >&2
  exit 1
}

preflight_git_workflow() {
  local reference="$RULES_DIR/git-workflow.md"
  [[ -f "$reference" ]] || die "missing Git workflow reference: $reference"
  [[ -s "$reference" ]] || die "empty Git workflow reference: $reference"
  [[ -r "$reference" ]] || die "unreadable Git workflow reference: $reference"
}

preflight_session_messages() {
  local reference="$RULES_DIR/session-messages.md"
  [[ -f "$reference" ]] || die "missing session messages rule: $reference"
  [[ -s "$reference" ]] || die "empty session messages rule: $reference"
  [[ -r "$reference" ]] || die "unreadable session messages rule: $reference"
}

preflight_subagent_models() {
  local reference="$RULES_DIR/subagent-models.md"
  [[ -f "$reference" ]] || die "missing subagent models rule: $reference"
  [[ -s "$reference" ]] || die "empty subagent models rule: $reference"
  [[ -r "$reference" ]] || die "unreadable subagent models rule: $reference"
}

preflight_materials_flow() {
  local reference="$RULES_DIR/materials-flow.md"
  [[ -f "$reference" ]] || die "missing materials flow rule: $reference"
  [[ -s "$reference" ]] || die "empty materials flow rule: $reference"
  [[ -r "$reference" ]] || die "unreadable materials flow rule: $reference"
}

preflight_command() {
  [[ -f "$HARNESS_COMMAND" && -x "$HARNESS_COMMAND" ]] ||
    die "the agent-harness command is missing or not executable: $HARNESS_COMMAND"
}

# The adapter names each standard by path and never contains it, so a path this
# script did not see is a link to nothing that no later check would report.
preflight_standards() {
  local entry reference
  for entry in "${STANDARDS[@]}"; do
    reference="$STANDARDS_DIR/${entry%%|*}"
    [[ -f "$reference" ]] || die "missing deliverable standard: $reference (named in STANDARDS)"
    [[ -s "$reference" ]] || die "empty deliverable standard: $reference"
    [[ -r "$reference" ]] || die "unreadable deliverable standard: $reference"
  done
}

# Fail before touching anything if an input is missing or empty. Cheaper to
# catch here than to discover a half-rendered adapter later.
preflight_sources() {
  local f lib
  preflight_git_workflow
  preflight_session_messages
  preflight_subagent_models
  preflight_materials_flow
  preflight_command
  preflight_standards
  for f in "${SHARED[@]}"; do
    [[ -f "$RULES_DIR/$f" ]] || die "missing source: $RULES_DIR/$f"
    [[ -s "$RULES_DIR/$f" ]] || die "empty source: $RULES_DIR/$f"
    [[ -r "$RULES_DIR/$f" ]] || die "unreadable source: $RULES_DIR/$f"
  done
  # A library named in HOOK_LIBS but absent from bin/lib would otherwise fail
  # mid-install, after some accounts had been written, with `install: No such
  # file or directory` and no mention of HOOK_LIBS. Named here, it fails before
  # anything is written and says which library and where it was expected.
  for lib in "${HOOK_LIBS[@]}" "${CODEX_HOOK_LIBS[@]}"; do
    f="$(hook_lib_src "$lib")"
    [[ -f "$f" ]] || die "missing hook library: $f (named in HOOK_LIBS)"
    [[ -s "$f" ]] || die "empty hook library: $f"
  done
  for f in "${CODEX_HOOK_SCRIPTS[@]}"; do
    [[ -f "$f" && -s "$f" ]] || die "missing Codex hook script: $f (named in CODEX_HOOK_SCRIPTS)"
  done
}

preflight_codex_hooks() {
  local account_name account_dir
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    use_codex_account "$account_dir"
    codex_hook_files_safe || die "Codex hook ownership is unproven; nothing was written"
    codex_hooks_parse ||
      die "$CODEX_HOOKS_JSON must contain exactly one JSON configuration object; Codex drops every hook in an invalid file. Nothing was written: fix or move it, then rerun."
    render_codex_hooks >/dev/null || die "$CODEX_HOOKS_JSON has ambiguous managed hooks; nothing was written"
  done <<<"$codex_accounts"
}

# Render to a temp file, sanity-check it, then move it into place.
#
# `render_x > "$dest"` truncates $dest the moment the redirect opens — BEFORE
# the renderer runs. So a missing rules/ file, a full disk or a Ctrl-C left the
# adapter truncated, and because the missing content is simply absent rather
# than malformed, nothing downstream noticed: you would keep working against
# silently reduced global instructions. Verified: a render whose middle `cat`
# failed produced a 14-byte file containing only the header and footer, and
# still exited 0.
#
# mv within the same filesystem is atomic, so the old file survives intact if
# anything above fails. $require is a regex that must appear in the output —
# non-empty alone is too weak, since a partial render is non-empty by definition.
install_rendered() {
  local renderer="$1" dest="$2" require="$3" min_bytes="${4:-1}"
  local dest_dir tmp size quoted_tmp
  dest_dir="$(dirname "$dest")"
  mkdir -p "$dest_dir"
  # Atomic rename requires source and destination to be on the same filesystem.
  # /tmp is commonly a separate filesystem on Linux, so stage beside the target.
  tmp="$(mktemp "$dest_dir/.llmctx-adapter.XXXXXX")"
  # Expand $tmp now, not at trap time, quoted for the shell: the path carries
  # the destination's directory, which can hold an apostrophe (#723).
  printf -v quoted_tmp '%q' "$tmp"
  # shellcheck disable=SC2064
  trap "rm -f -- $quoted_tmp" RETURN

  "$renderer" >"$tmp" || die "$renderer failed; $dest left unchanged"

  # Three independent checks, because each alone has proven too weak:
  #   size>0    a truncating redirect leaves an empty file
  #   regex     a partial render is non-empty by definition
  #   min_bytes a partial render can still contain the regex, if the marker
  #             comes from a later line than the content that went missing
  size="$(wc -c <"$tmp" | tr -d ' ')"
  [[ "$size" -gt 0 ]] || die "$renderer produced an empty file; $dest left unchanged"
  grep -qE "$require" "$tmp" ||
    die "$renderer output is missing /$require/ — partial render; $dest left unchanged"
  [[ "$size" -ge "$min_bytes" ]] ||
    die "$renderer output is ${size}B, expected >=${min_bytes}B — partial render; $dest left unchanged"

  mv "$tmp" "$dest"
  echo "built: $dest"
}

# Codex inlines every shared file, so its adapter cannot legitimately be smaller
# than their combined size. Gives a concrete floor rather than a guessed one.
shared_bytes() {
  local total=0 f size
  for f in "${SHARED[@]}"; do
    size="$(wc -c <"$RULES_DIR/$f" | tr -d ' ')"
    total=$((total + size))
  done
  echo "$total"
}

render_git_workflow() {
  echo "## Git workflow"
  echo
  printf 'Before changing Git state or cleaning up worktrees, read the required [Git workflow](<%s/git-workflow.md>). If it cannot be read, stop and report the missing reference.\n\n' "$RULES_DIR"
}

render_session_messages() {
  echo "## Session messages"
  echo
  printf 'Before sending or answering a message between sessions, or when unsure what `<session>` to sign with, read the [session messages rule](<%s/session-messages.md>). If it cannot be read, stop and report the missing reference.\n\n' "$RULES_DIR"
}

render_command() {
  echo "## The agent-harness command"
  echo
  printf 'The agent-harness command on this machine is `%s`. Where a rule or skill says to run something with the agent-harness command, run it with this path, from any repository.\n\n' "$HARNESS_COMMAND"
}

render_subagent_models() {
  echo "## Subagent models"
  echo
  printf 'Whenever delegating work, read the [subagent-model rule](<%s/subagent-models.md>). If it cannot be read, do not delegate until the owner supplies it.\n\n' "$RULES_DIR"
}

render_skill_library() {
  [[ -f "$SRC/skills/README.md" && -s "$SRC/skills/README.md" && -r "$SRC/skills/README.md" ]] || return 0
  echo '## Optional skill library'
  echo
  printf 'When a task needs a procedure beyond the selected skills, consult the [skill catalogue](<%s/skills/README.md>), then read only the matching canonical skill and its required references.\n\n' "$SRC"
}

# "Say so" rather than the Git workflow's "stop": drawing a chart without the
# standard is recoverable, and the work should not halt on a missing reference.
render_standards() {
  local entry file label doing
  echo "## Deliverable standards"
  echo
  for entry in "${STANDARDS[@]}"; do
    IFS='|' read -r file label doing <<<"$entry"
    printf -- '- Before %s, read the [%s](<%s/%s>).\n' "$doing" "$label" "$STANDARDS_DIR" "$file"
  done
  echo
  printf 'If one cannot be read, say so and do not describe the work as following it.\n'
  printf 'After reading one, read the project'"'"'s differences in `docs/standards/` under the same file name, if the project has one.\n\n'
}

# Optional guidance, so the wording is the standards' "say so", not the Git
# workflow's "stop": work on a project's materials goes on without the pattern,
# it just cannot claim to follow it. The guard (a pattern and not a default, the
# project's own docs first, nothing set up unless the owner asks) used to sit in
# rules/handoff-and-briefs.md beside a path that resolved only in this repository.
render_materials_flow() {
  echo "## Materials flow"
  echo
  printf "A project that keeps approved materials (brand files, collateral, templates) can follow the [materials flow](<%s/materials-flow.md>). Before work on such materials, read the project's own docs first, then the materials flow where those docs say the project follows it or the owner asks for it. It is a pattern, not a default: set nothing up unless the owner asks. If it cannot be read, say so and do not describe the work as following it.\n\n" "$RULES_DIR"
}

render_claude() {
  echo "# CLAUDE.md — Global Defaults"
  echo
  echo "<!-- $GEN_NOTE -->"
  echo
  for f in "${SHARED[@]}"; do echo "@$RULES_DIR/$f"; done
  echo
  render_git_workflow
  render_session_messages
  render_command
  render_subagent_models
  render_skill_library
  render_standards
  render_materials_flow
  # WHICH ACCOUNT THIS IS. Claude Code loads ~/.claude/CLAUDE.md in addition to the
  # one for the active CLAUDE_CONFIG_DIR, so in a non-default account's session TWO
  # of these files sit in context at once. They come from one template and differ
  # only in the paths they name, which made the difference invisible and the hook
  # path a coin flip: an agent asked to inspect the branch guard had even odds of
  # reading, and editing, the inactive copy and reporting success.
  if [[ -n "$CLAUDE_ACCOUNT_NAME" ]]; then
    echo "This file belongs to the **\`$CLAUDE_ACCOUNT_NAME\`** Claude account (\`$CLAUDE_CONFIG_DISPLAY\`). More than one account's \`CLAUDE.md\` can be loaded in a single session, and they differ only in the paths they name. **Where two disagree, the one naming your active \`CLAUDE_CONFIG_DIR\` wins** — \`/status\` names the live account."
    echo
  fi
  echo "## Claude Code specifics"
  echo
  echo "The \"branch before you build\" rule has a global \`PreToolUse\` hook behind it (\`$CLAUDE_CONFIG_DISPLAY/hooks/branch-gate.sh\`). How hard it pushes is per-repo, via \`git config llmctx.branchPolicy\`:"
  echo
  echo "| policy | behaviour |"
  echo "|---|---|"
  echo "| \`off\` | no check |"
  echo "| \`remind\` | reminds once per session, then allows — **default** |"
  echo "| \`ask\` | confirms every edit/commit on a protected branch |"
  echo "| \`deny\` | blocks outright — default for a committed \`client\` repository profile |"
  echo
  echo "Repo-local config beats global, so the strict setting lives in the repos that warrant it. The hook is the gate; the rule in the guidelines is the intent, and it applies even where the policy is \`off\`."
  echo
  echo "The same four values govern a second key, \`git config llmctx.irreversiblePolicy\`, behind \`$CLAUDE_CONFIG_DISPLAY/hooks/irreversible-gate.sh\`. It judges the ACTION rather than the branch: force push, hard reset, history rewrite, force branch deletion, remote branch deletion, and a recursive delete reaching outside the repository. Its default is \`ask\` everywhere — \"stop and confirm\" is not a strictness dial, so unlike \`branchPolicy\` it is not derived from the repository profile, and \`remind\` is treated as \`ask\` because warning once and then allowing every destructive command after it protects nothing."
  echo
  echo "A third key, \`git config llmctx.outwardPolicy\` (default \`ask\` everywhere; \`remind\` means \`ask\`), sits behind \`$CLAUDE_CONFIG_DISPLAY/hooks/outward-gate.sh\`. Where no grant covers them it governs \`git push\`, a named set of \`gh pr\`, \`gh issue\` and \`gh api\` writes (the [repository policy reference](<$SRC/docs/repository-policy.md>) lists them in full and says which a grant cannot cover); other \`gh\` writes (\`gh release create\`) are not judged. A grant is the owner's yes for one branch, in local git config as \`branch.<branch>.llmctxGrant\`: \`push\`, \`pr:new\`, \`pr:N\`, \`issue:N\` or \`merge:N\`. Writing one asks under every policy but \`off\`; that prompt is the approval, so once asked to publish, write only the grants needed, in one command. No grant counts on a protected branch (\`llmctx.protectedBranches\`, default \`main master\`), so write none there. Run the push and each \`gh\` write as its own command: behind a heredoc or a \`git checkout\`, a covered one gets the policy even when granted."
  echo
  echo "Database drops, migrations against a non-local environment, \`git rebase\` and \`commit --amend\` are NOT checked, deliberately: none is recognisable from a command string without guessing, and a guard that is wrong on ordinary work gets switched off."
}

render_codex() {
  echo "# AGENTS.md — Global Defaults"
  echo
  echo "<!-- $GEN_NOTE Codex has no @import, so the shared files are concatenated below. -->"
  echo
  # `|| return 1` is load-bearing. install_rendered calls this as
  # `render_codex >tmp || die`, and the `||` disables errexit for the whole
  # call — so without an explicit check a failed cat (unreadable file, I/O
  # error) is swallowed, the function returns 0 from its last echo, and the
  # adapter is written MISSING that file's content. Verified: chmod 000 on one
  # rules/ file produced a complete-looking 6.6KB AGENTS.md with a whole
  # section absent, and exit status 0.
  for f in "${SHARED[@]}"; do
    cat "$RULES_DIR/$f" || return 1
    echo
    echo "---"
    echo
  done
  render_git_workflow
  render_session_messages
  render_command
  render_subagent_models
  render_skill_library
  render_standards
  render_materials_flow
  echo "## Codex specifics"
  echo
  echo "A trusted \`SessionStart\` hook, \`$CODEX_HOOKS_DEST/environment-notice.sh\`, reports environment mismatches and credential-shaped variable names without their values. It is a notice and cannot enforce isolation. Keep the explicit environment preflight when a hook is untrusted, disabled or unavailable."
  echo
  echo "Codex has one \`PreToolUse\` hook from this harness, \`$CODEX_HOOKS_DEST/codex-gate.sh\`, and runs it only once it is trusted in Codex's \`/hooks\`: Codex skips a user hook until then, and asks again when its \`hooks.json\` entry changes. This harness hook cannot request approval, so it refuses where the Claude Code gates would ask. Native Codex sandbox rules still apply; native approval prompts are available only when the approval policy permits them. It refuses a force push, a hard reset or other history rewrite, a forced branch deletion or move, a remote branch deletion, and a recursive delete reaching outside the repository, all under \`git config llmctx.irreversiblePolicy\` (\`off\` lets them through). It also refuses a \`git push\` to a protected branch (\`llmctx.protectedBranches\`, default \`main master\`), which no policy or grant lets through. When it refuses, stop and tell the person what you meant to run; do not work around it."
  echo
  echo "Outward writes are not judged by this harness hook: a push to any other branch, \`gh pr create\`, \`gh issue comment\` and the rest are not checked by this hook, so the rule to ask before publishing is prose-only here. So is the \"branch before you build\" rule; rely on remote branch protection or a repo pre-commit hook as the backstop."
}

# Grok caps each discovered rule file, so link the shared sources rather than
# risk truncating the concatenated rules. No native Grok hooks are installed.
render_grok() {
  echo '# AGENTS.md — Global Defaults'
  echo
  echo "<!-- $GEN_NOTE -->"
  echo
  echo 'Before starting work, read each of these canonical shared rules:'
  local f
  for f in "${SHARED[@]}"; do
    printf -- '- [%s](<%s/%s>)\n' "${f%.md}" "$RULES_DIR" "$f"
  done
  echo
  echo 'If a shared rule cannot be read, stop and report the missing source.'
  echo
  render_git_workflow
  render_session_messages
  render_command
  render_subagent_models
  render_skill_library
  render_standards
  render_materials_flow
  echo '## Grok specifics'
  echo
  echo 'Managed Grok hooks are not installed by this renderer. Authorization and branch rules are behavioral instructions here; verify native permissions and repository protections before relying on them. Run the named agent-harness command with `env session` before work in a bound context. A native sandbox or hook declaration alone is not proof of an active boundary.'
  echo
  echo 'Grok session messaging is not supplied by this harness. Sign public writes with `Agent: grok <work-label>` and state in the body that the label is not a verified reply address.'
}

render_gemini() {
  echo '# GEMINI.md — Global Defaults'
  echo
  echo "<!-- $GEN_NOTE -->"
  echo
  local f
  for f in "${SHARED[@]}"; do
    cat "$RULES_DIR/$f" || return 1
    echo
    echo '---'
    echo
  done
  render_git_workflow
  render_session_messages
  render_command
  render_subagent_models
  render_skill_library
  render_standards
  render_materials_flow
  echo '## Gemini CLI specifics'
  echo
  echo 'This is render-only integration: no Gemini account, instructions or settings are installed. Inspect `runner hooks gemini` with the named agent-harness command. Its BeforeTool shell gate and advisory SessionStart notice require manual wiring and native verification before relying on them. Keep explicit `env session` preflight in a bound context.'
  echo
  echo 'When wired, the shell gate translates run_shell_command into the existing command gate: covered destructive actions follow irreversiblePolicy, and pushes to protected branches are refused. It cannot request approval. Stop and explain a refusal; do not work around it. The wrapper refuses malformed inputs and detected dependency/protocol failures, but inherits silent fail-open cases and parser limits from the shared gates. Launch errors, timeouts, native permissions and hook activation still need live verification.'
  echo
  echo 'Outward-write authorization and branch-before-build remain behavioral instructions. File tools, connectors and non-shell tools are outside this gate. The SessionStart notice cannot block startup or establish credential isolation, and sees only the environment Gemini passes to it.'
  echo
  echo 'Gemini session messaging is not supplied by this harness. Sign public writes with `Agent: gemini <work-label>` and state in the body that the label is not a verified reply address.'
}

# Rendering is read-only and deliberately bypasses account registry resolution
# and installation. It is useful even when accounts need repair.
if [[ -n "$render_only" ]]; then
  preflight_sources
  case "$render_only" in
    claude)
      use_account "$HOME/.claude"
      render_claude
      ;;
    codex)
      use_codex_account "${CODEX_HOME:-$HOME/.codex}"
      render_codex
      ;;
    grok)
      grok_output="$(render_grok)" || die 'could not render Grok rules'
      # Count the final newline too. Buffer before printing so a refused rule
      # file cannot be mistaken for a usable, silently truncated adapter.
      [[ "$((${#grok_output} + 1))" -le 10000 ]] ||
        die 'Grok rules exceed the 10000-character limit; move the source checkout to a shorter path and render again'
      printf '%s\n' "$grok_output"
      ;;
    gemini)
      render_gemini
      ;;
  esac
  exit 0
fi

# A LINKED WORKTREE MUST NOT INSTALL. $SRC is this script's own parent, and the
# Claude adapter references the rules files BY PATH rather than inlining them —
# so running from a worktree writes `@import <worktree>/rules/...` into every
# registered account's CLAUDE.md. That path dies with the worktree, and a missing
# @import target is SILENT: every session afterwards loses the rules with
# no error, and nothing connects the loss to the cause. Observed 2026-09-03.
#
# Refusing rather than silently resolving to the primary checkout: someone who
# runs this from a worktree means to install THAT branch's adapters, and quietly
# installing different content is the same class of surprise one level down.
# LLMCTX_ALLOW_WORKTREE_INSTALL=1|true|yes is the deliberate override; --check is
# exempt because it writes nothing, and so is the test suite, which installs into
# a throwaway $HOME.
refuse_worktree_install() {
  local git_dir common_dir primary override

  # The two paths are resolved with git's repository-local variables CLEARED.
  # `rev-parse` honours GIT_DIR and GIT_COMMON_DIR from the environment over
  # discovery from the cwd, and git exports them to every hook it runs -- so
  # left set, both resolve to the primary, they compare equal, and this guard
  # waves through the install it exists to block. That is not hypothetical: it
  # covers any run under a hook, `git rebase -x`, or `git bisect run`.
  # tests/run.sh clears the same variables before creating repositories, for the
  # same reason; this is that idiom, scoped to one subshell.
  {
    read -r git_dir
    read -r common_dir
  } < <(
    while IFS= read -r variable; do
      unset "$variable"
    done < <(git rev-parse --local-env-vars)
    cd "$SRC" || exit 0
    git rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0
    (cd "$(git rev-parse --git-dir)" && pwd) || exit 0
    (cd "$(git rev-parse --git-common-dir)" && pwd) || exit 0
  )
  [[ -n "${git_dir:-}" && -n "${common_dir:-}" ]] || return 0
  [[ "$git_dir" != "$common_dir" ]] || return 0

  # Tested by VALUE, not emptiness. `-z` made every non-empty value opt in, so
  # LLMCTX_ALLOW_WORKTREE_INSTALL=0 enabled precisely what a reader expects it to
  # disable, and the warning read as though they had asked for it.
  override="$(printf '%s' "${LLMCTX_ALLOW_WORKTREE_INSTALL:-}" | tr '[:upper:]' '[:lower:]')"
  case "$override" in
    1 | true | yes)
      echo "warning: installing adapters from a linked worktree (LLMCTX_ALLOW_WORKTREE_INSTALL=$LLMCTX_ALLOW_WORKTREE_INSTALL)." >&2
      echo "         every account's CLAUDE.md will @import from $SRC, which dies with this worktree." >&2
      return 0
      ;;
    "" | 0 | false | no) ;;
    *)
      echo "error: LLMCTX_ALLOW_WORKTREE_INSTALL must be 1/true/yes or 0/false/no," >&2
      echo "       got: $LLMCTX_ALLOW_WORKTREE_INSTALL" >&2
      exit 2
      ;;
  esac
  primary="$(dirname "$common_dir")"
  cat >&2 <<EOF
error: refusing to install adapters from a linked worktree.

  running from: $SRC
  primary:      $primary

The Claude adapter @imports the rules files by path, so installing from here
would point every account's CLAUDE.md at this worktree. Remove the worktree and
those imports resolve to nothing — silently, with no error in any later session.

Run it from the primary checkout instead:

  git -C "$primary" status        # confirm it is on the branch you want
  "$primary/bin/build-adapters.sh"

To install from here anyway, set LLMCTX_ALLOW_WORKTREE_INSTALL=1.
EOF
  exit 1
}

# Resolved once, before anything is written. A malformed registry must stop the
# run rather than quietly reduce it to the accounts that happened to parse.
accounts="$(llmctx_accounts_selected "$account")" || exit 1
codex_accounts=""
if [[ -z "$account" ]]; then
  codex_accounts="$(llmctx_accounts codex)" || exit 1
fi

[[ "$check_only" -eq 1 ]] || refuse_worktree_install

if [[ "$check_only" -eq 1 ]]; then
  preflight_git_workflow
  preflight_session_messages
  preflight_subagent_models
  preflight_materials_flow
  preflight_command
  preflight_standards
  drift=0
  unresolved=0
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    use_account "$account_dir" "$account_name"
    diff <(render_claude) "$CLAUDE_MD" >/dev/null 2>&1 || {
      echo "drift: $CLAUDE_MD"
      drift=1
    }
    # NOT drift, and the distinction is the whole point. `drift` means the
    # installed file differs from what would be generated; an unresolvable
    # @import is the case where the file IS in sync and still wrong, so
    # reporting it as drift would be a false diagnosis and the generic remedy
    # would be wrong too -- for a deleted rules/ source, re-running the builder
    # fails with "missing source:" rather than fixing anything. Guarded on the
    # file existing so a missing CLAUDE.md reports drift once instead of drift
    # plus an import flood.
    if [[ -f "$CLAUDE_MD" ]]; then
      while IFS=$'\t' read -r kind lineno raw resolved; do
        case "$kind" in
          missing | unreadable)
            echo "$kind import: $CLAUDE_MD:$lineno -> ${resolved:-$raw}"
            unresolved=1
            ;;
          # Said rather than dropped. This is the commit-time path, so a line
          # nothing could check is worth a word even when it is not a failure --
          # silence here is what let a wholly unchecked file look clean.
          unsupported)
            echo "unsupported import, not checked: $CLAUDE_MD:$lineno -> $raw" >&2
            ;;
        esac
      done < <(llmctx_unresolved_imports "$CLAUDE_MD" || true)
    fi
    # Compare only the keys this repo declares. A local `theme` is not drift.
    diff <(render_settings_src | jq -S .) <(managed_subset | jq -S .) >/dev/null 2>&1 ||
      {
        echo "drift: $CLAUDE_SETTINGS_DEST (backport portable changes to claude/settings.json, or rebuild)"
        drift=1
      }
    for h in "$CLAUDE_HOOKS_SRC"/*.sh; do
      [[ -e "$h" ]] || continue
      diff "$h" "$CLAUDE_HOOKS_DEST/$(basename "$h")" >/dev/null 2>&1 ||
        {
          echo "drift: $CLAUDE_HOOKS_DEST/$(basename "$h")"
          drift=1
        }
    done
    for lib in "${HOOK_LIBS[@]}"; do
      diff "$(hook_lib_src "$lib")" "$(hook_lib_dest "$lib")" >/dev/null 2>&1 || {
        echo "drift: $(hook_lib_dest "$lib")"
        drift=1
      }
    done
    # A shim still at a retired name is drift: an install removes it. Any other
    # file there is not, and nor is a shim a hook entry still names, because a
    # build keeps both, and this never reports what a build would not change.
    while IFS='|' read -r old new; do
      [[ -n "$old" ]] || continue
      llmctx_retired_hook_shim "$CLAUDE_HOOKS_DEST/$old" || continue
      if settings_names_hook <(render_settings) "$old"; then
        echo "kept: $CLAUDE_HOOKS_DEST/$old (a hook entry in $CLAUDE_SETTINGS_DEST still names it; remove that entry, then rebuild)" >&2
        continue
      fi
      echo "drift: $CLAUDE_HOOKS_DEST/$old (retired in favour of $new)"
      drift=1
    done <<<"$RETIRED_HOOKS"
  done <<<"$accounts"

  # Codex is not a Claude account, so a run narrowed to one has nothing to say
  # about it either way. A normal run checks every registered Codex home.
  if [[ -z "$account" ]]; then
    while IFS=$'\t' read -r account_name account_dir; do
      [[ -n "$account_name" ]] || continue
      use_codex_account "$account_dir"
      diff <(render_codex) "$CODEX_MD" >/dev/null 2>&1 || {
        echo "drift: $CODEX_MD"
        drift=1
      }
      for h in "${CODEX_HOOK_SCRIPTS[@]}"; do
        diff "$h" "$CODEX_HOOKS_DEST/$(basename "$h")" >/dev/null 2>&1 || {
          echo "drift: $CODEX_HOOKS_DEST/$(basename "$h")"
          drift=1
        }
      done
      for lib in "${CODEX_HOOK_LIBS[@]}"; do
        diff "$(hook_lib_src "$lib")" "$(codex_hook_lib_dest "$lib")" >/dev/null 2>&1 || {
          echo "drift: $(codex_hook_lib_dest "$lib")"
          drift=1
        }
      done
      if ! codex_hook_files_safe; then
        echo "drift: $CODEX_HOOKS_JSON (hook file ownership is unproven)"
        drift=1
      elif ! codex_hooks_parse; then
        echo "drift: $CODEX_HOOKS_JSON (must contain exactly one JSON configuration object; Codex drops every hook in an invalid file)"
        drift=1
      elif ! codex_hooks_in_sync; then
        echo "drift: $CODEX_HOOKS_JSON"
        drift=1
      fi
    done <<<"$codex_accounts"
  fi

  # Both summaries print before exiting: a run with drift AND a dead import has
  # two separate things wrong and two different remedies. The exit code stays 1
  # for either, because doctor's adapters check consumes only the status, and a
  # third code would be a private protocol between two scripts.
  if [[ "$unresolved" -ne 0 ]]; then
    echo "an @import target does not resolve; those rules load as nothing, silently." >&2
    echo "re-run bin/build-adapters.sh from the primary checkout to repair the paths." >&2
  fi
  if [[ "$drift" -ne 0 ]]; then
    echo "local adapters out of sync. run bin/build-adapters.sh to fix." >&2
  fi
  if [[ "$drift" -ne 0 || "$unresolved" -ne 0 ]]; then
    exit 1
  fi
  echo "all local adapters in sync."
  exit 0
fi

preflight_sources
[[ -n "$account" ]] || preflight_codex_hooks

while IFS=$'\t' read -r account_name account_dir; do
  [[ -n "$account_name" ]] || continue
  use_account "$account_dir" "$account_name"
  echo "account: $account_name -> $account_dir"
  install_rendered render_claude "$CLAUDE_MD" '^@'
  mkdir -p "$CLAUDE_HOOKS_DEST"
  # Libraries before the hooks that source them. A hook exits 0 -- allow -- when
  # a library it needs is not beside it, so the other order leaves a moment in
  # which a newly installed hook cannot find a newly named library.
  for lib in "${HOOK_LIBS[@]}"; do
    install -m 0644 "$(hook_lib_src "$lib")" "$(hook_lib_dest "$lib")"
    echo "built: $(hook_lib_dest "$lib")"
  done
  for h in "$CLAUDE_HOOKS_SRC"/*.sh; do
    [[ -e "$h" ]] || continue
    install -m 0755 "$h" "$CLAUDE_HOOKS_DEST/$(basename "$h")"
    echo "built: $CLAUDE_HOOKS_DEST/$(basename "$h")"
  done

  # Merge, never clobber — see the comment at CLAUDE_SETTINGS_SRC. Written via a
  # temp file so an interrupted or failed jq cannot leave a truncated
  # settings.json behind, which would take Claude Code's configuration down
  # with it.
  mkdir -p "$(dirname "$CLAUDE_SETTINGS_DEST")"
  settings_dir="$(dirname "$CLAUDE_SETTINGS_DEST")"
  # Keep the temporary file beside the destination so mv is an atomic rename
  # even when /tmp and $HOME are different filesystems.
  settings_tmp="$(mktemp "$settings_dir/.llmctx-settings.XXXXXX")"
  trap 'rm -f "$settings_tmp"' EXIT
  render_settings >"$settings_tmp"
  mv "$settings_tmp" "$CLAUDE_SETTINGS_DEST"
  trap - EXIT
  echo "built: $CLAUDE_SETTINGS_DEST (merged; local keys preserved)"

  # After the settings are written, and only once they no longer name the old
  # path, so no registration is left pointing at a file that is gone.
  while IFS='|' read -r old new; do
    [[ -n "$old" ]] || continue
    llmctx_retired_hook_shim "$CLAUDE_HOOKS_DEST/$old" || continue
    if settings_names_hook "$CLAUDE_SETTINGS_DEST" "$old"; then
      echo "kept: $CLAUDE_HOOKS_DEST/$old (a hook entry in $CLAUDE_SETTINGS_DEST still names it; remove that entry, then rebuild)" >&2
      continue
    fi
    rm -f "$CLAUDE_HOOKS_DEST/$old"
    echo "pruned: $CLAUDE_HOOKS_DEST/$old (retired in favour of $new)"
  done <<<"$RETIRED_HOOKS"
done <<<"$accounts"

if [[ -z "$account" ]]; then
  while IFS=$'\t' read -r account_name account_dir; do
    [[ -n "$account_name" ]] || continue
    echo "Codex account: $account_name -> $account_dir"
    use_codex_account "$account_dir"
    install_rendered render_codex "$CODEX_MD" '^## Codex specifics' "$(shared_bytes)"
    # The hook and what it runs before the entry that names it, for the reason
    # the Claude hooks are installed before settings.json.
    mkdir -p "$CODEX_HOOKS_DEST"
    for lib in "${CODEX_HOOK_LIBS[@]}"; do
      install -m 0644 "$(hook_lib_src "$lib")" "$(codex_hook_lib_dest "$lib")"
      echo "built: $(codex_hook_lib_dest "$lib")"
    done
    for h in "${CODEX_HOOK_SCRIPTS[@]}"; do
      install -m 0755 "$h" "$CODEX_HOOKS_DEST/$(basename "$h")"
      echo "built: $CODEX_HOOKS_DEST/$(basename "$h")"
    done
    entry_changed=0
    codex_hooks_in_sync || entry_changed=1
    codex_hooks_tmp="$(mktemp "$CODEX_DIR/.llmctx-hooks.XXXXXX")"
    trap 'rm -f "$codex_hooks_tmp"' EXIT
    render_codex_hooks >"$codex_hooks_tmp" || die "$CODEX_HOOKS_JSON could not be merged; it is left unchanged"
    mv "$codex_hooks_tmp" "$CODEX_HOOKS_JSON"
    trap - EXIT
    echo "built: $CODEX_HOOKS_JSON (merged; other hooks preserved)"
    if [[ "$entry_changed" -eq 1 ]]; then
      echo "Codex runs a new or changed hook only once it is trusted: open Codex, then review managed hooks in /hooks ($CODEX_HOOKS_DEST/codex-gate.sh and $CODEX_HOOKS_DEST/environment-notice.sh)."
    fi
  done <<<"$codex_accounts"
fi
