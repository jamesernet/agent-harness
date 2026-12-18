#!/usr/bin/env bash
# A guard that a repo-local or global git config has lowered is reported, from
# what to what, by `repo diff`, the Claude SessionStart notice and
# `agent-harness env session` (#401). Report only: nothing here refuses.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
CLI="$SRC/bin/agent-harness"
HOOK="$SRC/bin/claude-hooks/environment-notice.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-lowered-guard.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" XDG_CONFIG_HOME="$tmp/xdg" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME"
# A production-shaped name inherited from the caller would add a second notice.
while IFS= read -r variable; do unset "$variable"; done < <(compgen -e | grep -iE '(^|_)(LIVE|PROD|PRODUCTION)(_|$)' || true)
for variable in AWS_PROFILE AWS_DEFAULT_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_CONFIG_FILE AWS_SHARED_CREDENTIALS_FILE; do unset "$variable"; done

fail() {
  echo "lowered guard test failed: $*" >&2
  exit 1
}

# new_repo <name> [policy-json] -> path
new_repo() {
  local r="$tmp/$1"
  mkdir -p "$r"
  git -C "$r" init -q
  [[ -z "${2:-}" ]] || printf '%s\n' "$2" >"$r/.llmctx.json"
  printf '%s' "$r"
}

lowered_ids() { jq -r '[.findings[] | select(.status == "LOWERED") | .id] | sort | join(",")' "$1"; }
diff_json() { "$CLI" repo diff "$1" --json >"$tmp/out.json" 2>/dev/null || true; }
hook_message() { jq -cn --arg cwd "$1" '{cwd:$cwd}' | bash "$HOOK" | jq -r '.systemMessage // empty'; }
session_out() { "$CLI" env session "$1" 2>&1 || true; }
lines() { printf '%s\n' "$1" | wc -l | tr -d ' '; }

client="$(new_repo client '{"schemaVersion":1,"profile":"client"}')"
plain="$(new_repo plain)"

# --- nothing lowered: silent everywhere -------------------------------------
diff_json "$client"
untouched_compliant="$(jq -r .compliant "$tmp/out.json")"
[[ -z "$(lowered_ids "$tmp/out.json")" ]] || fail "an untouched repository reported a lowered guard"
[[ -z "$(hook_message "$client")" ]] || fail "SessionStart named a guard on an untouched repository"
! grep -qi 'lowered' <<<"$(session_out "$client")" || fail "env session named a guard on an untouched repository"

# --- a tightening override is not lowered -----------------------------------
git -C "$plain" config --local llmctx.branchPolicy deny
git -C "$plain" config --local llmctx.irreversiblePolicy deny
diff_json "$plain"
[[ -z "$(lowered_ids "$tmp/out.json")" ]] || fail "a tightening override was reported as lowered"
jq -e 'any(.findings[]; .id == "branch-policy" and .status == "OVERRIDE")' "$tmp/out.json" >/dev/null ||
  fail "the tightening override stopped being reported as OVERRIDE"
[[ -z "$(hook_message "$plain")" ]] || fail "SessionStart named a tightening override"
! grep -qi 'lowered' <<<"$(session_out "$plain")" || fail "env session named a tightening override"
# irreversiblePolicy: remind counts as ask, so it is not a lowering from ask.
git -C "$plain" config --local --unset llmctx.irreversiblePolicy
git -C "$plain" config --local --unset llmctx.branchPolicy
git -C "$plain" config --local llmctx.irreversiblePolicy remind
diff_json "$plain"
[[ -z "$(lowered_ids "$tmp/out.json")" ]] || fail "irreversiblePolicy remind was reported as lowered from the ask default"
git -C "$plain" config --local --unset llmctx.irreversiblePolicy

# --- branchPolicy lowered by repo-local config ------------------------------
git -C "$client" config --local llmctx.branchPolicy off
diff_json "$client"
[[ "$(lowered_ids "$tmp/out.json")" == "branch-policy-lowered" ]] || fail "branchPolicy off over a client deny was not reported: $(lowered_ids "$tmp/out.json")"
jq -e 'any(.findings[]; .id == "branch-policy-lowered" and (.actual | contains("off")) and (.actual | contains("deny")) and .source == "git-local")' "$tmp/out.json" >/dev/null ||
  fail "the finding does not say from deny to off"
[[ "$(jq -r .compliant "$tmp/out.json")" == "$untouched_compliant" ]] || fail "a lowered guard changed compliance"
"$CLI" repo diff "$client" >/dev/null 2>&1 && lowered_rc=0 || lowered_rc=$?
git -C "$client" config --local --unset llmctx.branchPolicy
"$CLI" repo diff "$client" >/dev/null 2>&1 && untouched_rc=0 || untouched_rc=$?
[[ "$lowered_rc" == "$untouched_rc" ]] || fail "a lowered guard changed repo diff's exit status"
git -C "$client" config --local llmctx.branchPolicy off
msg="$(hook_message "$client")"
[[ "$msg" == *branchPolicy* && "$msg" == *off* && "$msg" == *deny* ]] || fail "SessionStart did not say branchPolicy deny to off: $msg"
[[ "$(lines "$msg")" == 1 ]] || fail "the SessionStart notice is not one line: $msg"
out="$(session_out "$client")"
[[ "$out" == *branchPolicy* && "$out" == *off* && "$out" == *deny* ]] || fail "env session did not say branchPolicy deny to off: $out"
"$CLI" env session "$client" >/dev/null 2>&1 || fail "env session exited non-zero for a lowered guard"

# --- both guards, one line ---------------------------------------------------
git -C "$client" config --local llmctx.irreversiblePolicy off
msg="$(hook_message "$client")"
[[ "$msg" == *branchPolicy* && "$msg" == *irreversiblePolicy* ]] || fail "both guards were not named: $msg"
[[ "$(lines "$msg")" == 1 ]] || fail "two lowered guards were not one line: $msg"
diff_json "$client"
[[ "$(lowered_ids "$tmp/out.json")" == "branch-policy-lowered,irreversible-policy-lowered" ]] || fail "both lowered guards were not in repo diff"
git -C "$client" config --local --unset llmctx.irreversiblePolicy
git -C "$client" config --local --unset llmctx.branchPolicy

# --- lowered below a committed repo-policy value, by repo-local config ------
committed="$(new_repo committed '{"schemaVersion":1,"branchPolicy":"ask","irreversiblePolicy":"deny"}')"
git -C "$committed" config --local llmctx.branchPolicy remind
git -C "$committed" config --local llmctx.irreversiblePolicy ask
diff_json "$committed"
[[ "$(lowered_ids "$tmp/out.json")" == "branch-policy-lowered,irreversible-policy-lowered" ]] || fail "a drop below the committed file was not reported"
jq -e 'any(.findings[]; .id == "irreversible-policy-lowered" and (.actual | contains("deny")) and (.actual | contains("ask")))' "$tmp/out.json" >/dev/null ||
  fail "irreversible finding does not say deny to ask"
# A raise, or an equal value, is not a lowering.
git -C "$committed" config --local llmctx.branchPolicy deny
git -C "$committed" config --local llmctx.irreversiblePolicy deny
diff_json "$committed"
[[ -z "$(lowered_ids "$tmp/out.json")" ]] || fail "a raise or an equal value was reported as lowered"

# --- lowered by global config -----------------------------------------------
git config --file "$GIT_CONFIG_GLOBAL" llmctx.branchPolicy off
git config --file "$GIT_CONFIG_GLOBAL" llmctx.irreversiblePolicy off
glob="$(new_repo glob '{"schemaVersion":1,"profile":"client"}')"
diff_json "$glob"
[[ "$(lowered_ids "$tmp/out.json")" == "branch-policy-lowered,irreversible-policy-lowered" ]] || fail "a global lowering was not reported"
jq -e 'any(.findings[]; .id == "branch-policy-lowered" and .source == "git-global")' "$tmp/out.json" >/dev/null || fail "the global source was not named"
[[ "$(hook_message "$glob")" == *branchPolicy* ]] || fail "SessionStart missed a global lowering"
grep -q branchPolicy <<<"$(session_out "$glob")" || fail "env session missed a global lowering"
# With no committed value, global off is below the built-in defaults too.
diff_json "$plain"
[[ "$(lowered_ids "$tmp/out.json")" == "branch-policy-lowered,irreversible-policy-lowered" ]] || fail "global off below the built-in defaults was not reported"
rm -f "$GIT_CONFIG_GLOBAL"

# --- a local profile override that drops the default ------------------------
prof="$(new_repo prof '{"schemaVersion":1,"profile":"client"}')"
git -C "$prof" config --local llmctx.profile personal
diff_json "$prof"
[[ "$(lowered_ids "$tmp/out.json")" == "branch-policy-lowered" ]] || fail "dropping client to personal was not reported as lowering branchPolicy"
jq -e 'any(.findings[]; .id == "branch-policy-lowered" and .source == "git-local profile")' "$tmp/out.json" >/dev/null ||
  fail "a profile override was not named as the source"

# --- a session starts in a subdirectory, or outside any repository ----------
mkdir -p "$prof/pkg/deep" "$tmp/notarepo"
[[ "$(hook_message "$prof/pkg/deep")" == *branchPolicy* ]] || fail "SessionStart missed a lowering from a subdirectory"
grep -q branchPolicy <<<"$(session_out "$prof/pkg/deep")" || fail "env session missed a lowering from a subdirectory"
[[ -z "$(hook_message "$tmp/notarepo")" ]] || fail "SessionStart named a guard outside a repository"
"$CLI" env session "$tmp/notarepo" >/dev/null 2>&1 || fail "env session refused outside a repository"

# --- the remediation names the key that was actually set (review of #404) ---
jq -e 'any(.findings[]; .id == "branch-policy-lowered" and (.remediation | contains("llmctx.profile")) and (.remediation | contains("llmctx.branchPolicy") | not))' "$tmp/out.json" >/dev/null ||
  fail "a profile override's remediation did not name llmctx.profile"
git -C "$prof" config --local --unset llmctx.profile
git -C "$prof" config --local llmctx.branchPolicy off
diff_json "$prof"
jq -e 'any(.findings[]; .id == "branch-policy-lowered" and (.remediation | contains("llmctx.branchPolicy")))' "$tmp/out.json" >/dev/null ||
  fail "a branchPolicy override's remediation did not name llmctx.branchPolicy"

# --- a committed value that is not on the ladder -----------------------------
# irreversible-gate.sh reads an invalid committed irreversiblePolicy as ask, so
# the baseline is ask and a local off is a lowering. Nothing may reach stderr.
quiet() {
  local d="$1"
  "$CLI" repo diff "$d" --json 2>"$tmp/e1" >/dev/null || true
  jq -cn --arg cwd "$d" '{cwd:$cwd}' | bash "$HOOK" 2>"$tmp/e2" >/dev/null || true
  "$CLI" env session "$d" 2>"$tmp/e3" >/dev/null || true
  [[ ! -s "$tmp/e1" && ! -s "$tmp/e2" && ! -s "$tmp/e3" ]]
}
for bad in '"stirct"' false; do
  inv="$(new_repo "inv$bad" "{\"schemaVersion\":1,\"irreversiblePolicy\":$bad}")"
  git -C "$inv" config --local llmctx.irreversiblePolicy off
  diff_json "$inv"
  [[ "$(lowered_ids "$tmp/out.json")" == "irreversible-policy-lowered" ]] || fail "local off over a committed $bad was not reported"
  jq -e 'any(.findings[]; .id == "irreversible-policy-lowered" and (.actual | contains("down from ask")))' "$tmp/out.json" >/dev/null || fail "committed $bad was not read as ask"
  [[ "$(hook_message "$inv")" == *irreversiblePolicy* ]] || fail "SessionStart missed a local off over a committed $bad"
  quiet "$inv" || fail "a committed irreversiblePolicy $bad wrote to stderr"
done
# An invalid committed branchPolicy fails the branch rule's own resolver, so the
# guard is skipped rather than reported, and nothing is printed.
invb="$(new_repo invbranch '{"schemaVersion":1,"branchPolicy":"stirct"}')"
git -C "$invb" config --local llmctx.branchPolicy off
diff_json "$invb"
[[ -z "$(lowered_ids "$tmp/out.json")" ]] || fail "an unresolvable branchPolicy was reported as lowered"
[[ -z "$(hook_message "$invb")" ]] || fail "SessionStart reported an unresolvable branchPolicy"
quiet "$invb" || fail "a committed branchPolicy that does not resolve wrote to stderr"

# An off-ladder value that is itself the EFFECTIVE one is read as ask by the
# gate. Committed alone, the baseline is ask too, so nothing is lowered: no
# override, no row, no notice, no line.
only="$(new_repo onlyinvalid '{"schemaVersion":1,"irreversiblePolicy":"stirct"}')"
diff_json "$only"
[[ -z "$(lowered_ids "$tmp/out.json")" ]] || fail "a committed off-ladder irreversiblePolicy with no override was reported as lowered: $(lowered_ids "$tmp/out.json")"
[[ -z "$(hook_message "$only")" ]] || fail "SessionStart invented a lowering from a committed off-ladder irreversiblePolicy"
! grep -qi 'lowered' <<<"$(session_out "$only")" || fail "env session invented a lowering from a committed off-ladder irreversiblePolicy"
# Committed deny, with a local off-ladder value: the gate runs at ask, below
# deny, so that is a lowering, shown with the value as written.
inve="$(new_repo effinvalid '{"schemaVersion":1,"irreversiblePolicy":"deny"}')"
git -C "$inve" config --local llmctx.irreversiblePolicy stirct
msg="$(hook_message "$inve")"
[[ "$msg" == *"irreversiblePolicy is stirct (read as ask), down from deny"* ]] || fail "SessionStart did not name an off-ladder effective value: $msg"
[[ "$(lines "$msg")" == 1 ]] || fail "the off-ladder notice is not one line: $msg"
grep -q 'stirct (read as ask), down from deny' <<<"$(session_out "$inve")" || fail "env session did not name an off-ladder effective value"
diff_json "$inve"
jq -e 'any(.findings[]; .id == "irreversible-policy-lowered" and (.actual | contains("stirct (read as ask)")) and (.actual | contains("down from deny")))' "$tmp/out.json" >/dev/null ||
  fail "repo diff did not report an off-ladder effective value as lowered"
quiet "$inve" || fail "an off-ladder effective irreversiblePolicy wrote to stderr"

# --- an unparseable committed file still shows a lowering ---------------------
bad_file="$(new_repo badfile)"
printf '%s\n' '{not json' >"$bad_file/.llmctx.json"
git config --file "$GIT_CONFIG_GLOBAL" llmctx.irreversiblePolicy off
diff_json "$bad_file"
jq -e 'any(.findings[]; .id == "policy" and .status == "CONFLICT")' "$tmp/out.json" >/dev/null || fail "test setup: the file did not conflict"
[[ "$(lowered_ids "$tmp/out.json")" == "irreversible-policy-lowered" ]] || fail "repo diff omitted a lowering the notice names: $(lowered_ids "$tmp/out.json")"
[[ "$(hook_message "$bad_file")" == *irreversiblePolicy* ]] || fail "test setup: SessionStart did not name it either"
quiet "$bad_file" || fail "an unparseable .llmctx.json wrote to stderr"
rm -f "$GIT_CONFIG_GLOBAL"

# --- a hook's inherited Git directory must not select another repository ----
other="$(new_repo other)"
msg="$(jq -cn --arg cwd "$prof" '{cwd:$cwd}' | GIT_DIR="$other/.git" GIT_WORK_TREE="$other" bash "$HOOK" | jq -r '.systemMessage // empty')"
[[ "$msg" == *branchPolicy* ]] || fail "an inherited GIT_DIR hid the lowering in the session's own repository: $msg"
msg="$(GIT_DIR="$other/.git" GIT_WORK_TREE="$other" "$CLI" env session "$prof" 2>&1 || true)"
[[ "$msg" == *branchPolicy* ]] || fail "env session under an inherited GIT_DIR missed the lowering: $msg"

echo "lowered guard tests: passed"
