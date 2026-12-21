#!/usr/bin/env bash
set -euo pipefail

# Claude Code PreToolUse hook: "branch before you build".
#
# Installed by bin/build-adapters.sh into `hooks/` inside EVERY registered Claude
# account directory, and referenced from claude/settings.json through the
# {{CLAUDE_CONFIG_DIR}} placeholder. This header used to name ~/.claude/hooks
# specifically, which is wrong in every copy but one — the whole point of the
# accounts model is that each config dir gets its own, so no account depends on
# another's directory surviving. Lives here as a real script rather than
# an escaped one-liner inside settings.json so it can be read, shellcheck'd and
# tested — the previous inline version was four levels of JSON escaping deep,
# which made the most security-relevant code in the repo the only code the
# linter could not see.
#
# POLICY, not enforcement. The rule is documented in
# rules/behavioral-guidelines.md §5; this hook is one of several backstops, and
# how hard it pushes is a per-repo decision:
#
#   git config llmctx.branchPolicy off      silent; no check at all
#   git config llmctx.branchPolicy remind   remind once per session, then allow   [default]
#   git config llmctx.branchPolicy ask      confirm on every edit/commit
#   git config llmctx.branchPolicy deny     block outright
#
# Repo-local config beats global automatically (git config precedence), so:
#   git config --global llmctx.branchPolicy remind   # your default everywhere
#   git config llmctx.branchPolicy deny              # strict, in this repo only
#
# Why `remind` is the default rather than `deny`: a hard block on main is right
# for a client repo with a real review process, and wrong for a personal repo
# that legitimately has one branch. A guard that is wrong half the time gets
# disabled entirely, and then it protects nothing. Defaulting to a reminder
# keeps the norm visible everywhere while leaving `deny` available where it
# genuinely applies. A committed `client` repository profile defaults to `deny`.
#
# Which branches count as protected is configurable too:
#   git config llmctx.protectedBranches "main master release"

# Any unexpected failure must ALLOW, never block. A broken guard that wedges
# every edit is worse than no guard: it trains you to remove it.
trap 'exit 0' ERR

command -v jq >/dev/null 2>&1 || exit 0

input="$(cat)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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

tool="$(printf '%s' "$input" | jq -r '.tool_name // ""')"

# Only mutating tools are in scope. This deliberately re-checks the tool name
# rather than trusting the `matcher` in settings.json to be correct: matchers
# get widened over time, and a guard that blocks Read the moment someone adds a
# tool to that regex is a guard that gets deleted.
case "$tool" in
  Edit | Write | NotebookEdit | Bash) ;;
  *) exit 0 ;;
esac

if [[ "$tool" == "Bash" ]]; then
  cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // ""')"
fi

# SCOPE BY WHAT IS BEING CHANGED, NOT BY WHERE THE SESSION HAPPENS TO STAND.
#
# This used to resolve the repository from the process cwd and judge that
# repository's branch, whatever the tool was actually touching. Two false
# denials followed, both hard blocks under `deny`, and neither action broke the
# rule:
#
#   - an Edit to a file in /tmp, which is not in any git repository at all
#   - `git push` to a DIFFERENT repository, from a feature branch
#
# both denied because an unrelated repository the session was cd'ed into had
# main checked out. That is how a guard earns its bypass — and the bypass
# disables the guard you actually wanted.
#
# So resolve the repository from the target: the file being written, or the
# directory a `git -C` names. Falling back to cwd is right for a bare `git
# commit`, which really does act on the session's repository.
scope_dir=""
case "$tool" in
  Edit | Write | NotebookEdit)
    target="$(printf '%s' "$input" | jq -r '.tool_input.file_path // ""')"
    if [[ -n "$target" ]]; then
      [[ "$target" == /* ]] || target="$(printf '%s' "$input" | jq -r '.cwd // "."')/$target"
      # A new file's parent may not exist yet — walk up to the deepest ancestor
      # that does, so `git -C` has somewhere real to stand.
      scope_dir="$(dirname "$target")"
      while [[ ! -d "$scope_dir" && "$scope_dir" != "/" && "$scope_dir" != "." ]]; do
        scope_dir="$(dirname "$scope_dir")"
      done
    fi
    ;;
  Bash)
    # Which directory the command acts on is bin/lib/target.sh's job: a
    # `git -C`, else the last statement-initial `cd`, with one level of
    # same-command variable lookup. The reasoning, and the measured bugs behind
    # the current form, live there with the code they explain.
    cd_dir="$(llmctx_target_from_command "$cmd")"

    # A relative cd is relative to the session, so resolve it from there. The
    # library returns what was written and leaves this to the caller, because
    # the payload cwd is the only cwd this hook may trust.
    case "$cd_dir" in
      "" | /*) ;;
      *) cd_dir="$(printf '%s' "$input" | jq -r '.cwd // "."')/$cd_dir" ;;
    esac

    # This hook needs somewhere real for `git -C` to stand, so a path that does
    # not exist falls through to the session cwd. account-gate.sh wants the
    # opposite and canonicalises instead; that difference is why the library
    # does not decide existence.
    [[ -n "$cd_dir" && -d "$cd_dir" ]] && scope_dir="$cd_dir"
    ;;
esac

# Fall back to the cwd the HOOK PAYLOAD reports, not the process's own. They are
# normally the same, but depending on the process cwd made this untestable: the
# suite runs the hook from wherever the runner stands, so a `git commit` case
# silently resolved against the test repository instead of the session's and
# passed while doing nothing. Reading it from the payload makes the input
# complete, which is the only way a fixture can exercise it.
[[ -n "$scope_dir" ]] || scope_dir="$(printf '%s' "$input" | jq -r '.cwd // "."')"
[[ -d "$scope_dir" ]] || scope_dir="."

repo="$(git -C "$scope_dir" rev-parse --show-toplevel 2>/dev/null || true)"
# Not a git repository — a scratch file, a plan, global config. None of our
# business, and previously the single most common false denial.
[[ -n "$repo" ]] || exit 0
# Invalid policy must not wedge every edit. doctor/repo diff reports the error.
# Resolved from the keys that decide the branch rule, not through
# llmctx_policy_resolve: that one validates every key first, and this hook
# fails open on a non-zero return -- so a misspelt mergePolicy, which no hook
# reads, used to switch this gate off in a `client` repository (#323).
llmctx_policy_resolve_branch "$repo" || exit 0
policy="$LLMCTX_BRANCH_POLICY"
[[ "$policy" == "off" ]] && exit 0

# The full symbolic ref works before the first commit and does not become
# heads/main when a tag or remote also uses main. Detached HEAD has no branch.
branch="$(git -C "$repo" symbolic-ref HEAD 2>/dev/null || true)"
branch="${branch#refs/heads/}"
[[ -n "$branch" ]] || exit 0 # not a git repo, or detached HEAD

protected="$LLMCTX_PROTECTED_BRANCHES"
is_protected=0
for b in $protected; do
  [[ "$branch" == "$b" ]] && is_protected=1 && break
done
[[ "$is_protected" -eq 1 ]] || exit 0

# A merge, rebase, cherry-pick or bisect in progress legitimately edits files on
# the protected branch — that is what resolving a conflict IS. Worse, the advice
# this hook gives is actively wrong mid-operation: branching now would strand the
# in-flight merge. Stay out of the way until it finishes.
# `--absolute-git-dir`, not `--git-path .`. The latter answers RELATIVE to the
# process cwd — in a primary checkout it returns the literal `.git/.` — while
# the `-e` tests below run from wherever the session happens to stand, not from
# `$repo`. The exemption therefore applied only when the hook's own cwd was
# already the repository root: a session sitting in a sibling worktree, which is
# the normal arrangement here, got denied mid-merge on the very branch the merge
# has to happen on. Absolute also resolves to the PER-WORKTREE git dir, which is
# where MERGE_HEAD and the rebase directories actually live.
git_dir="$(git -C "$repo" rev-parse --absolute-git-dir 2>/dev/null || echo "$repo/.git")"
for state in MERGE_HEAD REBASE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-merge rebase-apply; do
  [[ -e "$git_dir/$state" ]] && exit 0
done

# For Bash, only git commit/push matter. Everything else on a protected branch
# is fine — reading, building, running tests, and `git checkout -b` itself,
# which must not be blocked or the suggested fix would be unreachable.
if [[ "$tool" == "Bash" ]]; then
  # Match `git commit`/`git push` only as a statement's verb (below). Plain
  # substring matching also fired on `echo "run git commit first"`, a heredoc
  # mentioning it, or `grep -r "git push" .` — and under `deny` every one of
  # those false positives is a hard block on an innocent command, which is how
  # a guard earns its removal.
  #
  # Global options between `git` and the subcommand are part of the spelling:
  # `git -C <dir> commit` is how an agent commits in another checkout, and
  # `-c <k=v>`, `--no-pager`, `--git-dir=<d>` and `--git-dir <d>` are ordinary.
  # The guard resolved `-C <dir>` as the TARGET for months (lib/target.sh) while
  # this matcher could not see the same spelling, so `git -C <dir> commit` on a
  # protected branch never reached the gate at all (#79). One fragment, defined
  # beside the target resolver in lib/target.sh and used by both greps below,
  # so the refspec check sees the same prefix the gate does -- and so the
  # sibling irreversible-gate hook can see it too, rather than growing a
  # third hand-rolled matcher.
  #
  # Known limit: a quoted `-c` value with a space, as in
  # `git -c "user.name=a b" commit`, gets no decision. Quotes are removed
  # before matching, so `b` reads as the subcommand, and the fragment takes one
  # word for `-c`'s value. The fragment is shared by every gate, so the fix
  # belongs to it, tracked in #413, and not to this hook alone (#451).
  git_opts="$LLMCTX_GIT_GLOBAL_OPTS_RE"
  # The subcommand must be the whole word: `commit-graph write` and
  # `commit-tree` are plumbing, not commits, and `\b` let `commit` match the
  # front of both (`-` is a word boundary). A bare `K=V` assignment is a
  # prefix the shell allows exactly as `env K=V` is, so it is one too.
  # The prefix group is lib/target.sh's, shared with irreversible-gate.sh.
  # The local copy accepted `sudo ` but not `sudo -u root `, so a wrapper flag
  # with its own value walked a commit on a protected branch straight past the
  # gate -- found by the review of #103, after the same gap had been fixed in
  # the resolver and, this morning, in the sibling hook.
  #
  # The command is read one statement at a time, through lib/target.sh's
  # statement reader, as the irreversible, outward and Codex gates read it
  # (#413). Matching the raw text at a place a command can start missed 15
  # spellings those gates caught: a subshell, a brace group, an `if` or loop
  # body, a function body, `!`, a continued line, `$( )` and backticks, a
  # quoted or backslashed `git`, `/usr/bin/git` and `op run --`. Quotes and
  # backslashes are spelling, so they are removed before the verb is matched,
  # and the verb must start the statement, behind the prefixes a shell allows:
  # `echo git commit` and `grep -r "git push" .` are echo's and grep's.
  # The reader splits at `(` even inside quotes, so text such as
  # `--body "run (git push) later"` reads as a push and asks, as it does at the
  # sibling gates.
  prefix_re="^[[:space:]]*${LLMCTX_CMD_PREFIX_RE}(([^[:space:]]*/)?op[[:space:]]+run[[:space:]]+--[[:space:]]+${LLMCTX_CMD_PREFIX_RE})?([^[:space:]]*/)?"
  git_re="${prefix_re}git[[:space:]]+${git_opts}"
  push_re="${git_re}push([[:space:]]|\$)"

  # Does this refspec land on a protected branch? The gate only reaches here
  # when the checked-out branch is protected, so `HEAD` and `@` land on one.
  # `+` is a forced update of the same ref. In `src:dst` the destination is
  # what lands. Git refuses `src:` as an invalid refspec; it is read as its
  # source, which errs toward asking. A bare `:` pushes every branch that
  # matches one on the remote, which includes a protected one. Git resolves
  # `heads/main` to `refs/heads/main`, and a glob refspec such as
  # `refs/heads/*:refs/heads/*` pushes every branch it matches, so a
  # destination is also read as a pattern.
  lands_on_protected() { # <refspec>
    local spec="${1#+}" dst b
    dst="$spec"
    case "$spec" in
      *:*)
        dst="${spec#*:}"
        [[ -n "$dst" ]] || dst="${spec%%:*}"
        ;;
    esac
    [[ -n "$dst" ]] || return 0
    case "$dst" in HEAD | @) return 0 ;; esac
    for b in $LLMCTX_PROTECTED_BRANCHES; do
      [[ "$dst" == "$b" || "$dst" == "heads/$b" || "$dst" == "refs/heads/$b" ]] && return 0
      # shellcheck disable=SC2053 # the destination is matched as a glob on purpose
      [[ "$dst" == *'*'* && "refs/heads/$b" == $dst ]] && return 0
    done
    return 1
  }

  violation=0
  while IFS= read -r raw; do
    [[ -n "${raw//[[:space:]]/}" ]] || continue
    st="$(printf '%s' "$raw" | tr -d '\\"'"'"'')"
    if printf '%s' "$st" | grep -qE "${git_re}commit([[:space:]]|\$)"; then
      violation=1
      break
    fi
    printf '%s' "$st" | grep -qE "$push_re" || continue

    # A push that NAMES only unprotected branches is not a trunk violation —
    # pushing `feature/x` from a checkout that happens to sit on main is the
    # normal way to publish work, and denying it was the second false block
    # this hook produced. A bare `git push` on a protected branch still pushes
    # the protected branch, and is still caught. The exemption covers that push
    # statement alone: a commit beside it in the same command is still a commit
    # on the protected branch.
    #
    # Every word after `push` is read (#451). This took the first word after
    # the remote with one `sed`, so a protected branch named second
    # (`feature/x main`), spelled `HEAD`, `@` or `+main`, or pushed by `--all`
    # or `--mirror` after the remote, passed with no decision, as did a push
    # whose `-o <value>` the `sed` read as the remote. If bash cannot find
    # `push` where grep did, the push asks. A refspec held in a variable or a
    # command substitution (`"$(git branch --show-current)"`) is not resolved
    # and names no protected branch here: a known limit, since asking on every
    # `$` would also ask on an ordinary push of a feature branch.
    if ! [[ "$st" =~ $push_re ]]; then
      violation=1
      break
    fi
    words=()
    read -r -a words <<<"${st:${#BASH_REMATCH[0]}}"
    remote="" refs=0 every=0 tags=0 lands=0 skip=0
    for w in ${words[@]+"${words[@]}"}; do
      if [[ "$skip" -eq 1 ]]; then
        skip=0
        continue
      fi
      case "$w" in
        '#'*) break ;; # a comment: the shell drops the rest of the line
        '>'* | '<'* | '&>'* | [0-9]'>'* | [0-9]'<'*)
          # A redirect is not a ref. One with no target attached takes the next word.
          case "$w" in *'>' | *'<') skip=1 ;; esac
          ;;
        # Git refuses each of these beside a refspec, so a form git accepts
        # also has no refspec and asks below anyway; this says why it asks.
        --all | --mirror | --branches) every=1 ;;
        --tags) tags=1 ;;
        # Options whose value is the next word, `-o` also at the end of a
        # cluster of push's valueless short options such as `-uo`. An attached
        # value (`-otopic=demo`) takes no next word.
        -o | --push-option | --receive-pack | --exec) skip=1 ;;
        -*) if [[ "$w" =~ ^-[46dfnquv]+o$ ]]; then skip=1; fi ;;
        *)
          # A redirect attached to a word (`main>/dev/null`) ends the word.
          case "$w" in
            *'>'* | *'<'*)
              case "$w" in *'>' | *'<') skip=1 ;; esac
              w="${w%%[<>]*}"
              ;;
          esac
          if [[ -z "$remote" ]]; then
            remote="$w"
          else
            refs=$((refs + 1))
            if lands_on_protected "$w"; then lands=1; fi
          fi
          ;;
      esac
    done
    # Refspecs that name only unprotected refs publish other work. `--tags`
    # with no refspec pushes tags and no branch.
    if [[ "$every" -eq 0 && "$lands" -eq 0 ]] && [[ "$refs" -gt 0 || "$tags" -eq 1 ]]; then
      continue
    fi
    violation=1
    break
  done <<<"$(llmctx_target_action_statements "$cmd")"
  [[ "$violation" -eq 1 ]] || exit 0
fi

# `remind`: fire once per (session, repo), then get out of the way. Keyed on the
# session_id Claude Code passes in, so a new session reminds again but a long
# one does not nag on every edit.
if [[ "$policy" == "remind" ]]; then
  session="$(printf '%s' "$input" | jq -r '.session_id // "nosession"')"
  marker_dir="${TMPDIR:-/tmp}/claude-branch-policy"
  # A filename KEY, not a digest. This was `shasum`, which is Perl's and absent
  # on a minimal Linux; there the substitution failed, the ERR trap exited 0,
  # and `remind` became `off` with nothing reporting it -- doctor's sha256 check
  # passes when EITHER tool exists, so it passed on exactly the host where this
  # broke (#56). cksum is POSIX and ships wherever sh does; a collision costs
  # one extra reminder, which is the right failure for a once-per-session mark.
  marker="$marker_dir/$(printf '%s|%s' "$session" "$repo" | cksum | cut -d' ' -f1)"
  mkdir -p "$marker_dir"
  # One marker per (session, repo), and sessions are never revisited — so
  # without this they accumulate indefinitely. Cheap, and keeps the hook from
  # slowly littering a directory nobody thinks to look at.
  find "$marker_dir" -type f -mtime +7 -delete 2>/dev/null || true
  [[ -e "$marker" ]] && exit 0
  : >"$marker"
fi

decision="ask"
[[ "$policy" == "deny" ]] && decision="deny"

# NAME THE CHECKOUT, NOT JUST THE BRANCH.
#
# The scoping above judges the checkout that owns the file or command, which
# under a worktree-per-session flow is routinely NOT the directory the session
# is standing in. A denial reading only `On protected branch "main"`, delivered
# to a session that can see it is on a feature branch, reads as a broken guard —
# and the documented reaction to a broken guard is the `off` line this very
# message suggests, which disables it for the whole repository. Saying which
# HEAD was read makes the denial checkable instead of unbelievable.
session_repo="$(git -C "$(printf '%s' "$input" | jq -r '.cwd // "."')" \
  rev-parse --show-toplevel 2>/dev/null || true)"
elsewhere=""
[[ -n "$session_repo" && "$session_repo" == "$repo" ]] ||
  elsewhere="
That branch was read from the checkout above, which is where this change lands.
It is not this session's directory${session_repo:+ ($session_repo)}.
"

reason="On protected branch \"$branch\" in $repo. The convention (behavioral-guidelines §5) is to branch first:

  git checkout -b feature/<short-description>
$elsewhere
If that checkout legitimately works on $branch, relax it there:
  git -C \"$repo\" config llmctx.branchPolicy off"

jq -n --arg d "$decision" --arg r "$reason" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
