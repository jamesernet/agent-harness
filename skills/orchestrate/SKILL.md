---
name: orchestrate
description: Coordinate a plan from one ledger comment on its parent issue. Use when work needs three or more child issues or PRs, more than one implementer at once, or a session resumes an existing plan ledger.
effort: xhigh
---

# Orchestrate

Keep the plan resumable from its parent issue alone. The ledger records state;
it grants no authority. Existing publication, delegation and merge policies
still apply.

## When work becomes a plan

Use this procedure when the work needs three or more child issues or PRs, or
more than one implementer running at once. Below that trigger, continue in the
current session unless resuming an existing ledger.

The ledger is a comment on the tracker, so it is a publication. Before its
first write, have the owner's authorization for it. On a tracker you do not
run, or without that authorization, ask before writing, and say where the
comment will go and that it is public if the tracker is.

With that authorization, in an ordinary session, write the ledger on the
parent issue **before asking** for a fresh session. Record every known child
and next action first. Then ask in one line, replacing N and X with the slice
count and parent issue number:

> This has become a plan of N slices. The ledger is on #X. Start `claude --agent orchestrator` on #X, or I can carry on at the current model.

Never switch or upgrade your own model. If the owner chooses the fresh session,
leave the ledger current and hand over there. If the owner declines, continue
on the current model under the same work-in-progress limit. A session already
launched as `orchestrator` proceeds without repeating this ask.

## Launch and resume

For a bounded Claude main-session launch, use:

```sh
claude --agent orchestrator --autocompact 200000
```

Leave automatic compaction on. The bare `claude --agent orchestrator` form is
valid and uses the native main-session window. The definition's
`autoCompactWindow` applies to spawned subagents and is ignored for a main
session selected with `--agent`; it does not enforce that launch's window.
See the [native auto-compaction reference](https://code.claude.com/docs/en/sub-agents#auto-compaction).
Do not change saved account settings to launch this role.

On a fresh start, read the parent issue and its ledger, then re-read linked
child issues, PR heads, verdicts and outstanding check evidence. Name the next
action from that state before dispatching. Do not require a prior transcript,
local working notes or a tool-session handle to recover the plan.

After reconstructing the ledger, confirm each active implementer or reviewer
holder's current claim and head. A dispatched implementer's claim is the one
the ledger's evidence references record for it. Adopt that ongoing work into the plan and
await its report; do not redispatch its slice or take its branch. If a holder
cannot be confirmed, mark its state `unknown` and verify from the tracker
before dispatching. The inherited claim rules remain authoritative.

## One ledger comment

Create one comment on the parent issue and retain its comment URL. Edit that
same comment at each state change: issue creation, claim, dispatch, report,
head change, verdict, blocker, merge or handoff. Only the orchestrating session
edits the ledger; other holders report to it, and it records their reports.
Re-read before editing; read back the saved comment. Do not append
replacement ledgers or leave updates until the end.

Use the heading `Plan ledger` and this table, with one row per child:

| Issue | Branch | PR | Head | Latest verdict | Next action | Holder |
|---|---|---|---|---|---|---|

Link the child issue and PR. Record the full current head SHA, or `unknown`
when unverified; use `none` for an artifact that does not exist. The verdict
links its report and names the reviewed head and any coverage gap. The holder
names the session or person responsible, or `unassigned`. State blockers and
concrete next actions, including who can unblock them. Sign the comment as the
applicable session messages rule requires.

Keep compact evidence references beneath the table, keyed to the child:
the claim comment's URL, acceptance results, tested head, exact check command,
log location and exit receipt, and any current hold or approval scope. Keep public references free
of private account, machine and repository details. Reports and durable
receipts belong here; full diffs and transcripts do not.

A running tool-session ID is not completion evidence. On resumption, verify
that the recorded head matches the tested head and that the log and exit
receipt show completion. Recheck live CI or rerun the check where needed. If
completion cannot be established, mark it `unknown/incomplete` and make
verification the next action; never turn a lost handle into a passing check.

## Dispatch and close

**Review-queue limit: 3 child PRs awaiting a current-head verdict.** Count PRs
with absent, stale or incomplete verdicts, including reviews in progress.
When the count reaches the limit, stop new implementer dispatch and drain the
review queue first. Apply the same limit if the owner keeps the current model.

Coordinate through these duties:

1. Break the plan into independently verifiable child issues through
   `/to-issues`, respecting dependencies and existing claims.
2. Claim each ready child yourself, as [grab](../grab/) step 1 says, then
   dispatch it to an implementer with its own worktree, issue brief,
   acceptance criteria and report contract. Put the worktree on the branch the
   claim names. The brief names this session and cites the claim comment's URL
   as the implementer's own claim, so that an implementer session running
   [grab](../grab/) goes on rather than stopping at a claim it did not post.
   The implementer does not claim it again. Update the ledger before moving
   to another slice.
3. Read implementation and scout reports. Delegate full-diff inspection to
   scouts and reviewers; do not load their diffs or transcripts into the
   coordinating session. Ask a stalled worker for a report on evidence in
   hand, with unfinished coverage named.
4. Run `/review-merge-queue` for child PRs. Record the verdict and reviewed
   head, and keep fixes and re-reviews in that procedure's normal flow.
5. Before closing the parent, dispatch a fresh integration reviewer against
   the combined result and the parent's acceptance criteria. Record the report
   and tested head in the ledger. Missing integration review or unresolved
   blocking results leave the parent open with a next action.
