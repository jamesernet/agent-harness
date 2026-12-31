# Seams: what a signal means, and where it goes

Read by [start-a-session](SKILL.md) in step 2 (signal → seam, with the usual
case against) and step 3 (seam → destination, with what the hand-off carries).
A seam is a place where one kind of work wants to happen next; it is named by
evidence from step 1, never by taste.

## Signal → seam

| seam | signal in step 1 | the usual case against acting now |
|---|---|---|
| stranded work | `STRANDED`, `DIVERGED`, `UNKNOWN` with commits, or `DIRTY` (anything uncommitted; staged-and-never-committed is the case `git log` cannot show), from `worktree.sh status` | the work may be parked on purpose; pushing it makes a remote branch nobody asked for, and committing an unfinished skill to "save" it ships it under `install --bundle all` |
| ticket hygiene | open issues with no label; `ready` issues untouched for weeks | labelling is not shipping; a `ready` whose premise moved needs re-verifying before anyone grabs it |
| grabbable work | `ready` issues with no assignee, whose premise still holds | the session may be better spent on a seam above it; one grab is one session, so three grabbable issues are not one afternoon |
| a decision to walk | an open `ADR-NNN:` issue, or a decision ticket, still carrying `ready` | a decision ticket closes with a decision, not with work; labelling it `ready` invites someone to do the expensive half by default |
| merge queue | a PR the queue's step 1 sorts as `conflicted`, `stacked child`, `held` or `behind`, each needing something other than a review; or one ready but unmerged (step 1, probe 3) | a held PR is held for a reason recorded on it; read its last comment before touching it |
| blocked on access or a key | an issue naming credentials, account access or a server apply; `env check` failing on a secret *name* | the agent must not hold the credential, so the deliverable is the exact ask to a person, not the unblock |
| sensitive-code review | a PR the queue's step 1 sorts as `reviewable` that touches `bin/claude-hooks/`, `bin/git-hooks/`, `bin/lib/policy.sh`, `claude/settings.json` or `install*`. Every other bucket is excluded: a draft, a head its author's reviewer has, a head already judged, a branch that must be merged forward or updated first | the author's own session reviewing the author's own guard is how a fix lands wrong one door over; the reviewer must be fresh |
| policy and doc drift | `repo diff` reports `STALE`, `MISSING` or `CONFLICT`; a doc names a path that is not there | a declared `OVERRIDE` is a position the repo took; a checker a mature repo must ignore is a checker nobody reads |

## Where each signal comes from

A seam reads its signal from the skill or command that owns it, so this file
holds no second copy of anyone's rules.

| seam | owner of the signal |
|---|---|
| stranded work | `worktree.sh status`, beside the agent-harness command named in your tool adapter, or the repository's own helper; its merge proof is the source |
| ticket hygiene, grabbable work, a decision to walk | this skill's own three tracker buckets (step 1, probe 2); the ready label's name comes from the repository's AGENTS.md or `docs/agents/triage-labels.md` |
| merge queue, sensitive-code review | [review-merge-queue](../review-merge-queue/) step 1's buckets; only the paths and "ready but unmerged" are this skill's |
| blocked on access or a key | this skill's own reading of the issue and `env check` |
| policy and doc drift | `repo diff` |

## Seam → destination

| seam | destination | what the hand-off carries |
|---|---|---|
| stranded work, with a ticket or PR | push, behind the one yes; then a handoff comment on the ticket in the [handoff](../handoff/) shape | the `status` row, verbatim |
| stranded work, no ticket | [to-issues](../to-issues/) for the work's own ticket — or an explicit "abandoned" note, so abandoning is a decision rather than a disk event | the row, and which of the two |
| ticket hygiene | [triage](../triage/) | the bucket (unlabelled, suspect) and the issue numbers |
| a decision to walk | [interview-me](../interview-me/) on the issue, then the decision as a comment | the issue, and step 2's case against |
| merge queue, `conflicted` or `held` | the PR's author. If this session's account opened it, offer to resume the fix in that branch's worktree; otherwise report its status in one line, naming what it waits on and whose it is | PR number, bucket, the last blocking comment |
| merge queue, ready but unmerged | under `review-and-merge`, the merge, behind the one yes, by [review-merge-queue](../review-merge-queue/) step 4's `review-and-merge` bullet applied to the verdict already at the head: no new review, required CI green on that head, never a PR the queue's step 1 treats as marked (opened by this session's account, with the marker line). A pending CI is waited for, as in step 4. Where the head does not contain the base's tip, tested as step 4's merged-tree check opens, that check must pass next. Then step 4's merge check, immediately before `gh pr merge`: re-read the PR's comments; if a `DO-NOT-MERGE` is open or a merge hold stands, do not merge. The one yes that picked this seam was given before the owner saw it, so it does not count: show the owner the verdict or the hold, name the current head, and wait for a yes given after that. The merge is pinned with `--match-head-commit` to the head read at that check, as step 4 says. A PR that fails the CI or marker checks gets a one-line report naming the check it failed; every ready PR under `hold` or `queue` gets a one-line report that it is ready, with its verdict, once that merged-tree check passes where it applies, saying that it ran and passed where it ran, and is not merged from here; one under a standing merge hold is reported as under that hold instead, with each hold's reason and its `Agent:` line, as [review-merge-queue](../review-merge-queue/) step 1 says | PR number, the head the verdict names, the resolved `mergePolicy` |
| merge queue, any other bucket | [review-merge-queue](../review-merge-queue/), which triages the queue first and briefs one fresh reviewer per reviewable PR, then whatever `mergePolicy` says — `hold` stops at the review, `review-and-merge` merges on a clean verdict after CI, `queue` hands off; a stacked child is retargeted with `gh pr edit <n> --base <trunk>` *between* the two merges | PR number, `mergeStateStatus`, the last blocking comment, the resolved `mergePolicy` |
| grabbable work | [grab](../grab/) `<issue>` — one worktree per issue; several → a list of named sessions to open, sessions started in the background with `claude --bg -n "<name>"`, or the managed `implementer` agent | issue numbers; never more than one per session |
| blocked on access or a key | a comment on the issue stating the exact action a person must take | the ask, the account, the path |
| sensitive-code review | a fresh `reviewer` agent, never the authoring session, briefed per [BRIEF](../review-merge-queue/BRIEF.md); report its verdict and stop. Not `/code-review` in the authoring session, and not the [review-merge-queue](../review-merge-queue/) skill itself, which goes on to act on `mergePolicy`: a request to review is not a request to merge | PR number and the paths touched |
| architecture (nudge) | [improve-codebase-architecture](../improve-codebase-architecture/) | the module or seam the nudge named, if any |
| ux (nudge) | [review-product-ux](../review-product-ux/) | the running URL |
| docs (nudge), or policy drift | [audit-docs-drift](../audit-docs-drift/); the agent-harness `repo diff` remediation for policy findings | the `repo diff` findings, by id |
| nothing qualifies | one line saying so, then stop | — |

## Nudge → seam

`/start-a-session <nudge>` jumps step 2 to one seam. Step 1 still runs in
full. Where a nudge covers several seams, step 2 names only those, and step 3
still asks.

| nudge | seams it narrows to |
|---|---|
| `tickets` | ticket hygiene, grabbable work, a decision to walk — the three tracker seams; step 3 offers whichever of them step 1 found evidence for |
| `merge-queue` | merge queue, sensitive-code review |
| `architecture` | architecture (the nudge's own seam); stranded work is still named if step 1 found it |
| `ux` | ux (the nudge's own seam) |
| `docs` | policy and doc drift |

## What a seam is not

- A count. "Twelve open issues" is a number; "three `ready` issues nobody has
  touched since the premise changed" is a seam.
- A wish. If no row in step 1 supports it, it is not proposed, however good it
  sounds.
- A batch. Several grabbable issues are several sessions, not one session's
  to-do list.
