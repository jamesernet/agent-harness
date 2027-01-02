---
type: Concept
title: Review and merge
description: Who authors a pull request, who reviews it and who merges it, and the records that pass between them, with a diagram of the sequence.
tags: [agents, review, merge]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-18T08:30:00Z }
status: draft
sources:
  - id: integration
    resource: https://github.com/jamesernet/agent-harness/blob/2855fb8631d75306278012a2d8857e80c3a78c77/agents/integration-reviewer.md
    title: "Integration reviewer contract"
  - id: principles
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/docs/agentic-operating-principles.md
    title: "Agentic Operating Principles, P6 and R4"
  - id: grab
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/skills/grab/SKILL.md
    title: "grab, step 6"
  - id: rmq
    resource: https://github.com/jamesernet/agent-harness/blob/2855fb8631d75306278012a2d8857e80c3a78c77/skills/review-merge-queue/SKILL.md
    title: "review-merge-queue, steps 1 to 5"
  - id: brief
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/skills/review-merge-queue/BRIEF.md
    title: "Briefing a reviewer for one pull request"
  - id: reviewer
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/agents/reviewer.md
    title: "Managed reviewer agent"
---

# Review and merge

Authorship, review and merge authority sit with different parties, so that an
agent can write a change without being the one who judges it, and the merge
waits for the owner's yes.[^principles]
The authoring session opens the pull request and states its claims. A fresh
reviewer, never the authoring session's own context, is briefed to falsify
those claims and reports a [verdict](../language/verdict.md) at one head.
Under the `review-and-merge` merge policy the authoring session dispatches that
reviewer and posts the verdict on the pull request; under the merge queue, the
queue's session does.[^grab][^rmq][^brief] A finding
goes back through a fix commit and a narrow re-review by another fresh reviewer,
for at most three rounds.[^rmq] The merge is the owner's: the owner merges, or
says yes for a session to merge, at the outward gate's prompt or with a
`merge:N` grant.[^principles][^grab]

```mermaid
%%{init: {"sequence": {"actorMargin": 40}}}%%
sequenceDiagram
    accTitle: Separation of duties for one pull request under the review-and-merge merge policy, as designed
    accDescr: The authoring session pushes its branch and opens a pull request whose body states the change's claims. It dispatches a fresh reviewer, never its own context, with a brief to falsify those claims. The reviewer, which is told to read and push nothing, reports a verdict, CLEAN or DO-NOT-MERGE, at one head. The authoring session posts that verdict on the pull request, naming the head. On DO-NOT-MERGE the author pushes one fix commit and a new fresh reviewer re-reviews only that commit, for at most three rounds. To merge, the checks need no judgment of the diff: a CLEAN at the current head, required CI green at that head, the merged tree passing the repository's checks where that head does not contain the base's tip, the closing references right, and no merge hold or open DO-NOT-MERGE. The session then asks to write a merge grant; the outward gate's prompt is the owner's yes, and only then does the session merge.
    participant R as Fresh reviewer
    participant A as Authoring session
    participant P as Pull request
    participant O as Owner
    A->>P: Opens it, stating its claims
    A->>R: Briefs it to falsify them
    R-->>A: CLEAN or DO-NOT-MERGE at one head
    A->>P: Posts the verdict and head
    loop Up to three fix rounds
        A->>P: Pushes one fix commit
        A->>R: Briefs a new reviewer on it
        R-->>A: A verdict at the new head
        A->>P: Posts it
    end
    Note over A,P: To merge: CLEAN at the current head,<br/>CI green, closing references right,<br/>merged tree checked if behind,<br/>no hold, no open DO-NOT-MERGE
    A->>O: Asks to write the merge grant
    O-->>A: Says yes at the prompt
    A->>P: Merges
```

*The path under the `review-and-merge` merge policy, as designed in `grab`
step 6 and `review-merge-queue` steps 3 to 5; draft, for review, 27 Dec 2026.
Baseline: `7d094db`, `skills/grab/SKILL.md` and `skills/review-merge-queue/SKILL.md`.
Re-checked at `7d094db` after #732 added to `grab` step 1 a claim an orchestrator makes for its implementer; no node changes.
A solid arrow is an action and a dashed arrow is a reply,
in sequence-diagram notation. Under `hold` the session stops once the pull
request is ready and the owner merges; under `queue` the merge belongs to
whoever runs the queue. Not shown: the merge queue's own review of a pull
request no authoring session has had reviewed. Mermaid centres the loop's
label, so the authoring session's lifeline crosses it, and the pull request's
lifeline crosses the two messages to and from the owner. Rendered with Mermaid
in Chrome at its natural width of 1041 px; not yet looked at on GitHub.*

Before a multi-PR plan's parent closes, the main session also dispatches a
fresh [integration reviewer](../../../agents/integration-reviewer.md) on its
session model. That reviewer judges the complete child set, including merged
children, against the parent's criteria and examines shared paths, contradictory
claims and merge order. Step 1 prints `agent-harness queue overlap` beside the
triage, with declared stacks marked separately. Its open-PR report is an input,
not the complete child inventory. The integration verdict is recorded on the
parent and gates closing it; it does not replace a per-PR verdict or authorize
a merge.[^rmq][^integration]

What stops a breach is uneven. GitHub requires no approving review, so nothing
requires a second party to approve; under Claude Code the outward gate asks
before every merge that no grant covers, which keeps the owner's yes in the
path.[^principles] The reviewer is told to read and never change the tree, but
it has a shell.[^principles][^reviewer] The one merging session, one reviewer
per head and the authoring-session marker are declared, not checked.[^principles]
The [order of checks](../guardrails/gates.md) shows where the merge sits among
the other gates.

[^principles]: Agentic Operating Principles, P6 and R4, `docs/agentic-operating-principles.md`, and R4's status, `docs/operating-rules-status.md`.
[^grab]: grab, step 6, `skills/grab/SKILL.md`.
[^rmq]: review-merge-queue, steps 3 to 5, `skills/review-merge-queue/SKILL.md`.
[^brief]: Briefing a reviewer, `skills/review-merge-queue/BRIEF.md`.
[^reviewer]: Managed reviewer agent, `agents/reviewer.md`.

[^integration]: Integration reviewer, `agents/integration-reviewer.md`.
