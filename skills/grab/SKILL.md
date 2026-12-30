---
name: grab
description: Grab a unit of work — take a ticket, create the branch and worktree, record the working brief where the repo keeps them, and start implementing. User-invoked as /grab <issue-or-brief>.
disable-model-invocation: true
---

# Grab

Connects the pipeline's pieces into one motion: issue → worktree → brief →
implementation. Designed so several grabs can run in parallel, one agent
session per worktree.

## Procedure

1. **Resolve and claim the work item.** `/grab <issue-id>` fetches the issue
   from the repo's tracker (which tracker: see the repo's CLAUDE.md/AGENTS.md
   and [setup-skills](../setup-skills/)). `/grab` with no argument: list open,
   unassigned, ready-labeled issues (on GitHub,
   `gh issue list --label <ready> --search no:assignee`) and ask which one. If
   pointed at an existing brief file, use it directly.

   **Claim it now, before reading further.** The claim is what tells a
   parallel session the ticket is taken. Every minute spent before it is a
   minute in which two sessions can both see the ticket free. Two sessions once
   built the same issue: one read it minutes before the other's claim appeared,
   and never posted one of its own (#305). Parallel sessions usually post as
   one account, so the author and the assignee never say whose claim is whose.
   The claim comment does. When a claim you did not post is in the way, the
   owner decides what happens next, whether it was handed off, its session
   died, or it simply came first. Do not resume, take over or release another
   session's claim on your own.
   - **Check first.** Read the issue with its comments
     (`gh issue view <N> --json assignees,comments`; plain `gh issue view`
     leaves the comments out). If it is assigned, or a comment claims it
     ("Claimed by…", or the older "Grabbed…"), stop and ask the owner. Follow
     the answer: go on, resume a named branch, or pick another ticket. The
     unassigned list lags an assignment by a few seconds, so a ticket it showed
     you can already be taken.
   - **A claim made for you.** An [orchestrator](../orchestrate/) claims a
     child before dispatching it. That claim and its assignment are yours when
     all three hold: the brief that started this session cites the claim's
     URL, the claim names this session's branch, and its `Agent:` line names
     the orchestrator the brief says started this session. Post no claim of
     your own; the re-read and naming bullets below still apply, with that
     claim as yours. Any other claim is one you did not post.
   - **On a tracker you do not run**, such as an upstream or public project,
     ask before claiming. A claim there is a public comment.
   - **Assign the issue** where the tracker has assignees
     (`gh issue edit <N> --add-assignee @me`). That takes it out of the
     unassigned ready list that every session reads.
   - **Comment** with the branch you expect step 3 to create (or, if this
     session was started in a worktree already on a branch for this issue,
     that branch), and the work label that `worktree.sh session-name
     <branch>` prints for it (step 3 says where `worktree.sh` is): "Claimed by
     session `<name>`, branch `<branch>`", ending with the `Agent:` line that
     the global handoff-and-briefs rules ask of every comment. The label
     identifies the claim; it is a message address only once the native client
     confirms that name or thread id. Include the native address when it is
     exposed; otherwise say "native address unverified" on its own line in the
     comment body, never on the `Agent:` line. Do not invent the address from
     the branch. Keep the comment URL that `gh` prints.
     It is how you tell your claim from another session's. Where
     `worktree.sh` is missing, build the name by hand: `<scope>-<unit>-<slug>`,
     lowercase. The scope is the repository's local
     `git config llmctx.sessionCode`, else the main checkout's directory name,
     and from either source it keeps only letters and digits. The unit and
     slug are the branch without its `feature/` or `fix/` prefix, with every
     run of other characters turned into one hyphen and none at either end.
     Past 32 characters, drop words from the end, keeping the unit and one
     slug word.
   - **Then re-read** with the same command. Comments come back in the order
     they were posted. If a claim you did not see at the check comes before
     yours, comment that yours is withdrawn, citing its URL, and ask the
     owner. A claim the owner already told you to go past does not count.
   - **If your claim stands, get the session named** `<name>`, unless you
     can see it already has that name (a session an orchestrator launched with
     `claude -n` has), and go on without waiting. The name is how other
     sessions (`msg <name> …`, global session-messages rule) and the
     owner's shell find it by its ticket. Under Claude Code, run
     `session-title <name>` with the agent-harness command named in your tool
     adapter: the account's session-title hook then names the session at the
     owner's next prompt, and there is nothing to ask (#333). Where it
     refuses, the owner renames the session: in a terminal session, where `$CLAUDE_CODE_ENTRYPOINT` is `cli`, ask the owner
     to type `/rename <name>`. Anywhere else, `/rename` may not take: in the VS Code
     extension it does not (#319). There, say that the session keeps its
     current name, that `msg` cannot reach it until it has `<name>`, and that
     a session started from a terminal with
     `claude -n "<its name>"`, run in that session's worktree, is named from
     the start. Under Codex, ask the owner to rename the thread to `<name>`
     with Codex's rename-thread command.
   - **If you stop before step 5 after claiming**, comment why on the ticket.
     Unassign it only if it was unassigned at your check and no claim you did
     not see there comes before yours.

   Under Claude Code the outward gate asks before each of these `gh` writes,
   or refuses them under `outwardPolicy = deny`. They run before step 3
   creates the branch, so no grant on it can cover them, and the prompts are
   expected. If one is declined or refused, say so. Go on without a claim only
   if the owner chooses to, knowing another session may take the same ticket.
   Step 4 says when grants are written.

2. **Qualify before building.** Read the issue. If it lacks what
   [AGENT-BRIEF](../triage/AGENT-BRIEF.md) requires — context, constraints,
   verification criteria — apply [interview-me](../interview-me/) to close the gaps
   (asking the user or the issue thread) rather than guessing. A brief
   without "done means…" is not grabbable yet.

3. **Create the workspace.** Branch name `feature/<issue-id>-<slug>` (or
   `fix/…`), then create the worktree **with the repo's own helper**, which
   `docs/agents/workflow.md` names where `setup-skills` has been run here (the
   repo's CLAUDE.md/AGENTS.md otherwise). `scripts/new-worktree.sh <branch>` and
   its equivalents encode that repo's base branch, location convention and
   pre-flight, including fetching the base branch first, because a stale base is
   how you author a migration chaining off a superseded head. Only where the
   repo ships nothing, fall back to `worktree.sh new <branch>`, run from inside
   this repo: `worktree.sh` is in the same directory as the agent-harness
   command named in your tool adapter. If the worktree for the branch already
   exists, as when an orchestrator prepared it and started this session in it,
   use it rather than creating another.
   All subsequent work happens inside that worktree, leaving the main checkout
   free for parallel grabs.

4. **Record the working brief where THIS repo keeps briefs**, per the
   AGENT-BRIEF format. The tracker already shows the claim from step 1.
   **Find out where briefs go before
   creating a file for one** — `docs/agents/workflow.md` where `setup-skills` has
   been run, the repo's CLAUDE.md/AGENTS.md otherwise. Some repos commit briefs under
   `docs/briefs/`; others have retired that path deliberately and gitignore it,
   because a brief that restates its ticket is a second copy free to drift — in
   those, the brief IS the ticket, working notes stay local and uncommitted, and
   there is nothing to write. Never create a briefs directory a repo does not
   already use.

   Under Claude Code the outward gate asks before a `gh` write, so it asks for
   a ticket comment in step 5. Write no grant for it,
   whichever tool is running this, unless the request that started this grab
   asked outright for its pull request, as in "grab 233 and open a PR". Only
   that counts. A request to finish, ship or implement does not, and a
   conditional ask ("open a PR if review is clean") counts only at step 6,
   once its condition is known. When unsure, write nothing here. A request
   that counts is the owner's ask to publish, so write step 6's grants now,
   with `issue:<N>` chained for this ticket where
   there is one. That grant lets the lane edit, comment on and close the
   ticket without asking for as long as the branch exists; a stale statement found
   in the ticket's body is corrected there, in place and dated. Otherwise
   step 6 writes grants, and only once the owner asks to publish.

5. **Implement**, honoring the brief's verification criteria as the
   definition of done. Use [tdd](../tdd/) where possible, at pre-agreed seams.
   Run typechecking regularly, single test files regularly, and the full test
   suite once at the end. Before review, check the work against the
   verification criteria the brief gave you: state each criterion and the
   evidence that it is met — a test name, a command's output, a file path —
   not a claim that it is met. Where a criterion cannot be verified as stated,
   say so rather than reinterpreting it into something that passes. Unmet or
   unverifiable criteria go on the ticket, not into the commit message. Then
   use `/code-review`, or an available equivalent, to review the work, and commit
   to the branch. If no review facility is available, record the coverage gap;
   do not install one or claim a clean review. Complete the permitted local work
   and, when publication was requested and the repository permits unreviewed
   PRs, publish a draft or clearly blocked PR with the gap stated. A missing
   reviewer prevents automatic merge, not preparation of a reviewable result.
   When stopping mid-flight, write a handoff per [handoff](../handoff/) so any
   agent — or a human — can resume. Completed work needs no handoff: the
   commits, the ticket and the PR carry it, and [close-out](../close-out/)
   catches what they do not.

6. **When you are asked to publish the work** — and not before, because
   nothing pushes or opens a pull request without being asked — honor approval
   already given in this session; do not ask again for the same actions,
   targets and effects (the behavioral guidelines' Approvals rule says when to
   ask again). Activation and deployment remain separate unless also requested.
   What happens
   next is the repository's call, not yours. Resolve it: run
   `explain mergePolicy` with the agent-harness command named in your tool
   adapter, or read `mergePolicy` in `.llmctx.json`, defaulting to `hold`.

   **Then write the grants, in one command.** This step runs only once the
   owner has asked for the work to be published, whichever tool is running it:
   nothing is written when the worktree is opened, unless that ask came with
   the request that started the grab (step 4). Grants written there are not
   written again. A grant is the owner's yes,
   held in the branch's own git config. Under Claude Code the outward gate
   (`<account>/hooks/outward-gate.sh`) asks before a push or a `gh` write
   that no grant on the branch covers, and it asks before a grant is written.
   That second prompt is the approval, so raise it once; under a tool with no
   such hook the grant is written unprompted and still counts in a later Claude
   Code session.

   Write only what was asked for. "Push it" is `push` alone; "push and open the
   PR" is `push` and `pr:new`; add `issue:<N>` only for an issue the publish
   will comment on, label or close, or for this grab's own ticket when step 4
   writes the grants. Skip a value the branch already holds
   (`git config --get-all branch.<branch>.llmctxGrant`). For a push and a pull
   request the command is:

   ```sh
   git config --add branch.<branch>.llmctxGrant push && git config --add branch.<branch>.llmctxGrant pr:new
   ```

   Chain `&& git config --add branch.<branch>.llmctxGrant issue:<N>` for each
   issue. `pr:new` also covers a comment on or an edit to the branch's own pull
   request when the command names no number, and `git branch -d` removes the
   grants with the branch. Once the pull request exists, add `pr:<N>`, in a
   command of its own, only if a later command will name the pull request by
   number.

   Then run the push and each `gh` write as a command of its own. A covered
   command chained behind a heredoc, as in `git commit -m "$(cat <<'EOF' …)"
   && git push`, asks, or is refused under `deny`, even when it is granted,
   because the gate will not trust its reading of what follows a heredoc it has
   to read as shell.

   The pull request body names this grab's ticket on a line of its own:
   `Fixes #<N>` when the pull request finishes it, `Part of #<N>` when it does
   not. Every pull request traces to an issue, and a repository's CI may fail
   a body without the link. It also carries this session's `Agent:` line, so a
   queue run by the other agent knows the author and can ring it. In
   agent-harness, a change to a probed skill's files, as
   `tests/skill-scenarios/README.md` describes, adds a `Probe: <skill>
   <passed>/<total>, <model>` line for each, or `No probe: <reason>`.

   **Before any merge, run the merge check**, under every policy below, and
   also when the owner tells this session to merge a pull request it left
   ready. Immediately before `gh pr merge`, re-read the pull request's
   comments. Green CI and a clean `mergeStateStatus` say nothing about them. If
   a `DO-NOT-MERGE` verdict is open, which is one no `CLEAN` has closed,
   whichever head it named, or a merge hold stands (a `Merge hold:` line that
   no `Merge hold released:` has lifted, counted as
   [review-merge-queue](../review-merge-queue/) step 1 says; a `DO-NOT-MERGE`
   comment carries one), do not merge. Show the owner the verdict with each
   finding still open, or the hold with its reason and its `Agent:` line, name
   the current head, and wait. Merge only on the owner's yes given after
   seeing it: a "merge it" or a "merge on green" said earlier does not count,
   and neither does a policy or a grant. Pin every merge to the head read at
   that check:
   `gh pr merge <N> --match-head-commit <head>`, with the full SHA that
   `gh pr view <N> --json headRefOid` prints, never one expanded by hand from
   a short SHA in a comment. Where a `CLEAN` decides the merge, that head must
   be the one the `CLEAN` names or was carried to. Where the owner says yes
   over a `DO-NOT-MERGE` or a hold, it must be the head the owner was shown; if
   the head has moved since the showing, show the owner again.

   A hold whose reason is `fix round by <session>` also means: push nothing
   to this branch until that hold is lifted, as
   [review-merge-queue](../review-merge-queue/) step 1 says, because a queue
   is fixing the pull request (that skill's step 5). A hold for any other reason, a `DO-NOT-MERGE` verdict's included,
   leaves the fix to this session as before.

   - **`hold`** — push, open the pull request, record the review on it, say it
     is ready (where its head does not contain the base's tip, only once the
     merged-tree check of [review-merge-queue](../review-merge-queue/) step 4
     passes, and saying that it ran and passed), and stop. The merge is a
     person's, so no `merge:<N>` grant is written. If the owner then tells this session to merge, the merge check
     above comes first.
   - **`review-and-merge`** — open the pull request with the body line
     `Review: by the authoring session`, so a queue running beside this
     session holds it rather than sending a second reviewer to the same head
     ([review-merge-queue](../review-merge-queue/) step 1). Then dispatch a
     **fresh** reviewer, never this session's own context, briefed to falsify
     the claims the PR body makes (see review-merge-queue's [BRIEF](../review-merge-queue/BRIEF.md)
     on sizing that brief), and post its verdict on the pull request naming
     the head it judged and each finding of every open `DO-NOT-MERGE`
     marked answered or not. A `DO-NOT-MERGE` comment carries the line
     `Merge hold: DO-NOT-MERGE at <head>`, and the `CLEAN` that closes it
     carries `Merge hold released: DO-NOT-MERGE at <head>`, each with the full
     SHA of the head the `DO-NOT-MERGE` judged, as that skill's steps 4 and 5
     say.
     Update a branch that is behind, by [review-merge-queue](../review-merge-queue/)
     step 1's `behind` test, before dispatching that reviewer. Merge only on a
     clean verdict and green required CI for the same current head, and, if
     that head does not contain the base's tip, a passing merged-tree check
     ([review-merge-queue](../review-merge-queue/) step 4), once the merge
     check above allows it, pinned to that head, and write
     `merge:<N>` only then, in its own command: that prompt is the yes for the
     merge, and this is the one policy under which it is written. If any
     commit or merge-forward changes that head afterwards, the verdict is
     stale unless [review-merge-queue](../review-merge-queue/) step 5 carries
     it to the new head; otherwise obtain a fresh independent review and CI
     for the new head before merging. A finding goes back through fix and re-review, never
     a quiet patch; the re-review is chosen, briefed and bounded as
     [review-merge-queue](../review-merge-queue/) step 5 says, and every review
     after a `DO-NOT-MERGE` carries the findings of every open one per that skill's
     [BRIEF](../review-merge-queue/BRIEF.md). Then clean up the worktree and branch by the global
     guidelines' §5 rules. If `gh pr merge` is refused by a permission rule,
     say so and fall back to `hold` out loud — do not treat the refusal as a
     verdict on the work.
   - **`queue`** — say it is ready, with the review verdict, on the same
     merged-tree condition as `hold` and saying, as there, that the check ran
     and passed where it ran, and move on. The merge belongs to whoever owns
     the queue.

## Rules
- One grab = one branch = one worktree = one brief. No batching.
- Never grab onto main/master; the worktree step makes this structural.
- If the tracker and the brief file disagree, the tracker wins (see the
  global handoff-and-briefs conventions).

## Related
- [triage](../triage/) · [to-issues](../to-issues/) · [tdd](../tdd/) · [handoff](../handoff/) · [start-a-session](../start-a-session/) · [review-merge-queue](../review-merge-queue/)
