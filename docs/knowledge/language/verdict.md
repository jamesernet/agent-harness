---
type: Concept
title: Verdict
description: A fresh reviewer's CLEAN or DO-NOT-MERGE on one pull request at one head, and what moving the head does to it.
tags: [language, review, merge]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-18T07:40:14Z }
status: draft
sources:
  - id: rmq
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/skills/review-merge-queue/SKILL.md
    title: "review-merge-queue, steps 3 to 5"
  - id: brief
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/skills/review-merge-queue/BRIEF.md
    title: "Briefing a reviewer for one pull request"
  - id: agents
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/agents/README.md
    title: "Agents reference, lessons on briefing"
  - id: principles
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/docs/agentic-operating-principles.md
    title: "Agentic Operating Principles, R4"
  - id: git-workflow
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/rules/git-workflow.md
    title: "Git workflow, cleaning up completed work"
---

# Verdict

A **verdict** is a fresh reviewer's judgment of one pull request at one head
commit: `CLEAN` or `DO-NOT-MERGE`.[^brief] It is posted as one comment on the
pull request, carrying the verdict, the head it judged, each finding with its
evidence, whether each finding of every open `DO-NOT-MERGE` was answered, what
the reviewer did not reach, and an `Agent:` line.[^rmq] The reviewer is never
the session that wrote the change, whose own checks are a claim to test, not
evidence.[^rmq]

A verdict belongs to its head. When the head moves, the verdict no longer
counts, and a green build does not renew it. There are four exceptions. A fix
that answers a `DO-NOT-MERGE` gets a narrow re-review. A tests-only commit that
fills a test gap a `CLEAN` narrow re-review found, a commit the owner asked for
after a `CLEAN` that changes only comments and documentation (the
**comment-only check**), or a clean merge of the base branch,
carries the verdict forward once required CI passes on the new head, in a
comment naming that head. A merge of the base needs the **base-merge proof**:
every commit on the first-parent path after the last one already judged is a
two-parent, conflict-free, unamended merge of the base branch, and the pull
request was not retargeted after the last full review's verdict.[^rmq]

No merge policy and no grant merges a `DO-NOT-MERGE`, and its comment places
a merge hold. A session about to merge, on any route, re-reads the comments
first; where a `DO-NOT-MERGE` is open or a hold stands, it shows the owner
the verdict and merges only on the owner's yes given after seeing it.
The `DO-NOT-MERGE` stays open until a `CLEAN` marks each of its findings
answered, and that `CLEAN` lifts its hold, whoever posts it.[^rmq][^brief] A `CLEAN` with no
"insufficient coverage" line claims the whole brief was covered, and is read as
that claim.[^agents]

Before merging a pull request whose author had it reviewed, marked
`Review: by the authoring session`, the merging session checks only what needs
no judgment of the diff: that a `CLEAN` names the current head or a comment
carries it there, that required checks are green at that head, that the merged
tree passes the repository's checks where that head does not contain the base's
tip, that the closing references are right, and that nothing in the thread holds it, an unclosed
`DO-NOT-MERGE` included. On a path the repository assigns to its owner, it
merges only on the owner's word.[^principles] The queue makes the same head,
check, merged-tree and hold checks before it merges any other pull request.[^rmq]

The base-merge proof is not the proof, in the Git workflow, that a branch has
been merged before its worktree is removed.[^git-workflow] Both use
`git merge-base --is-ancestor`, but they answer different questions: one
carries a verdict to a new head, the other makes a branch safe to delete.

The verdict lasts on the pull request, as the [claim](claim.md) and any merge
hold do on the ticket or pull request (see
[Cross-agent workflow](../agents/cross-agent-workflow.md)). The reviewer is the
`reviewer` [managed agent](../agents/managed-agents.md) where it is installed,
and its prompt is a reviewer brief (see
[Words that are always qualified](qualified-words.md)).

[^rmq]: review-merge-queue, steps 3 to 5, `skills/review-merge-queue/SKILL.md`.
[^brief]: Briefing a reviewer, `skills/review-merge-queue/BRIEF.md`.
[^agents]: Agents reference, lessons on briefing, `agents/README.md`.
[^principles]: Agentic Operating Principles, R4, `docs/agentic-operating-principles.md`.
[^git-workflow]: Git workflow, cleaning up completed work, `rules/git-workflow.md`.
