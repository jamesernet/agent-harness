# Git workflow

**Never work directly on `main`/`master`.** Before starting changes in a repo, create a working branch from the current branch:

```
git checkout -b feature/<short-description>
```

A long-lived integration branch (e.g. `stage`) is fine too — the rule is simply that `main`/`master` stay clean until a change is ready to merge. Branch names should describe the work, not the date.

A backstop (remote branch protection, a pre-commit hook, or a tool-level guard) should enforce this; this rule is the intent. If a guard blocks you, branch first, then retry.

How hard the tool-level guard pushes is a per-repo decision: `off`, `remind` (once per session), `ask`, or `deny`. A committed `client` profile defaults to `deny`; the built-in and `personal` defaults are `remind`. A personal repo that legitimately lives on one branch can override the policy locally with `off`. **The rule above holds regardless of the setting** — the policy tunes the interruption, not the convention. A guard that is wrong half the time gets disabled entirely, and then it protects nothing.

**When parallel sessions may run against the same repo, worktree before you build.** git has one `HEAD` per working directory, so two sessions (agents or humans) sharing one checkout will land commits on whatever branch is checked out at that instant and tangle histories. Give each feature branch its own git worktree instead of switching branches in a shared checkout:

```
git worktree add -b feature/<short-description> ../<repo>-worktrees/<slug> <base>
```

Run one session per worktree; remove it (`git worktree remove`) once merged. Solo, single-session work may branch in the main checkout **unless the repo's own hooks refuse it** — check `.git/hooks/pre-commit`, `.githooks/pre-commit` and `core.hooksPath` before assuming, because a repo that enforces worktree-per-branch unconditionally will refuse the commit after you have done the work, not before. A repo may carry either location, both, or neither: the branch backstop installs into `.git/hooks/`, which is never cloned, while a scaffolded repo commits its own hook to `.githooks/`. **A missing `.githooks/` is not evidence that nothing will refuse the commit.** Running `repo diff .` with the agent-harness command named in your tool adapter answers the question directly. A repo may ship a helper (e.g. `scripts/new-worktree.sh`) that encodes its base branch and location convention; prefer it over the raw command above.

**Clean up completed work.** When you know a feature branch has been merged into
`main`, `master`, or the repo's integration branch (for example `stage`):

1. Verify the worktree is clean.
2. Prove the merge **in the way the repo's history allows**, then remove the linked
   worktree and delete the branch with `git branch -d`.

`git merge-base --is-ancestor <branch> <target>` is the proof only where merges preserve
commits. **Under squash merges it reports "not merged" for every correctly-merged
branch**, because what landed is a new commit with a different SHA. Where a repo ships a
pruning helper (e.g. `scripts/prune-worktrees.sh`), use it: the workable proof there is
matching the branch tip against the merged PR's `headRefOid`, which also catches commits
pushed after the merge.

**Across many worktrees, or every registered repository, use `worktree.sh reclaim`**,
which is in the same directory as the agent-harness command named in your tool adapter.
Run it from inside the repository, or pass `--registered` to walk every `llmctx.repo`
entry. It is a dry run unless given `--apply`. It removes a worktree only when all of
these hold: the worktree has no uncommitted or untracked file; its tip is what a merged
PR merged; no tracked or unignored file in it, nor its HEAD, has changed for
`--idle-days` (14 by default); no other
worktree or repository sits inside it; and no process it can see has its working
directory inside it. The idle period matters because an agent thread between turns, such
as a Codex task, has no process to see. The process check sees only this user's
processes, and not the files they hold open. Removal also deletes the worktree's ignored files, and the dry run
names any outside the build folders, such as a `.env.local`. The folder the worktree sat
in is removed if that leaves it empty, unless it is the shared `<repo>-worktrees`
folder; otherwise the row says what is left there. A locked worktree is unlocked to be
removed. A worktree that stays and has been idle loses only its ignored dependency and
build folders (`node_modules`, `.next`, `.open-next`, `.turbo`, `.venv`), and never one
that holds a git repository. It never uses `--force` or `-D`, and reports each worktree
it skips with the reason.

**That does not mean you are left with `git branch -D`.** `-d` checks *merged to its
upstream*, not only *merged to HEAD*, so a branch you **pushed** — whose remote-tracking
ref still points at the same commit — deletes cleanly with no force, warning that it was
merged to its upstream rather than to HEAD.

**That ref has to still exist, and the usual cleanup destroys it.**
`gh pr merge --delete-branch` removes the *remote* branch, so after the next
`fetch --prune` there is no upstream left to compare against and `-d` refuses again.
Measured against a scratch repo with a real remote and a real squash merge: pushed with
the ref intact **deletes**, never pushed **refuses**, pushed-then-remote-deleted
**refuses**. So `-d` is the case *before* cleanup rather than the usual case, and the
ORDER decides which one you are in — delete the local branch while its remote-tracking
ref is still there, or fall back to the helper's `headRefOid` proof, which does not care
either way.

`-D` is only reached for a branch that never left the machine, and there "merged" is not
a question git can answer at all — so it is still not the answer.

**A merged pull request leaves its remote branch behind, and `worktree.sh sweep` finds
it.** Run it from inside the repository: it lists every branch on `origin` with an action
and a reason, deletes nothing, and prints one line,
`git push --force-with-lease=<branch>:<sha> origin :<branch>`, for each branch whose
pull request merged at that exact tip, with no open pull request from or onto it.
**Delete the local branch first** (`git branch -d <branch>`): the branch is `KEEP`
while a local one exists, because the remote ref is what lets `-d` succeed. The sweep has no waiting
period, so a local branch for the same pull request on **another machine** loses that
ref once the line runs, and `-d` then refuses it there. The line meets the
irreversible gate, and it is run only on the owner's explicit request, as the end of
this section says.

**A stack merges parent-first, and the child does not follow on its own.** Where one
branch is based on another and both have PRs, merging the parent leaves the child still
based on a branch that is now in the trunk. Retarget it explicitly, between the two
merges. This example uses merge commits; a repository that requires squash merges
uses its squash method instead, then reconciles the child as described below:

```
gh pr merge <parent> --merge
gh pr edit  <child> --base <trunk>     # nothing does this for you
gh pr merge <child> --merge
```

The example shows only the retarget. Immediately before each `gh pr merge` in it, run
the merge check in `review-merge-queue` step 4: re-read the PR's comments, and if a
`DO-NOT-MERGE` is open or a merge hold stands, show the owner what stands, name the
current head, and merge only on a yes given after seeing it. Pin the merge with
`--match-head-commit` to the full `headRefOid` that `gh pr view <n> --json headRefOid`
returned at that check, never a short SHA expanded by hand.

Measured on 2026-09-24 against a real two-PR stack: the parent merged **without**
`--delete-branch`, per the rule above, and the child's base was unchanged afterwards;
`gh pr edit` moved it. Deleting the parent branch is said to retarget the child for you,
but that is the thing the rule above forbids, so it is not the route.

**A squash-merged parent needs its ancestry reconciled.** Retargeting alone can
leave an add/add conflict when the parent added a file the child edits, even
when the squash has exactly the parent's content ([#217](https://github.com/jamesernet/agent-harness/issues/217)).
From a clean child worktree:

1. Record the child's current tip with `git rev-parse HEAD`. Identify the exact
   parent tip that was merged and the resulting squash commit from the merged PR.
2. Require `git diff --exit-code <parent-tip> <squash-commit> --` to be empty.
   If it differs, stop this recipe and resolve the actual content differences.
3. Run `git merge --no-commit <squash-commit>`. For a conflict caused solely by a
   parent-added file edited by the child, inspect the file, then use
   `git checkout --ours -- <file>` and `git add -- <file>`. Do not select ours
   for every conflict without checking it.
4. Require `git diff --name-only --diff-filter=U` to be empty, then require
   `git diff --cached --exit-code <child-tip> --` to be empty. Commit the merge
   only after both checks pass: it records the squash ancestry while preserving
   the child's tree.
5. If trunk has advanced beyond that squash, merge the newer trunk normally and
   preserve its real changes. Run the required checks before any authorized push;
   push normally, with no force.

Merge the verified squash commit first, rather than resolving all conflicts
against the latest trunk as ours: later trunk changes may be real work. This
procedure was checked in a scratch repository with both the add/add conflict
and a later independent trunk change. See Git's [merge](https://git-scm.com/docs/git-merge)
and [checkout](https://git-scm.com/docs/git-checkout) manuals for the commands.

Say in the child's body that it is stacked, on what, and that its base retargets once the
parent lands. **The child's diff shows only its own commits**, so nothing in it signals
that it depends on unmerged work — which is the trap: it reads as self-contained, and can
be approved and merged out of order by a reviewer who never sees the dependency.

If the target branch is ambiguous, the worktree is dirty, or the merge cannot be proven
by a method that fits the repo's merge strategy, stop and ask. Never force-delete a
branch or delete a remote branch without an explicit request.
