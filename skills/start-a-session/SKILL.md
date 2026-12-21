---
name: start-a-session
description: Open a working session — read local git state, the tracker and the merge queue, turn the two or three seams that actually want attention into evidence-built questions with recommended answers, then hand off to the skill each answer picks. User-invoked as /start-a-session [nudge].
argument-hint: "[nudge: tickets | architecture | docs | ux | merge-queue]"
disable-model-invocation: true
---

# Start a session

The opening motion of a working session, made repeatable: look at what is
half-finished locally, glance at the tracker and the merge queue, decide which
two or three things deserve this session, then start the right kind of work.
It is not a dashboard. It ends in a call, and then it acts on the call.

Why it exists: three worktrees held finished, tested, unpushed work and a
fourth held a whole skill staged and never committed, and the only reason any
of it surfaced is that someone happened to run a cleanup pass. This skill is
that look, taken every time a session opens, before anything is picked.

## Procedure

### 1. Assess — read-only, cheap signals, this repository only

Four probes. Nothing here writes. Nothing here is a deep audit:
[audit-docs-drift](../audit-docs-drift/) is a *destination* in step 3, not a
probe here, because a full drift audit on every session start is the cost
that gets a skill abandoned.

1. **Stranded work.** `bin/worktree.sh status --json` (agent-harness; a repo
   that ships its own helper names it in its CLAUDE.md/AGENTS.md). Read the
   `headline` per row — `STRANDED`, `DIRTY`, `DIVERGED`, `UNKNOWN` — and
   `prSource`: `gh-missing` or `gh-failed` means the PR column is *unknown*, not
   empty; `gh-truncated` means the first page was full and unlisted branches were
   looked up one by one. The default `gh` limits are 30 issues and 30 PRs, which a
   busy repository exceeds; the `--limit` values in probes 2 and 3 are deliberate.
2. **Tracker.** `gh issue list --state open --limit 200 --json number,title,labels,assignees,updatedAt`
   into three buckets: `ready` and unassigned (grabbable); open and unlabelled
   (untriaged); `ready` but untouched for weeks (suspect — the premise may have
   moved since it was written). `ready` here and in [SEAMS](SEAMS.md) stands for
   whatever label this repository gives the ready role (`ready` in
   agent-harness, `ready-for-agent` by default elsewhere; the repository's
   AGENTS.md or `docs/agents/triage-labels.md` says which).
3. **Merge queue.** Sort the open PRs with
   [review-merge-queue](../review-merge-queue/) step 1, read-only: its survey
   command with `comments,files` added, `gh api user --jq .login` for the
   account this session posts as, and its bucket table, where the first
   matching bucket wins. Keep each PR's bucket and do none of what the bucket
   says to do; step 1 writes nothing. This skill keeps no merge-queue signals
   of its own, so when the queue's buckets change, this probe changes with
   them. It adds one reading the queue does not need: a PR is **ready but
   unmerged** when it sits in `already judged` with a `CLEAN` verdict at its
   head. A GitHub approval (`reviewDecision` `APPROVED`) is neither a verdict
   nor a signal: the PR stays in the bucket step 1 gave it, and where that PR
   already has a question, the approval is named in it. An approved PR that
   raises no seam is not surfaced. If the survey or the login lookup fails,
   the merge queue is *unknown*: say so, and offer no merge-queue or
   sensitive-code seam on a guess.
   What this session may do with those PRs is the repository's call: resolve
   `mergePolicy` (`explain mergePolicy` with the agent-harness command named
   in your tool adapter, or the key in `.llmctx.json`, default `hold`) and say
   which it is when asking about the merge queue, because it decides whether
   that seam ends in a review or in a merge.
4. **Policy and doc drift.** `repo diff . --json`, with the agent-harness
   command named in your tool adapter, where the repo is harness-aware:
   `STALE`, `MISSING`, `CONFLICT`. A declared `OVERRIDE` is a position, not
   drift.

Then one concurrency check: count the other live sessions holding this repo
(`ps -eo pid,args` filtered to a command of exactly `claude` or `claude .`,
then `lsof -a -p <pid> -d cwd -Fn`). **Report the count and the cwds, nothing
more.** Process age and file mtime both lie about idleness, so never say a
session is stuck or idle, and never propose a worktree for a branch one of
those cwds already holds.

Treat the result as a snapshot. A repo with several live sessions moves while
you read it; re-read the one row you are about to act on in step 3.

### 2. Name at most three seams

For each seam: one line of what, one line of evidence (a row from step 1, by
name), and **one clause of the case against acting on it now**. The case
against is not decoration — a call made without it is a hunch, which is why
[triage](../triage/) argues the other side before promoting a ticket. One
clause, not a section: this is a live conversation, not an issue body.

Which signal means which seam, and the usual case against each, is in
[SEAMS](SEAMS.md). Cap it at three. If more qualify, the rest are one sentence:
"also seen, not proposed: …". The failure mode of this skill is becoming a
status board.

**The nudge.** `/start-a-session architecture` jumps to that seam; which seams
each nudge value narrows to is the last table in [SEAMS](SEAMS.md) (`tickets`
covers all three tracker seams, and step 3 still asks). Step 1 still runs in
full. The stranded-work check is the one step that must not be skippable; both
findings that motivated this skill had existed for weeks and surfaced only
because someone looked.

### 3. Ask, then apply

One `AskUserQuestion` call with one question per seam from step 2, so at most
three. Each question is a decision the evidence raises, not a menu of seams:

- **It names its evidence**: the step 1 row it comes from, by name, so a
  question built on a stale signal is visibly wrong to the person answering.
- **It offers two to four options**, taken from that seam's destinations in
  [SEAMS](SEAMS.md), with "not this session" as one of them. The recommended
  option comes first, marked `(Recommended)`, and its description gives the
  one-line reason, case against included.
- **It names every outward step its options would take**, in the option that
  would take it.

For example, from a tracker row: "#281 is `ready`, unassigned, and its
premise still holds (grabbable work). Grab it this session?" The options are
"Grab #281: creates the worktree `feature/281-…` and marks #281 grabbed on the
tracker (Recommended: the disk it
fixes is at 97%; the case against is that it is a whole session's work)" and
"Not this session". A merge-queue question offers only what `mergePolicy`
allows: under `hold` or `queue`, a PR with a `CLEAN` verdict is reported as
ready, with its verdict, only once
[review-merge-queue](../review-merge-queue/) step 4's merged-tree check passes
where its head does not contain the base's tip, saying that it ran and passed where it ran,
and is not merged from here; one under a standing merge hold is reported as
under that hold instead, with each hold's reason and its `Agent:` line, as
review-merge-queue step 1 says.

Answering is enough: "yes, yes, the second" picks the work. Then apply the
answers **in the same turn**, in the order the questions were asked, through
the dispatch table in [SEAMS](SEAMS.md); every destination is an existing
skill or a documented command. A seam whose answer is "not this session" is
listed as seen, not proposed. A seam whose only destination is a report, such
as another account's conflicted PR, is reported in one line, not asked about,
and does not count toward the three. If step 2 found one seam that can be asked
about, it is one question; if it found none, there is no question. An "Other" answer is a new instruction, not a chosen option: restate
it, and ask once more before any outward step it implies.

Two rules on the hand-off:

- **A fan-out is a batch of sessions, not a batch inside one session.**
  [grab](../grab/)'s rule holds: one grab = one branch = one worktree = one
  brief. With several grabbable issues, prepare one worktree per issue and hand
  back the list of sessions to open, each as its launch line,
  `cd <worktree> && claude -n "<name>"`, where `<name>` is what
  `worktree.sh session-name <branch>` prints (`worktree.sh` is beside the
  agent-harness command named in your tool adapter; without it, use the
  format in [grab](../grab/) step 1). Where the chosen option said to start
  them, launch each from its worktree with
  `claude --bg -n "<name>" "/grab <issue>"` instead, leaving each issue
  unclaimed here: the launched grab claims it, and stops to ask the owner if
  it finds a claim it did not post. Or dispatch the managed
  `implementer` agent, which already runs in its own worktree. A session that
  coordinates the batch rather than one issue is named with a unit and a
  slug for the batch, as in
  `worktree.sh session-name --unit b<parent> <slug>`, or `--unit
  b<parent>w<wave>` for one wave of it; without the slug it would be named
  after the branch it stands on.
- **Outward-facing steps stay behind the one yes.** Creating a worktree,
  pushing a stranded branch, commenting on an issue: only after the answers,
  and every one of them named in an option the person chose. The one call is
  the one yes. Nothing in step 1 or 2 has written anything, and nothing in
  step 3 writes what a chosen option did not say. A pick that creates a
  worktree, or resumes work in one, is a session's work. When answers pick more than one session's work,
  the first of those asked runs here and each later one becomes a launch line
  to open, as above, its worktree created only if its option said so. Where
  no worktree was created, hand back the branch and the name instead, without
  the `cd`. Every other pick applies in this turn.
  Under Claude Code the outward gate still asks before each push and `gh` write
  no grant covers: the one yes is not a grant ([grab](../grab/) step 6), and on
  `main`, where a session normally opens, no grant counts because the branch is
  protected. Write none here,
  whichever tool is running this, and run each outward command on its own, so
  each prompt names one action.

## What this adds over asking cold

The squash-merge-correct stranded-work proof (`git merge-base --is-ancestor`
reports "not merged" about every correctly squash-merged branch; `status`
proves against the merged PR's head instead); a merge-queue reading that is
the queue's own triage, not a copy of it; at most three questions, each built
from named evidence with a recommended answer and its case against; and a
dispatch that respects no-batching instead of fanning work into one session.

## Rules

- Step 1 writes nothing. Step 3 writes only what a chosen option named.
- Never claim a session is idle or stuck; report cwds and a count.
- At most three questions, one per seam, each naming its evidence and its case
  against. More is a status board.
- If nothing qualifies, say so in one line and stop. Do not invent a seam.

## Related

- [handoff](../handoff/) is the other end of a session: compact what this one
  learned for the next. Start here, end there.
- [review-merge-queue](../review-merge-queue/) is where the merge-queue seam
  goes when it is the pick: it triages the queue before spending a reviewer on
  it, and `mergePolicy` decides whether a clean verdict ends in a merge.
- [grab](../grab/) · [triage](../triage/) · [to-issues](../to-issues/) ·
  [improve-codebase-architecture](../improve-codebase-architecture/) ·
  [audit-docs-drift](../audit-docs-drift/) · [interview-me](../interview-me/)
