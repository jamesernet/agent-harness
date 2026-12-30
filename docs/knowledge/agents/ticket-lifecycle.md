---
type: Concept
title: Ticket lifecycle
description: The states a ticket passes through from triage to cleanup, and the comment, label or commit each step leaves, with a diagram.
tags: [agents, tracker, decisions]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-18T08:30:00Z }
status: draft
sources:
  - id: principles
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/docs/agentic-operating-principles.md
    title: "Agentic Operating Principles, P4 and R5"
  - id: triage
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/skills/triage/SKILL.md
    title: "triage, states and transitions"
  - id: agents-md
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/AGENTS.md
    title: "Project instructions, work tracking"
  - id: handoff
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/rules/handoff-and-briefs.md
    title: "Handoff and briefs rule"
  - id: grab
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/skills/grab/SKILL.md
    title: "grab, steps 1, 3 and 6"
  - id: git-workflow
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/rules/git-workflow.md
    title: "Git workflow, cleaning up completed work"
---

# Ticket lifecycle

Every meaningful choice leaves a trace a person can audit later, and the ticket
is where most of those traces collect.[^principles] Triage moves a filed issue
to needs info, wontfix or ready, and a ready ticket carries an agent brief
comment and the ready label. In this repository the state labels are `ready`
and `wontfix`; needs triage and needs info have no label and are stated in the
triage comment.[^triage][^agents-md]
A session then [claims](../language/claim.md) the ticket and works on a feature
branch in its own worktree.[^handoff][^grab] A pull request names the ticket,
its [verdicts](../language/verdict.md) are comments on the pull request, and a
merge with `Fixes #N` closes it.[^grab] A session that stops mid-flight leaves
a handoff comment, and the owner decides who resumes: a ticket that is already
claimed is not taken over without the owner's word.[^handoff][^grab] The worktree and local branch are
removed once the merge is proven.[^git-workflow]

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    accTitle: A ticket's lifecycle in agent-harness, and the record each step leaves, as designed
    accDescr: A filed issue needs triage. Triage either asks for information with a triage notes comment, and the reporter's reply returns it to triage; closes it as wontfix with a closing comment; or marks it ready with an agent brief comment and the ready label. A session claims a ready ticket by assigning it and commenting with its session and branch, and works on a feature branch in its own worktree. A session that stops mid-flight leaves a handoff comment; the owner decides who resumes, and that session claims the ticket again. A pull request that names the ticket puts it in review, where each verdict is a comment naming the head it judged; a DO-NOT-MERGE sends it back for one fix commit. A CLEAN verdict, green required CI and the owner's yes merge it into main, and Fixes #N closes the ticket. The worktree and local branch are then removed once the merge is proven.
    T["Needs triage"]
    I["Needs info<br/>the reporter's reply<br/>returns it to triage"]
    X["Wontfix, closed"]
    R["Ready"]
    C["Claimed"]
    W["In progress<br/>a session that stops leaves a handoff comment;<br/>the owner decides who resumes;<br/>that session claims it"]
    V["In review<br/>a DO-NOT-MERGE sends it<br/>back for one fix commit"]
    M["Merged, and the ticket closed"]
    E["Cleaned up"]
    T -->|"Triage notes comment"| I
    T -->|"Closing comment"| X
    T -->|"Agent brief comment,<br/>ready label"| R
    R -->|"Assignee and<br/>claim comment"| C
    C -->|"Feature branch in<br/>its own worktree"| W
    W -->|"Pull request<br/>naming the ticket"| V
    V -->|"Verdict comments; CLEAN,<br/>green CI, owner's yes"| M
    M -->|"Worktree and local<br/>branch removed"| E
```

*The lifecycle as designed in `triage`, `grab` and the handoff rule; draft,
for review, 27 Dec 2026. Baseline: `7d094db`, `skills/triage/SKILL.md`,
`skills/grab/SKILL.md` and `rules/handoff-and-briefs.md`. Re-checked at `7d094db` after #732 added to `grab` step 1 and the handoff rule a claim an orchestrator makes for its implementer; no node changes. Each edge label names the record
the step leaves. Every edge is a step forward; the three ways back, from needs
info, from a stopped session and from a `DO-NOT-MERGE`, are written in the
node they leave from, because Mermaid ranked them above the steps they follow.
Not shown: `ready-for-human`, and a ticket split over several pull requests,
which say `Part of #N` and do not close it. Rendered with Mermaid in Chrome at
its natural width of 758 px; not yet looked at on GitHub.*

The [review and merge](review-and-merge.md) concept draws the in-review step in
detail, and the [cross-agent workflow](cross-agent-workflow.md) shows how
sessions of either agent share the ticket as the record.

[^principles]: Agentic Operating Principles, P4 and R5, `docs/agentic-operating-principles.md`.
[^triage]: triage, states and transitions, `skills/triage/SKILL.md`.
[^agents-md]: Project instructions, work tracking, `AGENTS.md`.
[^handoff]: Handoff and briefs rule, `rules/handoff-and-briefs.md`.
[^grab]: grab, steps 1, 3 and 6, `skills/grab/SKILL.md`.
[^git-workflow]: Git workflow, cleaning up completed work, `rules/git-workflow.md`.
