#!/usr/bin/env bash
set -euo pipefail

# Sibling worktrees for parallel agent sessions: one worktree per brief/issue,
# one Claude Code / Codex session per worktree, no branch-switching collisions.
#
#   worktree.sh new <branch> [start-point]   create <repo>-worktrees/<slug> for <branch>
#                                            (default: current protected branch's
#                                            fetched upstream, otherwise HEAD;
#                                            offline/local-ahead keeps HEAD)
#   worktree.sh ls                           list this repo's worktrees
#   worktree.sh rm <branch>                  remove the worktree (branch is kept)
#   worktree.sh path <branch>                print the worktree path and exit
#   worktree.sh status [--json]              report every worktree, and every branch
#                                            with commits not yet on a protected
#                                            branch; reads only, changes nothing
#   worktree.sh reclaim [--apply] [--idle-days N] [--registered]
#                                            list finished worktrees to remove and
#                                            idle build folders to delete, with
#                                            sizes; changes nothing without --apply
#   worktree.sh sweep                        list origin's branches with an action
#                                            and a reason, and print the leased
#                                            delete line for each one a merged PR
#                                            left behind; deletes nothing
#   worktree.sh session-name [--unit <unit>] [<branch-or-text>]
#                                            print the agent session name for a
#                                            branch, default the current one;
#                                            --unit 305, pr309, b300 or b300w2
#                                            names a ticket, review, batch or wave
#   worktree.sh sessions [--json]            list this repo's live agent sessions
#                                            with their ticket, worktree and state;
#                                            reads only, changes nothing
#
# `path` exists so a shell wrapper can cd into a new worktree without
# recomputing the layout. A subprocess cannot change its parent's directory, so
# `new` can only ever tell you where it put things — see the `wt` function in
# workstation's config/zsh/functions.zsh, which uses this to do the cd for you.
# Keeping the computation here means the wrapper cannot drift from the script.
#
# Run from anywhere inside the target repo. Worktrees live NEXT TO the repo
# (…/<org>/<repo>-worktrees/<slug>), never inside it. Slug = branch with
# "/" flattened to "-". The pre-commit branch backstop lives in the main
# repo's .git and applies to every worktree automatically.
#
# `status` exists because finished work was invisible: three worktrees held
# tested, unpushed commits with no PR and no ticket, and a fourth held a whole
# skill staged and never committed, and nothing surfaced any of it until a
# cleanup pass happened to look. It answers "what is in flight here?" per
# worktree and per branch -- dirty state, commits not on a protected branch,
# upstream, the PR for the branch, and when that PR has merged, PROOF that it
# did: a squash merge gives the trunk a new commit with a different hash, so
# `git merge-base --is-ancestor <branch> main` says "not merged" about every
# correctly merged branch. The proof that works is the branch tip against the
# merged PR's headRefOid. It deletes nothing and suggests nothing; the line that
# matters is STRANDED -- commits, and no PR -- which is the state nothing else
# reports. A repository may list branch prefixes it has deliberately parked
# ("strandedExempt": ["backup/"] in .llmctx.json) so they do not occupy the
# output forever. The one network call is `gh pr list`, once; when gh is
# missing, fails or truncates, the PR column says `unknown` rather than `none`.
#
# `reclaim` exists because the space went anyway (#281): a disk reached 97%,
# almost all of it node_modules and build output copied into worktrees that had
# merged weeks before. It acts on `status`'s proof and nothing weaker. A
# worktree is REMOVED only when it is clean, no live process has its working
# directory inside it, its branch is not protected, and its tip is what a
# merged PR merged (merged-exact or merged-ancestor), it has been idle as below
# -- a quiet agent thread between turns has no process to find (#311) -- and no
# other worktree or repository is nested inside it. The row names any ignored
# file outside RECLAIM_DIRS that goes with it, and the folder the worktree sat
# in is removed if that leaves it empty, unless it is <repo>-worktrees.
# Idleness alone never removes a worktree: removal deletes every ignored file,
# and the idle check does not look at ignored files. A worktree that stays, clean and idle, loses only
# folders named in RECLAIM_DIRS that `git check-ignore` confirms are ignored and
# that hold no tracked file. Idle means no change in --idle-days (default 14)
# to any tracked or unignored file, or to the worktree's HEAD or reflog. A
# locked worktree is unlocked only to be removed, and locked again if the
# removal fails. It never passes --force or -D: a branch `git branch -d`
# refuses (squash-merged, upstream gone) is kept and reported.
#
# `session-name` exists because a session's name is its address (#312): other
# sessions list and message it by name, and free-text names never said which
# ticket a session held. It prints <scope>-<unit>-<slug>, about 32
# characters, so `claude -n "$(worktree.sh session-name <branch>)"` names a
# session after its branch. The scope is this repository's local
# llmctx.sessionCode, else the repository name with everything but letters and
# digits removed; a code in global config would name every repository alike,
# so it is not read. The branch loses its type prefix (feature/, fix/), and
# past 32 characters words come off the end of the slug; the scope, the unit
# and the slug's first word always stay, so the length is not a hard cap.
#
# --unit is for the sessions an orchestrator launches that are not one ticket
# (#319): a review (pr309), a batch under a parent issue (b300) or one of its
# waves (b300w2). The unit replaces the number at the start of the slug, or goes
# in front of a slug with none, so every name still comes from this one place;
# close-out matches sessions by their scope, and names built by hand drift. The
# text after it need not be a branch: `--unit b300w2 backlog-wave` names a wave
# that has no worktree of its own.
#
# `sessions` exists because a name carries a session's work but not its state
# (#320), and finding out meant reading `claude agents --json`, `status --json`
# and the tracker side by side. It joins the three and derives one state per
# session: planning (a name with no unit), active (its ticket open), parked
# (its ticket open, the session idle, and the latest claim-or-handoff comment a
# handoff, which the handoff skill starts with "Handed off:"), done (the ticket closed or the PR
# merged), unmatched (a session in this repository whose name does not follow
# the convention) and unknown (a lookup failed). It takes the sessions whose
# working directory is here or in a worktree beside here, or whose name starts
# with this repository's scope and a hyphen, as close-out does. A missing or
# failing `claude` or `gh` is reported as unknown, never as an empty list.

usage() {
  grep '^#   ' "$0" | sed 's/^#  //'
  exit 1
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cmd="${1:-}"

# An inherited GIT_DIR and its kin must not answer for the cwd; see "Answered
# from where the script STANDS" below.
while IFS= read -r variable; do
  unset "$variable"
done < <(git rev-parse --local-env-vars)

# `reclaim --registered` walks the global llmctx.repo registry, read the way
# install-git-hooks.sh and close-out read it, and runs `reclaim` in each entry.
# It is handled before the main checkout is resolved below, so it also runs
# from outside any repository. An entry that is not a repository is named,
# never skipped silently: a partial sweep is a coverage gap.
if [[ "$cmd" == reclaim ]]; then
  reclaim_pass=() reclaim_registered=0
  for arg in "${@:2}"; do
    if [[ "$arg" == --registered ]]; then
      reclaim_registered=1
    else
      reclaim_pass+=("$arg")
    fi
  done
  if [[ "$reclaim_registered" -eq 1 ]]; then
    # shellcheck source=lib/accounts.sh
    source "$SCRIPT_DIR/lib/accounts.sh"
    reclaim_rc=0 reclaim_seen=""
    while IFS= read -r entry; do
      [[ -n "$entry" ]] || continue
      entry="$(llmctx_account_expand_dir "$entry")"
      if llmctx_path_unexpanded_tilde "$entry"; then
        echo "skip: $entry ($(llmctx_path_tilde_reason))"
        continue
      fi
      case $'\n'"$reclaim_seen"$'\n' in *$'\n'"$entry"$'\n'*) continue ;; esac
      reclaim_seen+="$entry"$'\n'
      # Absolute, and the top of a work tree itself: a directory merely INSIDE
      # some repository (a home dotfiles repo, a monorepo) would sweep that one.
      if [[ "$entry" != /* ]]; then
        echo "skip: $entry (not an absolute path)"
        continue
      fi
      if ! entry_top="$(git -C "$entry" rev-parse --show-toplevel 2>/dev/null)" ||
        [[ "$entry_top" != "$(cd "$entry" && pwd -P)" ]]; then
        echo "skip: $entry (not the top of a git work tree)"
        continue
      fi
      (cd "$entry" && "$SCRIPT_DIR/worktree.sh" reclaim ${reclaim_pass[@]+"${reclaim_pass[@]}"}) || reclaim_rc=1
      echo
    done < <(git config --global --includes --get-all llmctx.repo 2>/dev/null || true)
    [[ -n "$reclaim_seen" ]] || echo "reclaim: no llmctx.repo entries are registered" >&2
    exit "$reclaim_rc"
  fi
fi

# Where the MAIN checkout is. Every subcommand lays worktrees out beside it, so
# it is resolved once, here, and asserted rather than inferred.
#
# --show-toplevel is the work-tree assertion. Outside a repository and in a bare
# one it is fatal, and a bare `var=$(...)` is the form `set -e` tracks, so the
# script stops with git's own message and exit 128 instead of printing a path it
# invented. It is also the right answer wherever the tree we stand in IS the
# main checkout: the primary, any subdirectory of it, and a submodule's own
# checkout -- where the shared git dir is <outer>/.git/modules/<sub>, and
# `dirname` of it would have put the worktrees INSIDE the superproject's .git.
#
# A linked worktree is the one place --show-toplevel is wrong, because it names
# the worktree we are standing in. It is recognised the way build-adapters.sh
# and this repo's pre-commit.local recognise it: the per-worktree git dir and
# the shared one are different directories. Only then is the main checkout
# taken from the shared .git, and only when that directory is literally named
# ".git". A linked worktree of a submodule, or of a repository made with
# --separate-git-dir, has no checkout at `dirname`, so it is refused by name.
#
# Physical paths (pwd -P) throughout: git records worktrees as /private/var on
# macOS while $TMPDIR says /var, and `git worktree remove` matches the recorded
# spelling. --show-toplevel is already realpath'd by git; --git-common-dir is
# RELATIVE from the primary (".git", "../.git"), hence the cd. Each cd is its
# own bare assignment so a failure is visible to set -e, not swallowed inside a
# larger string.
#
# Answered from where the script STANDS, not from the environment. Git exports
# GIT_DIR and GIT_COMMON_DIR to every hook it runs, and a shell can carry one
# left over from an earlier plumbing command; rev-parse honours them over
# discovery from the cwd. With GIT_DIR naming some repository and the cwd a
# directory with no .git at all, --show-toplevel returned the cwd, the two git
# dirs compared equal, and this script laid worktrees out beside an unrelated
# directory and exited 0 (#94). The loop is the one tests/run.sh and
# build-adapters.sh use, for the same reason; it runs near the top of the
# script, before `reclaim --registered` probes its entries.
toplevel="$(git rev-parse --show-toplevel)"
git_dir="$(git rev-parse --git-dir)"
git_dir="$(cd "$git_dir" && pwd -P)"
common_dir="$(git rev-parse --git-common-dir)"
common_dir="$(cd "$common_dir" && pwd -P)"
if [[ "$git_dir" == "$common_dir" ]]; then
  root="$toplevel"
elif [[ "$(basename "$common_dir")" == .git ]]; then
  root="$(dirname "$common_dir")"
else
  cat >&2 <<EOF
worktree.sh: refusing to lay out worktrees from here.

  standing in:    $toplevel (a linked worktree)
  shared git dir: $common_dir

That directory is not a ".git" beside a checkout, so there is no main checkout
to put worktrees next to: this is a linked worktree of a submodule, or of a
repository created with --separate-git-dir. Run from the primary checkout.
EOF
  exit 1
fi
repo="$(basename "$root")"
wt_root="$(dirname "$root")/$repo-worktrees"

# Worktree parents were written "<repo>.worktrees" here while every repo-local
# helper and the rest of the estate used "<repo>-worktrees". The hyphen won, so
# new worktrees go there. The ones already on disk under the dot are still
# resolved for `path` and `rm`, which is what lets them drain instead of needing
# a migration: a worktree is short-lived, so the dot parents empty on their own.
wt_root_legacy="$(dirname "$root")/$repo.worktrees"

# Where an existing worktree for <slug> actually is: the hyphen, unless only the
# legacy dot copy is on disk.
wt_resolve() {
  if [ ! -e "$wt_root/$1" ] && [ -e "$wt_root_legacy/$1" ]; then
    echo "$wt_root_legacy/$1"
  else
    echo "$wt_root/$1"
  fi
}

# --- status -------------------------------------------------------------------

# Everything below reads; nothing writes outside the temp files it owns.

status_tmp() {
  mktemp "${TMPDIR:-/tmp}/llmctx-wt-status.XXXXXX"
}

# Which refs "landed" is measured against: every protected branch, local AND
# origin/, that actually exists. Local main is often behind origin/main, and
# `rev-list` is fatal on a ref that does not exist, so both are checked first.
# The list is read from the branch keys alone, as the branch rule reads it: a
# bad value in another key does not change what counts as landed (#382). Where
# those keys do not resolve, the library still reads the list (#484).
status_protected_refs() {
  local p
  STATUS_PROTECTED_REFS=()
  if ! llmctx_policy_protected_list "$root"; then
    echo "worktree.sh status: ${LLMCTX_POLICY_ERROR:-repository policy did not resolve}; measuring against $LLMCTX_PROTECTED_BRANCHES" >&2
  fi
  STATUS_PROTECTED="$LLMCTX_PROTECTED_BRANCHES"
  for p in $STATUS_PROTECTED; do
    if git -C "$root" show-ref --verify --quiet "refs/heads/$p"; then
      STATUS_PROTECTED_REFS+=("refs/heads/$p")
    fi
    if git -C "$root" show-ref --verify --quiet "refs/remotes/origin/$p"; then
      STATUS_PROTECTED_REFS+=("refs/remotes/origin/$p")
    fi
  done
}

# One gh call for the whole report, and three ways it can fail, each named:
# gh-missing (not installed), gh-failed (offline, no remote, not logged in:
# first stderr line kept), gh-truncated (as many rows as the limit, so a
# branch missing from the list proves nothing -- it is then looked up by name,
# see status_branch_facts). Under gh-missing and gh-failed a branch with no
# row is `unknown`, never `none`.
status_fetch_prs() {
  local limit=200
  STATUS_PR_SOURCE="gh"
  STATUS_PR_ERROR=""
  printf '[]\n' >"$STATUS_PRS"
  if ! command -v gh >/dev/null 2>&1; then
    STATUS_PR_SOURCE="gh-missing"
  elif ! (cd "$root" && gh pr list --state all --limit "$limit" \
    --json headRefName,number,state,headRefOid >"$STATUS_PRS" 2>"$STATUS_GH_ERR"); then
    STATUS_PR_SOURCE="gh-failed"
    STATUS_PR_ERROR="$(head -n 1 "$STATUS_GH_ERR")"
    printf '[]\n' >"$STATUS_PRS"
  elif ! jq -se 'length == 1 and (.[0] | type == "array")' "$STATUS_PRS" >/dev/null 2>&1; then
    STATUS_PR_SOURCE="gh-failed"
    STATUS_PR_ERROR="gh pr list did not return a JSON array"
    printf '[]\n' >"$STATUS_PRS"
  elif [[ "$(jq length "$STATUS_PRS")" -ge "$limit" ]]; then
    STATUS_PR_SOURCE="gh-truncated"
  fi
}

# Porcelain v1: column 1 is the index, column 2 the work tree, "??" untracked.
# A file can be in both columns, so staged + unstaged may exceed the total.
# Counted in awk: `wc -l` pads with spaces on macOS.
status_dirty_counts() {
  local porcelain
  # Explicit modes: a repository with status.showUntrackedFiles=no, or
  # submodules set to be ignored, would otherwise report a tree with work in
  # it as clean -- and `reclaim` removes clean trees.
  porcelain="$(git -C "$1" status --porcelain=v1 --untracked-files=normal --ignore-submodules=none 2>/dev/null || true)"
  read -r STATUS_DIRTY STATUS_STAGED STATUS_UNSTAGED STATUS_UNTRACKED < <(
    printf '%s\n' "$porcelain" | awk '
      NF == 0 { next }
      { total++ }
      /^\?\?/ { untracked++; next }
      substr($0, 1, 1) != " " { staged++ }
      substr($0, 2, 1) != " " { unstaged++ }
      END { print total + 0, staged + 0, unstaged + 0, untracked + 0 }'
  )
}

# Facts about one branch tip: commits past the protected refs, upstream state,
# the PR for the branch, and -- only when that PR has merged -- proof that this
# tip is what merged. Sets STATUS_F_* for the caller to emit.
status_branch_facts() {
  local branch="$1" tip="$2" up_short up_track counts pr_row prefix
  STATUS_F_AHEAD=null
  STATUS_F_UPSTREAM=none
  STATUS_F_UP_AHEAD=null
  STATUS_F_UP_BEHIND=null
  STATUS_F_PR_NUMBER=null
  STATUS_F_PR_STATE=unknown
  STATUS_F_PR_OID=""
  STATUS_F_PROOF=""
  STATUS_F_EXEMPT=false

  if [[ ${#STATUS_PROTECTED_REFS[@]} -gt 0 ]]; then
    STATUS_F_AHEAD="$(git -C "$root" rev-list --count "$tip" --not "${STATUS_PROTECTED_REFS[@]}")"
  fi

  [[ -n "$branch" ]] || return 0

  up_short="$(awk -F'\t' -v b="$branch" '$1 == b { print $3; exit }' "$STATUS_REFS")"
  up_track="$(awk -F'\t' -v b="$branch" '$1 == b { print $4; exit }' "$STATUS_REFS")"
  if [[ -z "$up_short" ]]; then
    STATUS_F_UPSTREAM=none
  elif [[ "$up_track" == "[gone]" ]]; then
    STATUS_F_UPSTREAM=gone
  else
    counts="$(git -C "$root" rev-list --left-right --count "$tip...$up_short" 2>/dev/null || printf '0\t0')"
    STATUS_F_UP_AHEAD="${counts%%[[:space:]]*}"
    STATUS_F_UP_BEHIND="${counts##*[[:space:]]}"
    if [[ "$STATUS_F_UP_AHEAD" -gt 0 && "$STATUS_F_UP_BEHIND" -gt 0 ]]; then
      STATUS_F_UPSTREAM=diverged
    elif [[ "$STATUS_F_UP_AHEAD" -gt 0 ]]; then
      STATUS_F_UPSTREAM=ahead
    elif [[ "$STATUS_F_UP_BEHIND" -gt 0 ]]; then
      STATUS_F_UPSTREAM=behind
    else
      STATUS_F_UPSTREAM=present
    fi
  fi

  # Several PRs can share a head branch over time; a merged one outranks an
  # open one, which outranks a closed one, because that is what the proof is for.
  pr_row="$(jq -c --arg b "$branch" "$STATUS_PR_PICK" "$STATUS_PRS")"
  # A list as long as the limit proves nothing about a branch missing from it,
  # so that branch is looked up by name -- one call per unlisted branch, which
  # in a repository with thousands of PRs is the few that matter rather than
  # the thousands that do not. The first run in such a repository showed every
  # older branch as UNKNOWN, which was honest and useless.
  pr_known="$STATUS_PR_SOURCE"
  if [[ -z "$pr_row" && "$STATUS_PR_SOURCE" == "gh-truncated" ]]; then
    if (cd "$root" && gh pr list --head "$branch" --state all --limit 20 --json headRefName,number,state,headRefOid >"$STATUS_PR_ONE" 2>/dev/null) &&
      jq -se 'length == 1 and (.[0] | type == "array")' "$STATUS_PR_ONE" >/dev/null 2>&1; then
      pr_row="$(jq -c --arg b "$branch" "$STATUS_PR_PICK" "$STATUS_PR_ONE")"
      pr_known="gh"
    fi
  fi
  if [[ -z "$pr_row" ]]; then
    if [[ "$pr_known" == "gh" ]]; then
      STATUS_F_PR_STATE=none
    else
      STATUS_F_PR_STATE=unknown
    fi
  else
    STATUS_F_PR_NUMBER="$(jq -r '.number' <<<"$pr_row")"
    STATUS_F_PR_STATE="$(jq -r '.state' <<<"$pr_row")"
    STATUS_F_PR_OID="$(jq -r '.headRefOid // ""' <<<"$pr_row")"
  fi

  if [[ "$STATUS_F_PR_STATE" == "MERGED" && -n "$STATUS_F_PR_OID" ]]; then
    if [[ "$tip" == "$STATUS_F_PR_OID" ]]; then
      STATUS_F_PROOF=merged-exact
    elif ! git -C "$root" cat-file -e "${STATUS_F_PR_OID}^{commit}" 2>/dev/null; then
      # The merged head was never fetched here; --is-ancestor would exit 128,
      # and calling that "diverged" would be a lie.
      STATUS_F_PROOF=unverifiable
    elif git -C "$root" merge-base --is-ancestor "$tip" "$STATUS_F_PR_OID" 2>/dev/null; then
      STATUS_F_PROOF=merged-ancestor
    else
      STATUS_F_PROOF=diverged
    fi
  fi

  while IFS= read -r prefix; do
    [[ -n "$prefix" ]] || continue
    case "$branch" in
      "$prefix"*) STATUS_F_EXEMPT=true ;;
    esac
  done <<<"$STATUS_EXEMPT"
}

# First match wins, ordered by what would be lost if the row were trusted.
# DIRTY outranks MERGED on purpose: "verify the worktree is clean" is step one
# of the cleanup ritual, and a MERGED headline on a dirty tree reads as "safe
# to remove".
status_headline() {
  local ahead="$1" pr_state="$2" exempt="$3" dirty="$4" proof="$5"
  if [[ "$ahead" != null && "$ahead" -gt 0 && "$pr_state" == none && "$exempt" == false ]]; then
    echo STRANDED
  elif [[ "$ahead" != null && "$ahead" -gt 0 && "$pr_state" == unknown ]]; then
    echo UNKNOWN
  elif [[ "$dirty" != null && "$dirty" -gt 0 ]]; then
    echo DIRTY
  elif [[ "$proof" == diverged ]]; then
    echo DIVERGED
  elif [[ "$pr_state" == MERGED || "$pr_state" == OPEN || "$pr_state" == CLOSED ]]; then
    echo "$pr_state"
  else
    echo "-"
  fi
}

# One compact JSON object per row, appended; the report is assembled with jq -s.
# shellcheck disable=SC2154  # STATUS_F_* are set by status_branch_facts
status_emit_row() {
  local kind="$1" path="$2" branch="$3" head="$4" dirty="$5" staged="$6" unstaged="$7" untracked="$8" prunable="$9" locked="${10}" headline
  headline="$(status_headline "$STATUS_F_AHEAD" "$STATUS_F_PR_STATE" "$STATUS_F_EXEMPT" "$dirty" "$STATUS_F_PROOF")"
  jq -cn \
    --arg kind "$kind" --arg path "$path" --arg branch "$branch" --arg head "$head" \
    --argjson ahead "$STATUS_F_AHEAD" \
    --argjson dirty "$dirty" --argjson staged "$staged" --argjson unstaged "$unstaged" --argjson untracked "$untracked" \
    --argjson prunable "$prunable" --argjson locked "$locked" \
    --arg upstream "$STATUS_F_UPSTREAM" --argjson upstreamAhead "$STATUS_F_UP_AHEAD" --argjson upstreamBehind "$STATUS_F_UP_BEHIND" \
    --argjson prNumber "$STATUS_F_PR_NUMBER" --arg prState "$STATUS_F_PR_STATE" --arg prHeadRefOid "$STATUS_F_PR_OID" \
    --arg mergeProof "$STATUS_F_PROOF" --argjson exempt "$STATUS_F_EXEMPT" --arg headline "$headline" \
    '{kind: $kind,
      headline: $headline,
      branch: (if $branch == "" then null else $branch end),
      path: (if $path == "" then null else $path end),
      head: $head,
      ahead: $ahead,
      dirty: $dirty, staged: $staged, unstaged: $unstaged, untracked: $untracked,
      prunable: $prunable, locked: $locked,
      upstream: $upstream, upstreamAhead: $upstreamAhead, upstreamBehind: $upstreamBehind,
      prNumber: $prNumber, prState: $prState,
      prHeadRefOid: (if $prHeadRefOid == "" then null else $prHeadRefOid end),
      mergeProof: (if $mergeProof == "" then null else $mergeProof end),
      exempt: $exempt}' >>"$STATUS_ROWS"
}

status_report() {
  local json="$1" wt_path wt_head wt_branch wt_locked wt_prunable line
  local b_name b_sha protected_json

  command -v jq >/dev/null 2>&1 || {
    echo "worktree.sh status: jq is required" >&2
    exit 2
  }
  # shellcheck source=lib/policy.sh
  source "$SCRIPT_DIR/lib/policy.sh"

  STATUS_ROWS="$(status_tmp)"
  STATUS_PRS="$(status_tmp)"
  STATUS_GH_ERR="$(status_tmp)"
  STATUS_REFS="$(status_tmp)"
  STATUS_SEEN="$(status_tmp)"
  STATUS_PR_ONE="$(status_tmp)"
  trap 'rm -f "$STATUS_ROWS" "$STATUS_PRS" "$STATUS_GH_ERR" "$STATUS_REFS" "$STATUS_SEEN" "$STATUS_PR_ONE"' EXIT
  # The one PR that speaks for a branch, from any list of PR rows.
  STATUS_PR_PICK='[.[] | select(.headRefName == $b)]
    | sort_by(if .state == "MERGED" then 0 elif .state == "OPEN" then 1 else 2 end)
    | .[0] // empty'

  status_protected_refs
  if [[ ${#STATUS_PROTECTED_REFS[@]} -eq 0 ]]; then
    echo "worktree.sh status: none of [$STATUS_PROTECTED] exists as a local or origin/ ref; commit counts are unknown" >&2
  fi
  # Policy is a property of the repository, read from the main checkout.
  # `// []` is right here (unlike repo-diff's scalar keys) because an absent
  # list and an empty list mean the same thing: nothing is exempt.
  STATUS_EXEMPT=""
  if [[ -f "$root/.llmctx.json" ]]; then
    STATUS_EXEMPT="$(jq -r '(.strandedExempt // []) | map(select(type == "string")) | .[]' "$root/.llmctx.json" 2>/dev/null || true)"
  fi
  status_fetch_prs
  git -C "$root" for-each-ref \
    --format='%(refname:short)%09%(objectname)%09%(upstream:short)%09%(upstream:track)' \
    refs/heads >"$STATUS_REFS"
  : >"$STATUS_SEEN"

  # Pass A: every worktree, including the primary. The trailing `echo` flushes
  # the last block even if git ever drops the blank line after it.
  wt_path="" wt_head="" wt_branch="" wt_locked=false wt_prunable=false
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) wt_path="${line#worktree }" ;;
      "HEAD "*) wt_head="${line#HEAD }" ;;
      "branch refs/heads/"*) wt_branch="${line#branch refs/heads/}" ;;
      detached) ;;
      locked*) wt_locked=true ;;
      prunable*) wt_prunable=true ;;
      "")
        if [[ -n "$wt_path" ]]; then
          if [[ -d "$wt_path" ]]; then
            status_dirty_counts "$wt_path"
          else
            wt_prunable=true
            STATUS_DIRTY=null STATUS_STAGED=null STATUS_UNSTAGED=null STATUS_UNTRACKED=null
          fi
          status_branch_facts "$wt_branch" "$wt_head"
          [[ -z "$wt_branch" ]] || printf '%s\n' "$wt_branch" >>"$STATUS_SEEN"
          status_emit_row worktree "$wt_path" "$wt_branch" "$wt_head" \
            "$STATUS_DIRTY" "$STATUS_STAGED" "$STATUS_UNSTAGED" "$STATUS_UNTRACKED" "$wt_prunable" "$wt_locked"
        fi
        wt_path="" wt_head="" wt_branch="" wt_locked=false wt_prunable=false
        ;;
    esac
  done < <(
    git -C "$root" worktree list --porcelain
    echo
  )

  # Pass B: branches with no worktree, listed only when they carry commits
  # not on a protected branch -- that is the state nothing else reports.
  # "Has a worktree" is decided by what pass A saw, not by for-each-ref's
  # %(worktreepath) atom, which is empty on at least one current git.
  while IFS=$'\t' read -r b_name b_sha _ _; do
    [[ -n "$b_name" ]] || continue
    if grep -Fxq -- "$b_name" "$STATUS_SEEN"; then continue; fi
    status_branch_facts "$b_name" "$b_sha"
    [[ "$STATUS_F_AHEAD" != null && "$STATUS_F_AHEAD" -gt 0 ]] || continue
    status_emit_row branch "" "$b_name" "$b_sha" null null null null false false
  done <"$STATUS_REFS"

  protected_json="$(printf '%s\n' $STATUS_PROTECTED | jq -R . | jq -s .)"
  if [[ "$json" -eq 1 ]]; then
    jq -s --arg repository "$root" --arg prSource "$STATUS_PR_SOURCE" --arg prError "$STATUS_PR_ERROR" \
      --argjson protectedBranches "$protected_json" \
      '{repository: $repository,
        protectedBranches: $protectedBranches,
        prSource: $prSource,
        prError: (if $prError == "" then null else $prError end),
        worktrees: [.[] | select(.kind == "worktree")],
        branches: [.[] | select(.kind == "branch")]}' "$STATUS_ROWS"
    return 0
  fi

  printf '%-9s %-40s %5s %5s %-9s %-13s %-16s %s\n' STATE BRANCH AHEAD DIRTY UPSTREAM PR PROOF PATH
  jq -r '[.headline,
          (.branch // "(detached)"),
          (.ahead // "?"),
          (if .dirty == null then "-" else .dirty end),
          .upstream,
          (if .prNumber == null then .prState else "\(.prState) #\(.prNumber)" end),
          (.mergeProof // "-"),
          (.path // "(no worktree)")] | @tsv' "$STATUS_ROWS" |
    while IFS=$'\t' read -r c1 c2 c3 c4 c5 c6 c7 c8; do
      printf '%-9s %-40s %5s %5s %-9s %-13s %-16s %s\n' "$c1" "$c2" "$c3" "$c4" "$c5" "$c6" "$c7" "$c8"
    done
  printf 'measured against: %s' "$STATUS_PROTECTED"
  if [[ "$STATUS_PR_SOURCE" == "gh" ]]; then
    printf '; pr source: gh\n'
  elif [[ -n "$STATUS_PR_ERROR" ]]; then
    printf '; pr source: %s (%s) -- PR column is unknown, not none\n' "$STATUS_PR_SOURCE" "$STATUS_PR_ERROR"
  else
    printf '; pr source: %s -- PR column is unknown, not none\n' "$STATUS_PR_SOURCE"
  fi
}

# --- reclaim ------------------------------------------------------------------

# Rebuildable build and dependency folders. A folder is deleted only when its
# name is here AND git confirms it ignored AND it holds no tracked file.
RECLAIM_DIRS=(node_modules .next .open-next .turbo .venv)

# The working directory of every process we can see, physical paths, one per
# line, into $1. /proc on Linux; `lsof -d cwd` on macOS, which sees this user's
# processes. Fails when neither is available, or when the list does not hold
# this script's own working directory -- an lsof that errored, a /proc mounted
# with hidepid -- and the caller then treats every worktree as possibly in use.
# Not seen: other users' processes, and files a process holds open (`lsof +D`
# over a node_modules is too slow to run per worktree).
reclaim_live_cwds() {
  local out="$1" p lsof_bin
  : >"$out"
  if [[ -L /proc/self/cwd ]]; then
    for p in /proc/[0-9]*; do
      readlink "$p/cwd" 2>/dev/null || true
    done >"$out"
  elif lsof_bin="$(command -v lsof || { [[ -x /usr/sbin/lsof ]] && echo /usr/sbin/lsof; })"; then
    # /usr/sbin is where macOS keeps it, and a minimal PATH often lacks it.
    RECLAIM_LIVE_SOURCE=lsof
    { "$lsof_bin" -n -P -w -d cwd -Fn 2>/dev/null || true; } | sed -n 's/^n//p' >"$out"
  else
    return 1
  fi
  P="$(pwd -P)" awk '$0 == ENVIRON["P"] { found = 1; exit } END { exit !found }' "$out"
}

# ENVIRON, not -v: awk -v interprets backslash escapes in the value. lsof
# escapes a backslash, and under LC_ALL=C any non-ASCII byte, in the paths it
# prints, so a worktree path holding either cannot be matched against its
# list and is taken to be in use.
reclaim_in_use() { # reclaim_in_use <path> <cwds-file>
  if [[ "${RECLAIM_LIVE_SOURCE:-}" == lsof ]] &&
    P="$1" LC_ALL=C awk 'BEGIN { exit !(ENVIRON["P"] ~ /[\\]|[^ -~]/) }'; then
    return 0
  fi
  P="$1" awk '$0 == ENVIRON["P"] || index($0, ENVIRON["P"] "/") == 1 { found = 1; exit } END { exit !found }' "$2"
}

# Idle: nothing tracked or unignored changed within <days>, and neither HEAD
# nor the reflog moved. The index is not consulted: `git status`, which
# `status` runs, rewrites it to refresh stat data. Ignored files are excluded
# by construction, so a rebuilt node_modules does not count as activity.
reclaim_idle() { # reclaim_idle <path> <days>
  local gitdir recent
  gitdir="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)" || return 1
  recent="$(find "$gitdir/HEAD" "$gitdir/logs/HEAD" -mtime "-$2" -print 2>/dev/null | head -n 1 || true)"
  [[ -z "$recent" ]] || return 1
  # ./ prefix: a file named "-name" must not read as a find primary. The guard
  # on $#: with no paths, GNU find would search "." -- the whole node_modules.
  # shellcheck disable=SC2016  # expanded by the inner sh, not here
  recent="$(cd "$1" && git ls-files -z -c -o --exclude-standard |
    xargs -0 sh -c 'd=$1; shift; for f do set -- "$@" "./$f"; shift; done
      [ "$#" -gt 0 ] || exit 0
      find "$@" -prune -mtime "-$d" -print 2>/dev/null' reclaim-idle "$2" |
    head -n 1 || true)"
  [[ -z "$recent" ]]
}

reclaim_kb() { # size of each path in KiB, summed
  [[ "$#" -gt 0 ]] || {
    echo 0
    return
  }
  du -sk -- "$@" 2>/dev/null | awk '{ s += $1 } END { print s + 0 }'
}

reclaim_human() { # KiB -> 512K, 1.4M, 2.1G
  awk -v k="$1" 'BEGIN {
    if (k >= 1048576) printf "%.1fG", k / 1048576
    else if (k >= 1024) printf "%.1fM", k / 1024
    else printf "%dK", k }'
}

# The folders under <path> that may go, as relative paths in RECLAIM_STRIP, and
# the ones named like them that may not, with the reason, in RECLAIM_REFUSED.
reclaim_strip_candidates() {
  local path="$1" dir rel name top
  local -a find_names=()
  RECLAIM_STRIP=() RECLAIM_REFUSED=()
  # Compared with git's own answer for the worktree, not with the recorded
  # path: on a case-insensitive disk the two can differ in case.
  top="$(git -C "$path" rev-parse --show-toplevel 2>/dev/null)" || return 0
  for name in "${RECLAIM_DIRS[@]}"; do
    find_names+=(-o -name "$name")
  done
  while IFS= read -r -d '' dir; do
    rel="${dir#"$path"/}"
    # A folder inside a nested work tree (an agent worktree under an ignored
    # .claude/worktrees/) belongs to that tree, which has its own row.
    if [[ "$(git -C "$(dirname "$dir")" rev-parse --show-toplevel 2>/dev/null)" != "$top" ]]; then
      continue
    elif ! git -C "$path" check-ignore -q -- "$rel" 2>/dev/null; then
      RECLAIM_REFUSED+=("$rel: not ignored")
    elif [[ -n "$(git -C "$path" ls-files -- "$rel" | head -n 1)" ]]; then
      RECLAIM_REFUSED+=("$rel: holds tracked files")
    elif [[ -n "$(find "$dir" -name .git -print 2>/dev/null | head -n 1)" ]]; then
      # An editable VCS install (pip's <venv>/src) or a clone: not rebuildable.
      RECLAIM_REFUSED+=("$rel: holds a git repository")
    else
      RECLAIM_STRIP+=("$rel")
    fi
  done < <(find "$path" -name .git -prune -o -type d \( "${find_names[@]:1}" \) -prune -print0)
}

# Ignored paths outside RECLAIM_DIRS, which `git worktree remove` deletes with
# the tree: a .env.local, a local database. Named in the row, at most three,
# so a dry run shows them before --apply takes them. RECLAIM_NESTED is the
# first ignored path, build folders included, holding a `.git` -- a
# repository or worktree of its own, whose
# uncommitted work would go with the tree (an agent worktree under an ignored
# .claude/worktrees/), so the caller refuses the removal.
reclaim_ignored_extra() {
  local rel name n=0 skip
  RECLAIM_EXTRA="" RECLAIM_NESTED=""
  while IFS= read -r -d '' rel; do
    skip=0
    for name in "${RECLAIM_DIRS[@]}"; do
      case "/$rel" in */"$name" | */"$name"/*) skip=1 ;; esac
    done
    # Build folders too: an editable install under .venv/src is a repository,
    # and removal takes it as surely as a .env.local.
    if [[ -z "$RECLAIM_NESTED" && -n "$(find "$1/$rel" -name .git -print 2>/dev/null | head -n 1)" ]]; then
      RECLAIM_NESTED="${rel%/}"
    fi
    [[ "$skip" -eq 0 ]] || continue
    n=$((n + 1))
    [[ "$n" -gt 3 ]] || RECLAIM_EXTRA="${RECLAIM_EXTRA:+$RECLAIM_EXTRA, }${rel%/}"
  done < <(git -C "$1" ls-files -z -o -i --exclude-standard --directory 2>/dev/null)
  [[ "$n" -le 3 ]] || RECLAIM_EXTRA="$RECLAIM_EXTRA and $((n - 3)) more"
}

# The report is read once, at the start, and a run can take minutes. Just
# before a row is acted on, its tree is read again: a file written since, or a
# process that has moved in, stops it. `git worktree remove` cannot be relied
# on for this -- its own clean check honours status.showUntrackedFiles.
reclaim_changed() { # reclaim_changed <path> <days>: sets RECLAIM_CHANGED when it has
  RECLAIM_CHANGED=""
  status_dirty_counts "$1"
  if [[ "$STATUS_DIRTY" != 0 ]]; then
    RECLAIM_CHANGED="dirty since the report was read: $STATUS_DIRTY uncommitted or untracked"
  elif ! reclaim_live_cwds "$RECLAIM_CWDS"; then
    RECLAIM_CHANGED="cannot check for live processes"
  elif reclaim_in_use "$1" "$RECLAIM_CWDS"; then
    RECLAIM_CHANGED="in use since the report was read"
  elif ! reclaim_idle "$1" "$2"; then
    # A thread that committed and ended its turn mid-run (#311).
    RECLAIM_CHANGED="touched since the report was read"
  fi
  [[ -n "$RECLAIM_CHANGED" ]]
}

# The folder a removed worktree sat in. The shared <repo>-worktrees folder is
# left alone. Any other -- an agent's per-task folder, as Codex makes them --
# is deleted with rmdir when nothing is left in it, which cannot delete
# anything; otherwise what is left is counted for the row, and kept.
reclaim_tidy_parent() {
  local parent n
  RECLAIM_PARENT_NOTE=""
  parent="$(dirname "$1")"
  [[ "$parent" != "$wt_root" && "$parent" != "$wt_root_legacy" && -d "$parent" ]] || return 0
  # Never fatal: the removal before it has happened, and its row and the
  # rest of the run must still be reported.
  n="$(find "$parent" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l | tr -d ' ')" || true
  if [[ "$n" -eq 0 ]]; then
    if rmdir "$parent" 2>/dev/null; then
      RECLAIM_PARENT_NOTE="empty folder $parent removed"
    else
      RECLAIM_PARENT_NOTE="empty folder $parent kept: rmdir refused"
    fi
  elif [[ "$n" -eq 1 ]]; then
    RECLAIM_PARENT_NOTE="1 entry left in $parent"
  else
    RECLAIM_PARENT_NOTE="$n entries left in $parent"
  fi
}

reclaim_row() { # ACTION SIZE BRANCH NOTE, then the path
  printf '%-8s %7s  %-40s %s\n         %s\n' "$1" "$2" "$3" "$4" "$5"
}

reclaim_report() {
  local apply="$1" days="$2" status_json live=1
  local path branch ahead dirty locked prunable proof pr_state pr_number
  local action note kb total_kb=0 lock_reason is_protected nested failed=0

  command -v jq >/dev/null 2>&1 || {
    echo "worktree.sh reclaim: jq is required" >&2
    exit 2
  }
  status_json="$(status_report 1)"
  # The list status measured against, asked through the library's one
  # membership test (#484). Status ran in a subshell, so the library is
  # sourced here too.
  # shellcheck source=lib/policy.sh
  source "$SCRIPT_DIR/lib/policy.sh"
  LLMCTX_PROTECTED_BRANCHES="$(jq -r '.protectedBranches | join(" ")' <<<"$status_json")"
  # Globals, not locals: the EXIT trap runs after this function has returned.
  RECLAIM_CWDS="$(status_tmp)"
  RECLAIM_ERR="$(status_tmp)"
  trap 'rm -f "$RECLAIM_CWDS" "$RECLAIM_ERR"' EXIT
  reclaim_live_cwds "$RECLAIM_CWDS" || live=0

  if [[ "$apply" -eq 1 ]]; then
    echo "reclaim: $root (applying; idle = no change in $days days)"
  else
    echo "reclaim: $root (dry run, nothing changed; --apply to act; idle = no change in $days days)"
  fi
  [[ "$live" -eq 1 ]] || echo "reclaim: the process list could not be read (no /proc, no lsof, or lsof failed), so no worktree can be shown unused; every one is skipped"
  printf '%-8s %7s  %-40s %s\n' ACTION SIZE BRANCH NOTE

  while IFS=$'\x1f' read -r path branch ahead dirty locked prunable proof pr_state pr_number; do
    # The main checkout, which git always lists first, is dropped by position
    # below and by path here.
    [[ "$path" != "$root" ]] || continue
    action=keep note="" kb=0
    is_protected=false
    if [[ -n "$branch" ]] && llmctx_policy_is_protected "$branch"; then is_protected=true; fi
    # First match wins, ordered by what would be lost if the row were acted on.
    if [[ "$prunable" == true || ! -d "$path" ]]; then
      action=skip note="directory missing; git worktree prune clears the record"
    elif [[ "$dirty" != 0 ]]; then
      action=skip note="dirty: $dirty uncommitted or untracked"
    elif [[ "$live" -eq 0 ]]; then
      action=skip note="cannot check for live processes"
    elif reclaim_in_use "$path" "$RECLAIM_CWDS"; then
      action=skip note="in use: a live process has its working directory here"
    elif [[ "$is_protected" == false && ("$proof" == merged-exact || "$proof" == merged-ancestor) ]] &&
      ! reclaim_idle "$path" "$days"; then
      # Merged, but touched lately. A quiet agent thread between turns has no
      # process to find (a Codex task does not), so time is the one signal
      # that holds for every agent (#311).
      note="merged as PR #$pr_number ($proof); active within $days days"
    elif [[ "$is_protected" == false && ("$proof" == merged-exact || "$proof" == merged-ancestor) ]]; then
      # `git worktree remove` takes everything under the tree, so a worktree
      # or repository nested inside it would go too, uncommitted work and all.
      reclaim_ignored_extra "$path"
      nested="$(P="$path/" jq -r 'first(.worktrees[].path | select(startswith(env.P))) // empty' <<<"$status_json")"
      if [[ -n "$(git -C "$path" ls-files -s 2>/dev/null | awk '$1 == "160000" { print; exit }')" ]]; then
        action=skip note="holds a submodule, which git worktree remove refuses"
      elif [[ -n "$nested" ]]; then
        action=skip note="holds the worktree $nested; deal with that first"
      elif [[ -n "$RECLAIM_NESTED" ]]; then
        action=skip note="holds a repository in ignored $RECLAIM_NESTED; deal with that first"
      else
        action=remove note="merged as PR #$pr_number ($proof)"
        [[ -z "$RECLAIM_EXTRA" ]] || note="$note; also deletes ignored $RECLAIM_EXTRA"
      fi
    elif ! reclaim_idle "$path" "$days"; then
      note="active within $days days"
    else
      # Idle and staying: only what can be rebuilt goes.
      reclaim_strip_candidates "$path"
      if [[ ${#RECLAIM_STRIP[@]} -gt 0 ]]; then
        action="strip"
        note="${RECLAIM_STRIP[*]}"
      fi
      if [[ ${#RECLAIM_REFUSED[@]} -gt 0 ]]; then
        note="${note:+$note; }kept ${RECLAIM_REFUSED[*]}"
      fi
      [[ -n "$note" ]] || note="idle; nothing to strip"
    fi
    if [[ "$action" == keep ]]; then
      if [[ "$is_protected" == true ]]; then
        note="protected branch; $note"
      elif [[ "$ahead" == null ]]; then
        note="no protected branch to measure against; $note"
      elif [[ "$ahead" != 0 && "$proof" != merged-exact && "$proof" != merged-ancestor ]]; then
        note="$ahead commits not landed${pr_number:+, PR #$pr_number $pr_state}; $note"
      fi
    fi

    case "$action" in
      remove)
        kb="$(reclaim_kb "$path")"
        if [[ "$apply" -eq 1 ]] && reclaim_changed "$path" "$days"; then
          action=skip kb=0 note="$RECLAIM_CHANGED"
        elif [[ "$apply" -eq 1 ]]; then
          lock_reason=""
          if [[ "$locked" == true ]]; then
            lock_reason="$(git -C "$root" worktree list --porcelain | P="$path" awk '
              $0 == "worktree " ENVIRON["P"] { f = 1; next } /^worktree / { f = 0 }
              f && /^locked/ { sub(/^locked ?/, ""); print; exit }')"
            git -C "$root" worktree unlock "$path"
          fi
          if git -C "$root" worktree remove "$path" 2>"$RECLAIM_ERR"; then
            action=removed
            if [[ -n "$branch" ]]; then
              if git -C "$root" branch -d "$branch" >/dev/null 2>"$RECLAIM_ERR"; then
                note="$note; branch deleted"
              else
                note="$note; branch kept: git branch -d refused"
              fi
            fi
            reclaim_tidy_parent "$path"
            [[ -z "$RECLAIM_PARENT_NOTE" ]] || note="$note; $RECLAIM_PARENT_NOTE"
          else
            action=failed kb=0 failed=1
            note="git worktree remove: $(head -n 1 "$RECLAIM_ERR")"
            if [[ "$locked" == true ]]; then
              git -C "$root" worktree lock ${lock_reason:+--reason "$lock_reason"} "$path" || true
            fi
          fi
        fi
        ;;
      strip)
        kb="$(cd "$path" && reclaim_kb "${RECLAIM_STRIP[@]}")"
        if [[ "$apply" -eq 1 ]] && reclaim_changed "$path" "$days"; then
          action=skip kb=0 note="$RECLAIM_CHANGED"
        elif [[ "$apply" -eq 1 ]]; then
          if (cd "$path" && rm -rf -- "${RECLAIM_STRIP[@]}"); then
            action=stripped
          else
            action=failed kb=0 failed=1
            note="could not delete: $note"
          fi
        fi
        ;;
    esac
    total_kb=$((total_kb + kb))
    if [[ "$kb" -gt 0 ]]; then
      reclaim_row "$action" "$(reclaim_human "$kb")" "${branch:-(detached)}" "$note" "$path"
    else
      reclaim_row "$action" - "${branch:-(detached)}" "$note" "$path"
    fi
  done < <(jq -r '.worktrees[1:][] | [.path, (.branch // ""), (.ahead | tostring),
      (.dirty | tostring), (.locked | tostring), (.prunable | tostring),
      (.mergeProof // ""), (.prState // ""), (.prNumber // "" | tostring)] | join("\u001f")' <<<"$status_json")

  if [[ "$apply" -eq 1 ]]; then
    echo "reclaimed: $(reclaim_human "$total_kb")"
  else
    echo "reclaimable: $(reclaim_human "$total_kb")"
  fi
  [[ "$failed" -eq 0 ]] || {
    echo "reclaim: at least one row failed; see above" >&2
    return 1
  }
}

# --- sweep --------------------------------------------------------------------

# One row per branch on origin, then the lines a caller may run. It reads and
# prints; it never deletes (#397). A DELETE row means every check held, and the
# line after the rows is `git push --force-with-lease=<branch>:<sha> origin
# :<branch>`: the lease is the tip the checks saw, so a push that lands after
# them makes the delete fail instead of removing new work. Running the line
# meets the irreversible gate as any remote branch deletion does.
#
# A branch is DELETE only when it is neither protected nor origin's default
# branch, the repository policy resolved, the newest pull request with that
# head is merged and the remote tip equals its headRefOid, the branch it merged
# into is still on origin, no open pull request has it as its head or its base, no local branch of that name exists here
# (`git branch -d` needs the remote ref, so the local branch goes first), and
# `gh pr list` answered in full. A pull request closed unmerged is reported and
# never listed for deletion.
sweep_report() {
  local limit=1000 tmpd prs gherr ls_err branch sha ref pr_number pr_state pr_oid pr_base based open_head protected p
  local lines=() problem="" reason action default_branch=
  command -v jq >/dev/null 2>&1 || {
    echo "worktree.sh sweep: jq is required" >&2
    exit 2
  }
  # shellcheck source=lib/policy.sh
  source "$SCRIPT_DIR/lib/policy.sh"
  tmpd="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-wt-sweep.XXXXXX")"
  prs="$tmpd/prs" gherr="$tmpd/gh-err" ls_err="$tmpd/ls-err"
  # A policy that does not resolve could be hiding a protected branch, so
  # nothing is listed for deletion until it does.
  if ! llmctx_policy_protected_list "$root"; then
    problem="the repository policy did not resolve (${LLMCTX_POLICY_ERROR:-no reason given})"
  fi
  printf '[]\n' >"$prs"
  if [[ -n "$problem" ]]; then
    :
  elif ! command -v gh >/dev/null 2>&1; then
    problem="gh is not installed"
  elif ! (cd "$root" && gh pr list --state all --limit "$limit" \
    --json headRefName,number,state,headRefOid,baseRefName >"$prs" 2>"$gherr"); then
    problem="gh pr list failed: $(head -n 1 "$gherr")"
  elif ! jq -se 'length == 1 and (.[0] | type == "array")' "$prs" >/dev/null 2>&1; then
    problem="gh pr list did not return a JSON array"
  elif [[ "$(jq length "$prs")" -ge "$limit" ]]; then
    problem="gh pr list returned $limit rows, so it may be truncated"
  fi
  [[ -z "$problem" ]] || printf '[]\n' >"$prs"

  if ! git -C "$root" ls-remote --heads origin >"$tmpd/heads" 2>"$ls_err"; then
    echo "worktree.sh sweep: could not list origin's branches: $(head -n 1 "$ls_err")" >&2
    rm -rf "$tmpd"
    return 1
  fi
  # GitHub refuses to delete the default branch; the sweep does not offer it.
  if git -C "$root" ls-remote --symref origin HEAD >"$tmpd/head" 2>/dev/null; then
    default_branch="$(sed -n 's|^ref: refs/heads/\(.*\)	HEAD$|\1|p' "$tmpd/head")"
  fi

  while IFS=$'\t' read -r sha ref; do
    branch="${ref#refs/heads/}"
    action=KEEP
    protected=0
    if llmctx_policy_is_protected "$branch"; then protected=1; fi
    pr_number="" pr_state="" pr_oid="" pr_base=""
    read -r pr_number pr_state pr_oid pr_base < <(jq -r --arg b "$branch" '
      [.[] | select(.headRefName == $b)] | max_by(.number) // empty
      | "\(.number) \(.state) \(.headRefOid) \(.baseRefName)"' "$prs") || true
    based="$(jq -r --arg b "$branch" '
      [.[] | select(.state == "OPEN" and .baseRefName == $b) | .number] | first // empty' "$prs")"
    # One head can have an open pull request into one base and a merged one
    # into another; any open one keeps the branch, whichever is newest.
    open_head="$(jq -r --arg b "$branch" '
      [.[] | select(.state == "OPEN" and .headRefName == $b) | .number] | first // empty' "$prs")"
    if [[ "$protected" -eq 1 ]]; then
      reason="protected branch"
    elif [[ "$branch" == "$default_branch" ]]; then
      reason="origin's default branch"
    elif [[ ! "$branch" =~ ^[A-Za-z0-9._/-]+$ ]]; then
      reason="the name needs shell quoting, so no line is printed for it"
    elif [[ -n "$problem" ]]; then
      reason="$problem"
    elif [[ -z "$pr_number" ]]; then
      reason="no pull request has this head"
    elif [[ -n "$open_head" ]]; then
      reason="pull request #$open_head is open"
    elif [[ "$pr_state" != MERGED ]]; then
      reason="pull request #$pr_number closed unmerged; the owner decides"
    elif [[ "$pr_oid" != "$sha" ]]; then
      reason="the tip moved after pull request #$pr_number merged"
    elif ! grep -qxF "refs/heads/$pr_base" < <(cut -f2 "$tmpd/heads"); then
      # A stack parent deleted without landing: this branch is then the only
      # one on origin that holds the work.
      reason="pull request #$pr_number merged into $pr_base, which is not on origin"
    elif [[ -n "$based" ]]; then
      reason="open pull request #$based is based on it"
    elif git -C "$root" show-ref --verify --quiet "refs/heads/$branch"; then
      reason="a local branch exists; delete it first with git branch -d $branch"
    else
      action=DELETE
      reason="pull request #$pr_number merged and the tip is what it merged"
      lines+=("git push --force-with-lease=$branch:$sha origin :$branch")
    fi
    printf '%-6s %s  %s\n' "$action" "$branch" "$reason"
  done <"$tmpd/heads"

  rm -rf "$tmpd"
  if [[ "${#lines[@]}" -gt 0 ]]; then
    echo
    echo "Nothing was deleted. To delete a branch above, run its line. The irreversible gate"
    echo "asks before it runs unless irreversiblePolicy is off; a plain terminal does not ask:"
    printf '%s\n' "${lines[@]}"
  fi
}

# --- session-name -------------------------------------------------------------

# The naming rules live in lib/session-name.sh, which the session-title hook
# also sources once installed (#333).
# shellcheck source=lib/session-name.sh
source "$SCRIPT_DIR/lib/session-name.sh"
session_scope() { llmctx_session_scope "$root"; }
session_name() { llmctx_session_name "$root" "$@"; } # session_name <branch> [<unit>]

# --- sessions -----------------------------------------------------------------

# Reads only. Three sources, each reported as unknown rather than empty when
# its tool is missing or fails: the live sessions (`claude agents --json`),
# this repository's worktrees (`worktree.sh status --json`) and, per unit, the
# ticket's state and its latest claim or handoff comment (the GitHub API, run
# from the main checkout so `{owner}/{repo}` resolves to this repository).
sessions_report() { # sessions_report <json:0|1>
  local json="$1" scope tmpd agents_src="claude" agents_err="" tickets_src="gh"
  local status_src="status" n issue state is_merged last comments asked=0 answered=0

  command -v jq >/dev/null 2>&1 || {
    echo "worktree.sh sessions: jq is required" >&2
    exit 2
  }
  scope="$(session_scope)"
  SESSIONS_TMP="$(mktemp -d "${TMPDIR:-/tmp}/worktree-sessions.XXXXXX")"
  trap 'rm -rf "$SESSIONS_TMP"' EXIT
  tmpd="$SESSIONS_TMP"

  if ! command -v claude >/dev/null 2>&1; then
    agents_src="claude-missing"
    echo '[]' >"$tmpd/agents"
  elif ! claude agents --json >"$tmpd/agents" 2>"$tmpd/agents.err" ||
    ! jq -se 'length == 1 and (.[0] | type == "array")' "$tmpd/agents" >/dev/null 2>&1; then
    agents_src="claude-failed"
    agents_err="$(head -n 1 "$tmpd/agents.err")"
    [[ -n "$agents_err" ]] || agents_err="claude agents --json did not return a JSON array"
    echo '[]' >"$tmpd/agents"
  fi

  if ! (cd "$root" && "$SCRIPT_DIR/worktree.sh" status --json >"$tmpd/status" 2>/dev/null) ||
    ! jq -e '.worktrees | type == "array"' "$tmpd/status" >/dev/null 2>&1; then
    status_src="status-failed"
    echo '{"worktrees": []}' >"$tmpd/status"
  fi

  # This repository's sessions: a working directory in the main checkout or a
  # worktree beside it, or a name that starts with the scope and a hyphen. A
  # duplicate's " (2)" is dropped before the name is read.
  jq --arg root "$root" --arg wtr "$wt_root" --arg wtl "$wt_root_legacy" \
    --arg scope "$scope" --slurpfile st "$tmpd/status" '
    ($st[0].worktrees // []) as $wts
    | [.[] | select(type == "object")
      | (.name // "") as $raw
      | ($raw | sub(" \\([0-9]+\\)$"; "")) as $name
      | (.cwd // "") as $cwd
      | ($cwd == $root or ($cwd | startswith($root + "/"))
         or ($cwd | startswith($wtr + "/")) or ($cwd | startswith($wtl + "/"))) as $here
      | ($scope != "" and ($name | startswith($scope + "-"))) as $scoped
      | select($here or $scoped)
      | ($name | ltrimstr($scope + "-") | split("-")[0] // "") as $first
      | (if $scoped and ($first | test("^([1-9][0-9]*|pr[1-9][0-9]*|b[1-9][0-9]*(w[1-9][0-9]*)?)$"))
         then $first else null end) as $unit
      | ([$wts[] | .path as $p | select($p == $cwd or ($cwd | startswith($p + "/")))]
         | sort_by(.path | length) | last) as $wt
      | {name: $raw, sessionId: (.sessionId // null), status: (.status // null), cwd: $cwd,
         conventional: $scoped, unit: $unit,
         ticket: (if $unit == null then null
                  else ($unit | capture("^(pr|b)?(?<n>[1-9][0-9]*)").n | tonumber) end),
         branch: ($wt.branch // null), worktree: ($wt.path // null),
         prState: ($wt.prState // null)}]' "$tmpd/agents" >"$tmpd/rows"

  # One lookup per ticket: its state, whether it is a merged PR, and, while it
  # is open, the first line of its latest claim or handoff comment. A failed
  # comment read is "?", which leaves the session unknown rather than active.
  : >"$tmpd/tickets"
  if ! command -v gh >/dev/null 2>&1; then
    tickets_src="gh-missing"
  else
    for n in $(jq -r '[.[].ticket | select(. != null)] | unique | .[]' "$tmpd/rows"); do
      asked=$((asked + 1))
      if issue="$(cd "$root" && gh api "repos/{owner}/{repo}/issues/$n" 2>/dev/null)" &&
        state="$(jq -er '.state | select(type == "string")' <<<"$issue" 2>/dev/null)"; then
        answered=$((answered + 1))
        is_merged="$(jq -r '.pull_request.merged_at != null' <<<"$issue")"
        last=""
        if [[ "$state" == open ]]; then
          if comments="$(cd "$root" && gh api --paginate "repos/{owner}/{repo}/issues/$n/comments" 2>/dev/null)"; then
            last="$(jq -r '.[]? | (.body // "") | (split("\n")[0] // "")
              | select(test("^(Claimed by|Grabbed|Handed off:)"))' <<<"$comments" | tail -n 1)"
          else
            last="?"
          fi
        fi
        jq -cn --argjson n "$n" --arg state "$state" --argjson merged "$is_merged" --arg last "$last" \
          '{n: $n, state: $state, merged: $merged, last: $last}' >>"$tmpd/tickets"
      else
        jq -cn --argjson n "$n" '{n: $n, state: "unknown", merged: false, last: ""}' >>"$tmpd/tickets"
      fi
    done
    # Every lookup failing is gh failing (signed out, offline), not N unknown
    # tickets, and is reported as such.
    [[ "$asked" -eq 0 || "$answered" -gt 0 ]] || tickets_src="gh-failed"
  fi

  jq -n --arg repo "$root" --arg scope "$scope" --arg asrc "$agents_src" --arg aerr "$agents_err" \
    --arg tsrc "$tickets_src" --arg wsrc "$status_src" --slurpfile rows "$tmpd/rows" --slurpfile tickets "$tmpd/tickets" '
    ($tickets | map({key: (.n | tostring), value: .}) | from_entries) as $t
    | {repository: $repo, scope: $scope,
       sessionSource: $asrc, sessionError: (if $aerr == "" then null else $aerr end),
       ticketSource: $tsrc, worktreeSource: $wsrc,
       sessions: ([$rows[0][]
         | ($t[(.ticket // 0) | tostring] // {state: "unknown", merged: false, last: ""}) as $k
         | . + {ticketState: (if .ticket == null then null
                              elif $k.merged then "merged" else $k.state end),
                state: (if (.conventional | not) then "unmatched"
                        elif .unit == null then "planning"
                        elif $k.state == "closed" or $k.merged or .prState == "MERGED" then "done"
                        elif $k.state != "open" or $k.last == "?" then "unknown"
                        elif .status == "idle" and ($k.last | startswith("Handed off:")) then "parked"
                        else "active" end)}
         | del(.conventional)]
         | sort_by(.state, .name))}' >"$tmpd/report"

  if [[ "$json" -eq 1 ]]; then
    cat "$tmpd/report"
    return
  fi
  jq -r '
    def pad($w): tostring | if length < $w then . + (" " * ($w - length)) else . end;
    (if .sessionSource != "claude"
     then "sessions: unknown (\(.sessionSource)\(if .sessionError then ": " + .sessionError else "" end))"
     else empty end),
    (if .ticketSource != "gh" then "tickets: unknown (\(.ticketSource))" else empty end),
    (if .worktreeSource != "status" then "worktrees: unknown (\(.worktreeSource))" else empty end),
    (if (.sessions | length) == 0 then "no sessions in this repository" else empty end),
    (.sessions[]
     | [(.state | pad(9)), (.name | pad(32)),
        ((if .ticket == null then "-"
          elif (.unit | test("^[0-9]")) then "#\(.ticket) \(.ticketState)"
          else "\(.unit) #\(.ticket) \(.ticketState)" end) | pad(20)),
        ((.branch // "-") | pad(32)), (.status // "-")] | join(" "))' "$tmpd/report"
}

case "$cmd" in
  new)
    branch="${2:?usage: worktree.sh new <branch> [start-point]}"
    slug="${branch//\//-}"
    path="$wt_root/$slug"
    mkdir -p "$wt_root"
    if git show-ref --verify --quiet "refs/heads/$branch"; then
      git worktree add "$path" "$branch"
    else
      start="${3:-HEAD}"
      if [[ "$#" -lt 3 ]]; then
        current="$(git symbolic-ref --quiet HEAD || true)"
        current="${current#refs/heads/}"
        # shellcheck source=lib/policy.sh
        source "$SCRIPT_DIR/lib/policy.sh"
        # Only the branch keys, so a bad value elsewhere in the policy file
        # cannot skip this check (#369); when they do not resolve, the library
        # still reads the list (#484), and this says so.
        if ! llmctx_policy_protected_list "$toplevel"; then
          [[ -z "$current" ]] ||
            echo "worktree.sh new: ${LLMCTX_POLICY_ERROR:-repository policy did not resolve}; treating $LLMCTX_PROTECTED_BRANCHES as protected" >&2
        fi
        protected_list="$LLMCTX_PROTECTED_BRANCHES"
        on_protected=0
        if [[ -n "$current" ]] && llmctx_policy_is_protected "$current"; then
          on_protected=1
          upstream="$(git for-each-ref --format='%(upstream)' "refs/heads/$current")"
          remote="$(git for-each-ref --format='%(upstream:remotename)' "refs/heads/$current")"
          remote_branch="$(git for-each-ref --format='%(upstream:remoteref)' "refs/heads/$current")"
          if [[ -n "$upstream" && -n "$remote" && -n "$remote_branch" ]]; then
            if ! git -c fetch.prune=false -c fetch.pruneTags=false fetch \
              --no-prune --no-tags --no-recurse-submodules \
              -- "$remote" "$remote_branch:$upstream" >/dev/null 2>&1; then
              echo "worktree.sh new: start point was not checked against the remote; using local HEAD." >&2
            elif git merge-base --is-ancestor HEAD "$upstream"; then
              # A commit ID avoids implicitly tracking the protected branch.
              start="$(git rev-parse --verify "$upstream^{commit}")"
            else
              echo "worktree.sh new: local $current has commits its upstream lacks; using local HEAD." >&2
            fi
          fi
        fi
        # The base is kept, but a branch that is not protected is the base a
        # reader least expects, so name it and the trunk to pass instead (#455).
        # The example must resolve: an upstream that exists, else a
        # remote-tracking ref of that name, else the bare name.
        head_short="$(git rev-parse --short --verify --quiet HEAD || true)"
        if [[ "$on_protected" -eq 0 && -n "$head_short" ]]; then
          trunk="" first=""
          for protected in $protected_list; do
            first="${first:-$protected}"
            candidate="$(git for-each-ref --format='%(upstream:short)' "refs/heads/$protected")"
            if [[ -n "$candidate" ]] && git rev-parse --verify --quiet "$candidate^{commit}" >/dev/null; then
              trunk="$candidate"
              break
            fi
          done
          if [[ -z "$trunk" ]]; then
            for protected in $protected_list; do
              trunk="$(git for-each-ref --count=1 --format='%(refname:short)' "refs/remotes/*/$protected")"
              if [[ -n "$trunk" ]]; then break; fi
            done
          fi
          trunk="${trunk:-$first}"
          echo "worktree.sh new: starting from ${current:-detached HEAD} at $head_short, which is not a protected branch; pass a start point (for example $trunk) to start from the trunk." >&2
        fi
      fi
      git worktree add -b "$branch" "$path" "$start"
    fi
    echo
    echo "worktree ready: $path"
    echo "next: cd \"$path\" and start the agent session there."
    ;;
  ls)
    git worktree list
    ;;
  path)
    branch="${2:?usage: worktree.sh path <branch>}"
    slug="${branch//\//-}"
    wt_resolve "$slug"
    ;;
  rm)
    branch="${2:?usage: worktree.sh rm <branch>}"
    slug="${branch//\//-}"
    path="$(wt_resolve "$slug")"
    git worktree remove "$path"
    echo "removed $path (branch \"$branch\" kept — git branch -d when merged)"
    ;;
  status)
    case "${2:-}" in
      "") status_report 0 ;;
      --json) status_report 1 ;;
      *) usage ;;
    esac
    ;;
  reclaim)
    reclaim_apply=0 reclaim_days=14
    set -- ${reclaim_pass[@]+"${reclaim_pass[@]}"}
    while [[ "$#" -gt 0 ]]; do
      case "$1" in
        --apply) reclaim_apply=1 ;;
        --idle-days)
          [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || {
            echo "worktree.sh reclaim: --idle-days needs a whole number of days, 1 or more" >&2
            exit 2
          }
          reclaim_days="$2"
          shift
          ;;
        *) usage ;;
      esac
      shift
    done
    reclaim_report "$reclaim_apply" "$reclaim_days"
    ;;
  sweep)
    [[ "$#" -eq 1 ]] || usage
    sweep_report
    ;;
  session-name)
    branch="" unit="" unit_set=0
    shift
    while [[ "$#" -gt 0 ]]; do
      case "$1" in
        --unit)
          [[ "$#" -ge 2 ]] || {
            echo "worktree.sh session-name: --unit needs a unit: <n>, pr<n>, b<n> or b<n>w<n>" >&2
            exit 2
          }
          [[ "$unit_set" -eq 0 ]] || {
            echo "worktree.sh session-name: takes one --unit, not \"$unit\" and \"$2\"" >&2
            exit 2
          }
          unit="$2" unit_set=1
          shift
          ;;
        -*)
          echo "worktree.sh session-name: does not take $1; usage: worktree.sh session-name [--unit <unit>] [<branch-or-text>]" >&2
          exit 2
          ;;
        *)
          [[ -z "$branch" ]] || {
            echo "worktree.sh session-name: takes one branch or text, not \"$branch\" and \"$1\"" >&2
            exit 2
          }
          branch="$1"
          ;;
      esac
      shift
    done
    if [[ "$unit_set" -eq 1 ]] && ! [[ "$unit" =~ ^([1-9][0-9]*|pr[1-9][0-9]*|b[1-9][0-9]*(w[1-9][0-9]*)?)$ ]]; then
      echo "worktree.sh session-name: \"$unit\" is not a unit; the unit must be <n>, pr<n>, b<n> or b<n>w<n>, each number without leading zeros" >&2
      exit 2
    fi
    if [[ -z "$branch" ]] && ! branch="$(git symbolic-ref --quiet --short HEAD)"; then
      echo "worktree.sh session-name: HEAD is detached, so there is no branch to name the session after; pass one: worktree.sh session-name ${unit:+--unit $unit }<branch-or-text>" >&2
      exit 1
    fi
    session_name "$branch" "$unit"
    ;;
  sessions)
    case "${2:-}" in
      "") sessions_report 0 ;;
      --json) sessions_report 1 ;;
      *) usage ;;
    esac
    ;;
  *)
    usage
    ;;
esac
