#!/usr/bin/env bash
set -euo pipefail

# One-command setup on a new machine (after cloning this repo):
#   bin/bootstrap.sh
#   bin/bootstrap.sh --account <name>    just one Claude account
#
# 1. installs versioned copies of all skills (skills/ + vendor/) into
#    every registered Claude and Codex account's skills directory
# 2. installs the branch backstop + this repo's own pre-commit checks
#    (lint-skills + build-adapters --check) into THIS repo's .git/hooks
# 2a. sets a keepalive on THIS repo's SSH connections, so a push outlasts the
#    pre-push suite, unless the user already set an SSH command (#517)
# 2b. installs managed agents into <account>/agents (a conflict is reported,
#    not fatal)
# 3. builds the tool adapters (<claude-home>/CLAUDE.md,
#    <codex-home>/AGENTS.md)
#    and installs the versioned <account>/settings.json
#
# Default homes are always included; additional homes come from the provider
# registries. See bin/lib/accounts.sh and `agent-harness account list --provider ...`.
#
# ADAPTERS GO LAST, AND A FAILURE THERE DOES NOT ABORT THE REST. They used to run
# first, under `set -e`, so build-adapters.sh refusing to install from a linked
# worktree exited here with the branch backstop and every skill NOT installed --
# while the error text talked only about CLAUDE.md @import paths. A guard that
# leaves you less protected than before, reporting a different problem, is the
# wrong trade. Now the backstop is in place before adapters are attempted, and
# the summary below names what did not happen.
#
# Not covered here (per-repo, run where needed):
#   bin/install-git-hooks.sh   pre-commit branch protection for other repos

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
bootstrap_args=("$@")

# EVERY INDEPENDENT STEP RUNS, AND THE SUMMARY NAMES WHAT FAILED. Skills used to
# run first under set -e, so two skill directories with the wrong owner (#36's
# recurrence) stopped bootstrap before the branch backstop, this repo's local
# checks, the agents and the adapters -- on the day the policy library had
# changed and the git hook genuinely needed refreshing (#104). A disputed skill
# directory is a conflict to name loudly and fail the exit code on; it is not
# a reason to leave the repository without its guard. The hooks do not depend
# on the skills directory at all.
skills_status=0
"$SCRIPT_DIR/skills-install.sh" "$@" || skills_status=$?

hooks_status=0
"$SCRIPT_DIR/install-git-hooks.sh" "$SRC" || hooks_status=$?
hooks_dir="$(git -C "$SRC" rev-parse --git-path hooks)"
case "$hooks_dir" in /*) ;; *) hooks_dir="$SRC/$hooks_dir" ;; esac
# pre-commit.local is the slot install-git-hooks.sh PRESERVES a foreign hook
# into, and the slot this repository's own checks occupy. The line above can
# therefore have just written a husky or lefthook hook there and printed
# "preserved:", and an unconditional cp here destroyed it four lines later,
# exit 0 (#57). The file is overwritten only when it is ours: the marker, or
# the pre-marker header of this same file, so an upgrade still refreshes it.
local_hook="$hooks_dir/pre-commit.local"
local_hook_status=0
# Line 2 must BE the marker line, or the pre-marker header line, exactly. An
# unanchored grep let a foreign hook that merely MENTIONED either phrase read
# as ours and be overwritten -- the review of this change reproduced it with a
# husky hook whose second line said "NOT agent-harness ITSELF" -- and a
# substring test on line 2 alone has the same hole. Equality does not.
local_hook_line2=""
[ ! -f "$local_hook" ] || local_hook_line2="$(sed -n '2p' "$local_hook")"
case "$local_hook_line2" in
  '# llmctx-local-checks' | '# Repo-local pre-commit checks for agent-harness ITSELF. Installed as') local_hook_ours=1 ;;
  *) local_hook_ours=0 ;;
esac
if [ -f "$local_hook" ] && [ "$local_hook_ours" -eq 0 ]; then
  local_hook_status=1
  echo "bootstrap: NOT overwriting $local_hook" >&2
  echo "  it is not this repository's local-checks hook; install-git-hooks.sh preserves a" >&2
  echo "  foreign pre-commit there and the branch backstop chains to it. Move it aside, or" >&2
  echo "  fold its checks into bin/git-hooks/pre-commit-local.agent-harness, then re-run." >&2
else
  cp "$SCRIPT_DIR/git-hooks/pre-commit-local.agent-harness" "$local_hook"
  chmod +x "$local_hook"
  echo "installed pre-commit.local (skill lint + adapter drift check) -> $SRC"
fi

# pre-push runs the full suite, once per push rather than once per commit
# (#500). Nothing else in the harness writes that slot, so a file already there
# that does not carry the marker on line 2 is a foreign hook, kept as it is.
push_hook="$hooks_dir/pre-push"
push_hook_status=0
push_hook_line2=""
[ ! -f "$push_hook" ] || push_hook_line2="$(sed -n '2p' "$push_hook")"
if [ -f "$push_hook" ] && [ "$push_hook_line2" != '# llmctx-push-checks' ]; then
  push_hook_status=1
  echo "bootstrap: NOT overwriting $push_hook" >&2
  echo "  it is not this repository's push-checks hook. Move it aside, or fold its checks" >&2
  echo "  into bin/git-hooks/pre-push-local.agent-harness, then re-run." >&2
else
  cp "$SCRIPT_DIR/git-hooks/pre-push-local.agent-harness" "$push_hook"
  chmod +x "$push_hook"
  echo "installed pre-push (full test suite) -> $SRC"
fi

# The pre-push suite takes about ten minutes, and git opens the connection to
# the remote before it runs the hook, so over SSH GitHub closes the idle
# connection and the push fails after the suite passed (#517). A keepalive
# holds it open. An SSH command the user set is theirs: git lets
# core.sshCommand override GIT_SSH, so writing ours over either would change
# which key or program their pushes use. `config --get` here applies gitdir:
# and hasconfig: includes, but an onbranch: include can set one for only some
# branches, so any onbranch: include also leaves this alone. Known and accepted
# (#522): a gitdir: include that matches only some checkouts of this
# repository, such as the main one and not a linked worktree, is not seen from
# the others, and the keepalive written from one of those shadows it. One
# `config --local --unset core.sshCommand` undoes that, and a re-run from a
# checkout the include matches prints the note below. Neither outcome is
# a failed step, and a write that fails is reported without stopping the steps
# after it. A note names where the user's command is set but never prints it,
# since a command can carry a secret.
keepalive='ssh -o ServerAliveInterval=30'
own_ssh="$(git -C "$SRC" config --get core.sshCommand 2>/dev/null || true)"
if [ "$own_ssh" = "$keepalive" ]; then
  echo "core.sshCommand already keeps SSH pushes alive -> $SRC"
  for scope in --system --global; do
    theirs="$(git -C "$SRC" config "$scope" --includes --get core.sshCommand 2>/dev/null || true)"
    if [ -n "$theirs" ] && [ "$theirs" != "$keepalive" ]; then
      echo "  note: it shadows your own ${scope#--} core.sshCommand in this repository." >&2
      echo "  to use yours, run: git -C \"$SRC\" config --local --unset core.sshCommand" >&2
    fi
  done
  if [ -n "${GIT_SSH:-}" ]; then
    echo "  note: it shadows your GIT_SSH in this repository." >&2
    echo "  to use yours, run: git -C \"$SRC\" config --local --unset core.sshCommand" >&2
  fi
elif [ -n "$own_ssh" ] || [ -n "${GIT_SSH:-}" ]; then
  echo "left core.sshCommand alone: an SSH command is already set (core.sshCommand or GIT_SSH)."
  echo "  if a push over SSH fails after the pre-push suite passes, set ServerAliveInterval=30 in it (#517)."
elif git -C "$SRC" config --get-regexp '^includeif\.onbranch:' >/dev/null 2>&1; then
  echo "left core.sshCommand alone: an onbranch: includeIf may set an SSH command for some branches."
  echo "  if a push over SSH fails after the pre-push suite passes, set one with -o ServerAliveInterval=30 (#517)."
elif git -C "$SRC" config core.sshCommand "$keepalive"; then
  echo "set core.sshCommand to '$keepalive' so SSH pushes outlast the pre-push suite -> $SRC"
else
  echo "bootstrap: could not set core.sshCommand in $SRC; SSH pushes may fail after the pre-push suite (#517)." >&2
fi

# Agents install AFTER the backstop and never abort it: a hand-written
# ~/.claude/agents/reviewer.md is a conflict, not a reason to leave the repo
# without its branch backstop. Only the flags it understands are forwarded —
# --bundle belongs to skills, and an unknown flag here used to exit 2 and stop
# everything that followed.
agent_args=()
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --dev) agent_args+=("$1") ;;
    --account)
      agent_args+=("$1" "${2:-}")
      shift
      ;;
    --account=*) agent_args+=("$1") ;;
  esac
  shift
done
# ${arr[@]+"${arr[@]}"}: an empty array is an unbound variable under set -u in
# bash 3.2, which is what macOS ships and the CI runner uses.
set -- ${bootstrap_args[@]+"${bootstrap_args[@]}"}
agents_status=0
"$SCRIPT_DIR/agents-install.sh" ${agent_args[@]+"${agent_args[@]}"} || agents_status=$?

adapter_status=0
"$SCRIPT_DIR/build-adapters.sh" "$@" || adapter_status=$?

echo
failed=0
if ((skills_status != 0)); then
  failed=$((failed + 1))
  echo "bootstrap: skills-install.sh exited $skills_status; the skills named 'conflict:' above were NOT installed." >&2
  echo "  each is a directory agent-harness does not own; decide per skill (see issue #36), then re-run bin/agent-harness skills install." >&2
fi
if ((hooks_status != 0)); then
  failed=$((failed + 1))
  echo "bootstrap: install-git-hooks.sh exited $hooks_status; the branch backstop for this repository was NOT refreshed." >&2
fi
if ((local_hook_status != 0)); then
  failed=$((failed + 1))
  echo "bootstrap: this repository's pre-commit.local was NOT installed; a foreign hook occupies the slot (see above)." >&2
fi
if ((push_hook_status != 0)); then
  failed=$((failed + 1))
  echo "bootstrap: this repository's pre-push was NOT installed; a foreign hook occupies the slot (see above)." >&2
fi
if ((agents_status != 0)); then
  failed=$((failed + 1))
  echo "bootstrap: agents-install.sh exited $agents_status; the agents above were not all installed." >&2
  echo "  resolve the conflict named, then re-run bin/agents-install.sh." >&2
fi
if ((adapter_status != 0)); then
  failed=$((failed + 1))
  echo "bootstrap INCOMPLETE: build-adapters.sh exited $adapter_status." >&2
  echo "  NOT installed: Claude adapters/settings or Codex AGENTS.md files" >&2
  echo "  the adapter error above says what to do; re-run bin/build-adapters.sh to finish." >&2
  exit "$adapter_status"
fi
if ((failed != 0)); then
  echo "bootstrap finished with $failed step(s) failed (named above); everything else is installed." >&2
  exit 1
fi

echo "bootstrap complete. per-repo git hooks: bin/install-git-hooks.sh in each repo."
