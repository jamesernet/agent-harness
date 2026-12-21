#!/usr/bin/env bash
set -euo pipefail

# Codex PreToolUse hook: what cannot be undone is refused, and so is a push to
# a protected branch (#239).
#
# WHY REFUSE RATHER THAN ASK. Codex parses a hook's "ask" and does not support
# it: the hook is marked failed and the command runs. Its command rules can
# prompt, but a `prompt` rule is refused outright under approval_policy =
# "never", which is how Codex is run on the machine this was decided on. So
# every answer here is allow or deny, and where the Claude Code gate would ask,
# this refuses.
#
# WHAT IT JUDGES:
#
#   * Everything irreversible-gate.sh judges -- force push, history rewrite,
#     branch and ref deletion, recovery pruning, a recursive delete reaching
#     outside the repository -- by running that gate on the same command. It
#     is installed beside this file, so the command is parsed once, by the
#     parser the Claude Code gate already tests. One rule of that gate is
#     skipped: a Git action it finds among a statement's words rather than
#     reading it as the command, as in `xargs git branch -D`, asks there as
#     "cannot tell", and this gate would refuse it.
#     The payload names this gate as the caller, and that rule stays off
#     (#413). llmctx.irreversiblePolicy still decides: `off` lets those
#     through, and `ask` and `deny` both refuse.
#   * A `git push` whose destination is a protected branch
#     (llmctx.protectedBranches, default `main master`): a refspec whose
#     destination is one, `HEAD` or `@` or no refspec at all while one is checked
#     out, and `--all`, `--branches` or a wildcard refspec, which push every
#     branch. No policy turns this off and no grant counts, as no grant counts
#     on a protected branch for outward-gate.sh (#211). The whole hook is
#     switched off by disabling it in Codex's /hooks.
#
# WHAT IT LEAVES ALONE, by decision (#239): outward writes. A push to a branch
# that is not protected, `gh pr create`, `gh issue comment` and the rest run.
# This hook cannot request approval, so gating them would refuse ordinary work every time.
#
# LIMITS, stated so that one walking through is a known edge:
#
#   * A push with no refspec is judged by the checked-out branch. Where
#     push.default or remote.<name>.push sends it somewhere else, that is not
#     read.
#   * A destination held in a variable or a substitution is not judged, as in
#     the Claude Code gate.
#   * Unexpected errors allow, like the gate this runs. Codex also lets a
#     command run when a hook errors or times out, unless the hook's entry sets
#     onFailure = "block"; the managed entry does not, for the reason the Claude
#     Code gates fail open: a broken guard that wedges every command gets
#     removed.
#   * Codex skips a user hook until it has been trusted in /hooks, and asks again
#     whenever its hooks.json entry changes. `agent-harness doctor` says whether
#     it is trusted.
#   * An agent can set irreversiblePolicy off and try again. This guards against
#     an accident, not against an agent working around it.
trap 'exit 0' ERR

command -v jq >/dev/null 2>&1 || exit 0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Installed: everything beside this file. From the source tree: where it lives.
GATE="$SCRIPT_DIR/irreversible-gate.sh"
[[ -f "$GATE" ]] || GATE="$SCRIPT_DIR/../claude-hooks/irreversible-gate.sh"
[[ -f "$GATE" ]] || exit 0
POLICY_LIB="$SCRIPT_DIR/llmctx-policy.sh"
[[ -f "$POLICY_LIB" ]] || POLICY_LIB="$SCRIPT_DIR/../lib/policy.sh"
[[ -f "$POLICY_LIB" ]] || exit 0
# shellcheck source=../lib/policy.sh
source "$POLICY_LIB"
TARGET_LIB="$SCRIPT_DIR/llmctx-target.sh"
[[ -f "$TARGET_LIB" ]] || TARGET_LIB="$SCRIPT_DIR/../lib/target.sh"
[[ -f "$TARGET_LIB" ]] || exit 0
# shellcheck source=../lib/target.sh
source "$TARGET_LIB"

input="$(cat)"
tool="$(printf '%s' "$input" | jq -r '.tool_name // ""' 2>/dev/null)"
# Codex names its shell tool Bash. The matcher in hooks.json says the same, and
# is re-checked here for the reason the Claude Code gates give: a hook that
# relies on its registration being right stops working when it drifts.
[[ "$tool" == "Bash" ]] || exit 0

# The command is a string. An argv array, which is how Codex records a command
# internally, is read as the script its shell runs (`zsh -lc <script>`), or as
# its words joined, in case a version sends one.
cmd="$(printf '%s' "$input" | jq -r '
  .tool_input.command as $c
  | if ($c | type) == "array" then
      (if ($c | length) >= 3 and ($c[-2] | test("^-[a-z]*c$")) then $c[-1] else $c | join(" ") end)
    else ($c // "") end' 2>/dev/null)"
[[ -n "$cmd" ]] || exit 0
cwd="$(printf '%s' "$input" | jq -r '.cwd // "."' 2>/dev/null)"

REFUSED="This harness hook cannot request approval, so it refuses where Claude Code would ask. Native Codex sandbox rules still apply; native approval prompts are available only when the approval policy permits them. Do not work around it: stop, and tell the person what you meant to run and why. They can run it themselves."

deny() { # <reason>
  jq -nc --arg r "$1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

# --- What the Claude Code gate judges, through the gate itself.
out="$(jq -nc --arg c "$cmd" --arg d "$cwd" '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}, llmctx_caller: "codex-gate"}' |
  bash "$GATE" 2>/dev/null || true)"
decision="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null || true)"
case "$decision" in
  ask | deny)
    reason="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""' 2>/dev/null || true)"
    # The gate ends with Claude's confirmation-and-retry flow, which this hook
    # cannot request; everything above that line is the finding and the policy.
    marker=$'\n\nIf this is what you meant'
    reason="${reason%%"$marker"*}"
    deny "$reason

$REFUSED"
    ;;
esac

# --- A push to a protected branch.
# The repository is the command's target, resolved as the Claude Code gates
# resolve it, so `git -C <dir> push` is judged in <dir>.
scope_dir="$(llmctx_target_from_command "$cmd")"
case "$scope_dir" in
  "" | /*) ;;
  *) scope_dir="$cwd/$scope_dir" ;;
esac
[[ -n "$scope_dir" && -d "$scope_dir" ]] || scope_dir="$cwd"
[[ -d "$scope_dir" ]] || exit 0
repo="$(git -C "$scope_dir" rev-parse --show-toplevel 2>/dev/null)" || exit 0
# The protected list comes from the branch keys alone, so a bad value in an
# unrelated key leaves the resolver's own tiers in charge (#390). When the
# branch keys themselves do not resolve -- a typo in branchPolicy, a policy
# file that does not validate -- the list is still read, in the resolver's
# order: repo-local git config, the file, global git config, the default
# (#396). Such a typo must not switch this refusal off, the bug
# irreversible-gate.sh records fixing for itself. A value of only spaces names
# no branch, so it is passed over for the next source.
names_branch() { [[ -n "${1//[[:space:]]/}" ]]; }
if ! llmctx_policy_resolve_branch "$repo" >/dev/null 2>&1; then
  why="${LLMCTX_POLICY_ERROR:-the policy did not resolve}"
  policy_file="$(llmctx_policy_file "$repo")"
  if LLMCTX_PROTECTED_BRANCHES="$(git -C "$repo" config --local --get llmctx.protectedBranches 2>/dev/null)" &&
    names_branch "$LLMCTX_PROTECTED_BRANCHES"; then
    LLMCTX_PROTECTED_BRANCHES_SOURCE="repo-local git config, read directly because $why"
  elif [[ -f "$policy_file" ]] &&
    LLMCTX_PROTECTED_BRANCHES="$(jq -r '.protectedBranches // [] | join(" ")' "$policy_file" 2>/dev/null)" &&
    names_branch "$LLMCTX_PROTECTED_BRANCHES"; then
    LLMCTX_PROTECTED_BRANCHES_SOURCE="$policy_file, read directly because $why"
  elif LLMCTX_PROTECTED_BRANCHES="$(git config --global --includes --get llmctx.protectedBranches 2>/dev/null)" &&
    names_branch "$LLMCTX_PROTECTED_BRANCHES"; then
    LLMCTX_PROTECTED_BRANCHES_SOURCE="global git config, read directly because $why"
  else
    LLMCTX_PROTECTED_BRANCHES="main master"
    LLMCTX_PROTECTED_BRANCHES_SOURCE="built-in, because $why"
  fi
fi
protected="$LLMCTX_PROTECTED_BRANCHES"
[[ -n "${protected//[[:space:]]/}" ]] || protected="main master"
current="$(git -C "$scope_dir" symbolic-ref --short -q HEAD 2>/dev/null || true)"

is_protected() { # <branch>
  local b
  for b in $protected; do
    [[ "$1" == "$b" ]] && return 0
  done
  return 1
}

# The verb behind the prefixes a shell allows, as irreversible-gate.sh spells it.
prefix_re="^[[:space:]]*${LLMCTX_CMD_PREFIX_RE}(([^[:space:]]*/)?op[[:space:]]+run[[:space:]]+--[[:space:]]+${LLMCTX_CMD_PREFIX_RE})?([^[:space:]]*/)?"
push_re="${prefix_re}git[[:space:]]+${LLMCTX_GIT_GLOBAL_OPTS_RE:-}push([[:space:]]|\$)"

finding=""
while IFS= read -r raw; do
  [[ -n "${raw//[[:space:]]/}" ]] || continue
  # The words below are split unquoted, and `refs/heads/*` must stay a refspec
  # rather than become the files it matches. Set here, inside the loop: the
  # statements are already being read by then, so the library is unaffected.
  set -f
  # Quotes and backslashes are spelling, as in the Claude Code gate.
  st="$(printf '%s' "$raw" | tr -d '\\"'"'"'')"
  [[ "$st" =~ $push_re ]] || continue
  rest="${st:${#BASH_REMATCH[0]}}"

  every=0 dry=0 tags=0 skip=0 nwords=0 refspecs=""
  for w in $rest; do
    if [[ "$skip" -eq 1 ]]; then
      skip=0
      continue
    fi
    case "$w" in
      \#*) break ;;              # a comment: the rest is not the command
      *'>'* | *'<'*) continue ;; # a redirection, not an argument
      --all | --branches) every=1 ;;
      --dry-run) dry=1 ;;
      # Tags only, whatever is checked out. --follow-tags is not this: it pushes
      # the branch as well, and is judged like any other push.
      --tags) tags=1 ;;
      --repo | --receive-pack | --exec | --push-option | -o) skip=1 ;;
      --*) ;;
      # `-n` in a cluster of letters, as irreversible-gate.sh reads a dry run;
      # not an `n` inside an option's attached value (`-oci.skip=no`).
      -*) [[ ! "$w" =~ ^-[a-zA-Z]*n[a-zA-Z]*$ ]] || dry=1 ;;
      *)
        nwords=$((nwords + 1))
        # The first word is the remote; every later one is a refspec.
        [[ "$nwords" -eq 1 ]] || refspecs="$refspecs $w"
        ;;
    esac
  done
  [[ "$dry" -eq 0 ]] || continue

  if [[ "$every" -eq 1 ]]; then
    finding="it pushes every local branch, and $protected are protected"
    break
  fi
  if [[ -z "${refspecs// /}" ]]; then
    if [[ "$tags" -eq 0 && -n "$current" ]] && is_protected "$current"; then
      finding="with no refspec it pushes the checked-out branch, $current, which is protected"
      break
    fi
    continue
  fi
  for r in $refspecs; do
    r="${r#+}"
    case "$r" in
      *'$'* | *'`'*) continue ;; # cannot tell, so not judged
    esac
    dst="${r#*:}"
    [[ -n "$dst" ]] || continue # `:ref` deletes, which the gate above judged
    if [[ "$dst" == *'*'* ]]; then
      # A wildcard under another namespace, such as refs/tags/*, pushes no
      # branch; one under refs/heads/, or with no refs/ at all, may push any.
      case "$dst" in
        refs/heads/*) ;;
        refs/*) continue ;;
      esac
      finding="the wildcard refspec $r pushes every branch it matches, and $protected are protected"
      break 2
    fi
    case "$dst" in
      HEAD | @) dst="$current" ;;
    esac
    dst="${dst#refs/heads/}"
    if [[ -n "$dst" ]] && is_protected "$dst"; then
      finding="it pushes to $dst, which is protected"
      break 2
    fi
  done
done < <(llmctx_target_action_statements "$cmd")
set +f

[[ -n "$finding" ]] || exit 0

deny "push to a protected branch: $finding (protectedBranches = $protected, source: $LLMCTX_PROTECTED_BRANCHES_SOURCE).
repository: $repo

Work reaches a protected branch through a pull request. No policy or grant lets an agent push to one from Codex.

$REFUSED"
