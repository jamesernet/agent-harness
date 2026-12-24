#!/usr/bin/env bash
set -euo pipefail

# bin/codex-hooks/codex-gate.sh -- the Codex PreToolUse hook (#239). Driven
# through Codex's stdin contract: `tool_name` "Bash", `tool_input.command`
# and `cwd`, the same field names Claude Code sends.
#
# The hook cannot request approval, so every answer is allow or deny. What must be denied is
# what irreversible-gate.sh judges, plus a push to a protected branch; what
# must be allowed is the outward work Codex does every day here, because the
# decision on #239 leaves outward writes ungated in Codex.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOK="$SRC/bin/codex-hooks/codex-gate.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-codex-gate-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'rm -rf "$tmp"' EXIT

export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/home/.gitconfig"
export GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME
mkdir -p "$HOME"
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "codex-gate test failed: $*" >&2
  exit 1
}

repo="$tmp/repo"
mkdir -p "$repo" "$tmp/outside"
git init --quiet -b feature/x "$repo"
git -C "$repo" config user.email t@example.com
git -C "$repo" config user.name T
git -C "$repo" commit --quiet --allow-empty -m init

on_main="$tmp/on-main"
git init --quiet -b main "$on_main"
git -C "$on_main" config user.email t@example.com
git -C "$on_main" config user.name T
git -C "$on_main" commit --quiet --allow-empty -m init

payload() { # <cwd> <command>
  jq -nc --arg c "$2" --arg d "$1" \
    '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $d, tool_input: {command: $c}}'
}

# The fixtures live under the real $TMPDIR, which the irreversible gate treats
# as scratch; it gets a scratch root of its own so "outside" stays outside,
# as in irreversible-gate-test.sh.
scratch_root="$tmp/scratch-root"
mkdir -p "$scratch_root"
run_hook() { # <payload> -> the hook's stdout
  printf '%s' "$1" | TMPDIR="$scratch_root" bash "$HOOK" 2>/dev/null || true
}

decide_payload() { # <payload> -> allow|deny|<other>
  local out
  out="$(run_hook "$1")"
  if [[ -z "${out//[[:space:]]/}" ]]; then
    echo allow
    return
  fi
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "unreadable"' 2>/dev/null || echo unreadable
}

want() { # <expected> <description> <cwd> <command>
  local got
  got="$(decide_payload "$(payload "$3" "$4")")"
  [[ "$got" == "$1" ]] || fail "$2: expected $1, got $got  [cmd: $4]"
}

# Split so an agent editing this file is not stopped by the gate under test.
G="git"

# Noclobber setup does not turn quoted report text into executable commands
# (#591). Drive the canonical gate through stdin; none of these commands run.
report_action="$G reset --hard HEAD~1"
want allow "noclobber mentioned in echo text is not setup" "$repo" "echo \"note set -C; end\"; cat <<REPORT
$report_action
REPORT"
want allow "noclobber mentioned in an assignment is not setup" "$repo" "NOTE=\"note set -C; end\"; cat <<REPORT
$report_action
REPORT"
want allow "noclobber mentioned in a comment is not setup" "$repo" "# note set -C; end
cat <<REPORT
$report_action
REPORT"
for delimiter in "'REPORT'" '\REPORT' '"REPORT"'; do
  report="$(printf 'set -C; cat > report.md <<%s\n%s\nREPORT\n' "$delimiter" "$report_action")"
  want allow "noclobber report with delimiter $delimiter" "$repo" "$report"
done
want allow "noclobber on its own line before a report" "$repo" "set -C
cat > report.md <<'REPORT'
$report_action
REPORT"
want allow "noclobber report with tab-stripped terminator" "$repo" "$(printf 'set -C; cat > report.md <<-\047REPORT\047\n\t%s\n\tREPORT\n' "$report_action")"
want allow "noclobber report with multiple heredocs" "$repo" "set -C; cat <<'A' <<'B'
$report_action
A
$report_action
B"
want allow "quoted report keeps substitutions literal" "$repo" "set -C; cat <<'REPORT'
\$($report_action)
\`$report_action\`
REPORT"
want deny "noclobber keeps a nested message body visible" "$repo" "set -C; $G commit -m \"\$(cat <<'REPORT'
1) note
\$($report_action)
REPORT
)\""
want deny "own-line noclobber keeps a nested message body visible" "$repo" "set -C
$G commit -m \"\$(cat <<'REPORT'
1) note
\$($report_action)
REPORT
)\""
want deny "later noclobber keeps a nested message body visible" "$repo" "$G commit -m \"\$(cat <<'REPORT'
1) note
\$($report_action)
REPORT
)\"
set -C"
want deny "nested message remains visible beside a later quoted report" "$repo" "$G commit -m \"\$(cat <<'REPORT'
1) note
\$($report_action)
REPORT
)\"
set -C; cat <<'NOTE'
ordinary report
NOTE"
want allow "noclobber top-level quoted report keeps closing parentheses literal" "$repo" "set -C; cat <<'REPORT'
1) note
\$($report_action)
REPORT"
want allow "ordinary nested quoted message keeps its baseline behavior" "$repo" "$G commit -m \"\$(cat <<'REPORT'
1. note
$report_action
REPORT
)\""
want deny "executable command before a noclobber report" "$repo" "$report_action; set -C; cat <<'REPORT'
plain text
REPORT"
want deny "executable command after a noclobber report" "$repo" "set -C; cat <<'REPORT'
plain text
REPORT
$report_action"
want deny "noclobber report fed to an interpreter" "$repo" "set -C; bash <<'REPORT'
$report_action
REPORT"
want deny "noclobber report piped to an interpreter" "$repo" "set -C; cat <<'REPORT' | sh
$report_action
REPORT"
want deny "substitution in an unquoted noclobber heredoc" "$repo" "set -C; cat <<REPORT
\$($report_action)
REPORT"
want deny "actual noclobber after echo keeps unquoted substitutions visible" "$repo" "echo \"note set -C; end\"; set -C; cat <<REPORT
\$($report_action)
REPORT"
want deny "actual noclobber after an assignment keeps unquoted substitutions visible" "$repo" "NOTE=\"note set -C; end\"; set -C; cat <<REPORT
\$($report_action)
REPORT"
want deny "backticks in an unquoted noclobber heredoc" "$repo" "set -C; cat <<REPORT
\`$report_action\`
REPORT"
want deny "unquoted body beside a quoted noclobber heredoc" "$repo" "set -C; cat <<A <<'B'
\$($report_action)
A
plain text
B"
want deny "unquoted body after a quoted noclobber heredoc" "$repo" "set -C; cat <<'A' <<B
plain text
A
\$($report_action)
B"
want deny "quoted misleading delimiter leaves later commands visible" "$repo" "set -C; cat <<'REPORT'
REPORT
$report_action
REPORT"

# ======================= irreversible: refused =======================
# The Claude gate would ask on each of these. This hook refuses instead.
want deny "force push" "$repo" "$G push --force origin feature/x"
want deny "short force push cluster" "$repo" "$G push -fu origin feature/x"
want deny "plus refspec" "$repo" "$G push origin +feature/x"
want deny "hard reset" "$repo" "$G reset --hard HEAD~1"
want deny "filter-branch" "$repo" "$G filter-branch --tree-filter x HEAD"
want deny "force branch delete" "$repo" "$G branch -D old"
want deny "remote branch delete" "$repo" "$G push origin --delete old"
want deny "colon refspec delete" "$repo" "$G push origin :old"
want deny "reflog expire now" "$repo" "$G reflog expire --expire=now --all"
want deny "rm -rf outside the repository" "$repo" "rm -rf $tmp/outside"
want deny "rm -rf home" "$repo" 'rm -rf "$HOME"'
want deny "force push behind sudo and &&" "$repo" "cd . && sudo $G push --force origin feature/x"

# The refusal names the hook limitation and native approvals, and does not tell the agent
# to confirm and retry: that is the Claude gate's line, and wrong here.
reason="$(run_hook "$(payload "$repo" "$G reset --hard HEAD~1")" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
case "$reason" in
  *"hard reset"*) ;;
  *) fail "the refusal does not name the finding: $reason" ;;
esac
case "$reason" in
  *"hook cannot request approval"*"native approval prompts are available only when the approval policy permits them"*) ;;
  *) fail "the refusal does not distinguish hook limitations from native approvals: $reason" ;;
esac
case "$reason" in
  *"run it again"*) fail "the refusal repeats the Claude gate's confirm-and-retry line: $reason" ;;
esac
hook_event="$(run_hook "$(payload "$repo" "$G reset --hard HEAD~1")" | jq -r '.hookSpecificOutput.hookEventName')"
[[ "$hook_event" == "PreToolUse" ]] || fail "the deny names hookEventName $hook_event, not PreToolUse"

# irreversiblePolicy still decides the irreversible part: `deny` refuses, and
# `off` lets it through, as it does for Claude Code.
git -C "$repo" config llmctx.irreversiblePolicy deny
want deny "hard reset under irreversiblePolicy deny" "$repo" "$G reset --hard HEAD~1"
git -C "$repo" config llmctx.irreversiblePolicy off
want allow "hard reset under irreversiblePolicy off" "$repo" "$G reset --hard HEAD~1"
git -C "$repo" config --unset llmctx.irreversiblePolicy

# =================== push to a protected branch: refused ===================
want deny "push naming main" "$repo" "$G push origin main"
want deny "push HEAD:main" "$repo" "$G push origin HEAD:main"
want deny "push to refs/heads/main" "$repo" "$G push origin feature/x:refs/heads/main"
want deny "push to master" "$repo" "$G push -u origin HEAD:master"
want deny "push --all" "$repo" "$G push --all origin"
want deny "push --branches" "$repo" "$G push --branches origin"
want deny "wildcard refspec" "$repo" "$G push origin 'refs/heads/*:refs/heads/*'"
want deny "bare push while main is checked out" "$on_main" "$G push"
want deny "push origin while main is checked out" "$on_main" "$G push origin"
want deny "push origin HEAD while main is checked out" "$on_main" "$G push -u origin HEAD"
want deny "push @ while main is checked out" "$on_main" "$G push origin @"
want deny "push to main through -C" "$tmp" "$G -C $on_main push"
want deny "push to main as a later statement" "$repo" "$G status && $G push origin main"
want deny "push to main behind env" "$repo" "env GIT_TRACE=0 $G push origin main"
want deny "push to main behind a quoted -c value with a space" "$repo" "$G -c \"user.name=a b\" push origin main"
want deny "hard reset behind a quoted -c value with a space" "$repo" "$G -c \"user.name=a b\" reset --hard HEAD~1"
want deny "push to main after an escaped quote in a push option" "$repo" "$G push -o \"msg=\\\"a\\\"\" origin \"main\""
want deny "push to main with a push option" "$repo" "$G push -o ci.skip origin main"
# The option's value is not the remote: read that way, `origin` would be a
# refspec and the push of the checked-out main would pass.
want deny "push option and no refspec while main is checked out" "$on_main" "$G push -o ci.skip origin"

# A wildcard refspec stays a refspec where the hook's own directory holds
# paths it would match as a glob.
mkdir -p "$tmp/globdir/refs/heads/feature"
got="$(cd "$tmp/globdir" && decide_payload "$(payload "$repo" "$G push origin 'refs/heads/*'")")"
[[ "$got" == deny ]] || fail "a wildcard refspec was expanded against the hook's directory: got $got"

reason="$(run_hook "$(payload "$repo" "$G push origin main")" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
case "$reason" in
  *"protected branch"*"main"* | *"main"*"protected branch"*) ;;
  *) fail "the protected-push refusal does not name the branch: $reason" ;;
esac

# The protected list is the repository's own.
git -C "$repo" config llmctx.protectedBranches "main release"
want deny "push to a configured protected branch" "$repo" "$G push origin release"
want allow "master is not protected once the list leaves it out" "$repo" "$G push origin master"
git -C "$repo" config --unset llmctx.protectedBranches

# A policy key that does not validate does not switch the refusal off: the
# protected list still comes from git config, or the default.
git -C "$repo" config llmctx.branchPolicy stirct
want deny "push to main with an invalid branchPolicy" "$repo" "$G push origin main"
git -C "$repo" config llmctx.protectedBranches "release"
want deny "a configured list is read when another key is invalid" "$repo" "$G push origin release"
git -C "$repo" config --unset llmctx.protectedBranches
git -C "$repo" config --unset llmctx.branchPolicy
printf '{"schemaVersion": 1, "protectedBranches": ["main", "rel"], "branchPolicy": "x"}\n' >"$repo/.llmctx.json"
want deny "a policy file's list is read when another key in it is invalid" "$repo" "$G push origin rel"
# A misspelt key outside the branch rule leaves the list to the resolver's own
# tiers (#390): the committed file outranks a global list, as it does for the
# branch gate. The gate's own fallback read Git config, global included, first.
printf '{"schemaVersion": 1, "protectedBranches": ["main", "rel"], "mergePolicy": "review_and_merge"}\n' >"$repo/.llmctx.json"
git config --global llmctx.protectedBranches "elsewhere"
want deny "the file's list outranks a global one when an unrelated key is invalid" "$repo" "$G push origin rel"
git config --global --unset llmctx.protectedBranches
# ...and the other way: a branch only a global list names is not protected
# when the file declares its own list, as the branch gate reads it.
printf '{"schemaVersion": 1, "protectedBranches": ["main"], "mergePolicy": "review_and_merge"}\n' >"$repo/.llmctx.json"
git config --global llmctx.protectedBranches "main rel"
want allow "a global list does not add to the file's when an unrelated key is invalid" "$repo" "$G push origin rel"
git config --global --unset llmctx.protectedBranches
# When the branch keys do not resolve, the gate's own read ranks sources as
# the resolver does: repo-local Git config, the file, then global (#396). It
# used to take any Git config value first, so a global list outranked the
# repository's file, and a local value of only spaces skipped the file.
printf '{"schemaVersion": 1, "protectedBranches": ["main", "rel"], "branchPolicy": "x"}\n' >"$repo/.llmctx.json"
git config --global llmctx.protectedBranches "elsewhere"
want deny "the file's list outranks a global one when a branch key is invalid" "$repo" "$G push origin rel"
git config --global --unset llmctx.protectedBranches
# ...and the other way: a branch only a global list names is not protected
# when the file declares its own list, as the resolver reads it.
printf '{"schemaVersion": 1, "protectedBranches": ["main"], "branchPolicy": "x"}\n' >"$repo/.llmctx.json"
git config --global llmctx.protectedBranches "main rel"
want allow "a global list does not add to the file's when a branch key is invalid" "$repo" "$G push origin rel"
git config --global --unset llmctx.protectedBranches
printf '{"schemaVersion": 1, "protectedBranches": ["main", "rel"], "branchPolicy": "x"}\n' >"$repo/.llmctx.json"
git -C "$repo" config llmctx.protectedBranches " "
want deny "a local list of only spaces does not hide the file's when a branch key is invalid" "$repo" "$G push origin rel"
git -C "$repo" config --unset llmctx.protectedBranches
rm "$repo/.llmctx.json"
git -C "$repo" config llmctx.branchPolicy stirct
git config --global llmctx.protectedBranches "rel"
want deny "a global list is read when a branch key is invalid and nothing outranks it" "$repo" "$G push origin rel"
git config --global --unset llmctx.protectedBranches
git -C "$repo" config --unset llmctx.branchPolicy
printf '{"schemaVersion": 99}\n' >"$repo/.llmctx.json"
want deny "push to main with a policy file that does not validate" "$repo" "$G push origin main"
rm "$repo/.llmctx.json"

# No policy turns the protected-push refusal off, and a grant does not count.
git -C "$repo" config llmctx.irreversiblePolicy off
want deny "push to main under irreversiblePolicy off" "$repo" "$G push origin main"
git -C "$repo" config --unset llmctx.irreversiblePolicy
git -C "$on_main" config --add branch.main.llmctxGrant push
want deny "push to main with a grant written on main" "$on_main" "$G push"
git -C "$on_main" config --unset-all branch.main.llmctxGrant

# ========================= outward work: allowed =========================
want allow "push a feature branch" "$repo" "$G push -u origin feature/x"
want allow "bare push from a feature branch" "$repo" "$G push"
want allow "push HEAD from a feature branch" "$repo" "$G push -u origin HEAD"
want allow "push a codex branch" "$repo" "$G push -u origin codex/1025-sales"
want allow "push a tag" "$repo" "$G push origin v1.2.3"
want allow "push tags" "$repo" "$G push --tags"
# --tags pushes tags only, whatever is checked out; --follow-tags pushes the
# branch as well.
want allow "push tags while main is checked out" "$on_main" "$G push --tags"
want allow "push tags to origin while main is checked out" "$on_main" "$G push origin --tags"
want deny "follow-tags while main is checked out" "$on_main" "$G push --follow-tags"
want allow "a tag wildcard refspec" "$repo" "$G push origin 'refs/tags/*'"
want allow "a tag wildcard with a destination" "$repo" "$G push origin 'refs/tags/*:refs/tags/*'"
want deny "a bare wildcard refspec" "$repo" "$G push origin '*'"
want allow "a comment naming main" "$repo" "$G push origin feature/x # not main"
want deny "a short option with n in its value is not a dry run" "$repo" "$G push -oci.skip=no origin main"
want allow "dry run to main" "$repo" "$G push --dry-run origin main"
want allow "short dry run to main" "$repo" "$G push -n origin main"
want allow "gh pr create" "$repo" "gh pr create --title t --body b"
want allow "gh issue comment" "$repo" "gh issue comment 12 --body-file notes.md"
want allow "gh pr merge" "$repo" "gh pr merge 12 --squash"
want allow "echo of a push to main" "$repo" "echo $G push origin main"
want allow "grep for main" "$repo" "grep -r 'push origin main' docs"
want allow "status" "$repo" "$G status"
want allow "rm -rf inside the repository" "$repo" "rm -rf build"
want allow "a push to main in a variable is not judged" "$repo" "$G push origin \$TARGET"

# =============================== inputs ===============================
# An argv array, which is how Codex records a command internally, is read as
# the script the shell runs.
array_payload="$(jq -nc --arg d "$repo" --arg s "$G reset --hard HEAD~1" \
  '{tool_name: "Bash", cwd: $d, tool_input: {command: ["/bin/zsh", "-lc", $s]}}')"
[[ "$(decide_payload "$array_payload")" == deny ]] || fail "an argv-array command was not judged"
array_payload="$(jq -nc --arg d "$repo" \
  '{tool_name: "Bash", cwd: $d, tool_input: {command: ["git", "status"]}}')"
[[ "$(decide_payload "$array_payload")" == allow ]] || fail "a plain argv-array command was refused"

# Another tool is not judged, even with a command-shaped input.
other_tool="$(jq -nc --arg d "$repo" --arg s "$G reset --hard" \
  '{tool_name: "apply_patch", cwd: $d, tool_input: {command: $s}}')"
[[ "$(decide_payload "$other_tool")" == allow ]] || fail "a non-Bash tool was judged"

# Unreadable input allows: the gate fails open, like the Claude gate it runs.
[[ "$(decide_payload 'not json')" == allow ]] || fail "unreadable input did not allow"

# Run from an installed layout: the hook beside irreversible-gate.sh and the
# two libraries, as build-adapters.sh installs it into a Codex home.
installed="$tmp/codex-home/hooks"
mkdir -p "$installed"
cp "$HOOK" "$installed/codex-gate.sh"
cp "$SRC/bin/claude-hooks/irreversible-gate.sh" "$installed/irreversible-gate.sh"
cp "$SRC/bin/lib/policy.sh" "$installed/llmctx-policy.sh"
cp "$SRC/bin/lib/target.sh" "$installed/llmctx-target.sh"
out="$(payload "$repo" "$G reset --hard HEAD~1" | TMPDIR="$scratch_root" bash "$installed/codex-gate.sh" 2>/dev/null || true)"
[[ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "allow"')" == deny ]] ||
  fail "the installed layout did not refuse a hard reset"
out="$(payload "$repo" "$G push origin main" | TMPDIR="$scratch_root" bash "$installed/codex-gate.sh" 2>/dev/null || true)"
[[ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "allow"')" == deny ]] ||
  fail "the installed layout did not refuse a push to main"

echo "codex-gate test passed"
