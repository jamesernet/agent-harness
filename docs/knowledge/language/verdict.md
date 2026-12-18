---
type: Concept
title: Verdict
description: A fresh reviewer's CLEAN or DO-NOT-MERGE on one pull request at one head, and what moving the head does to it.
tags: [language, review, merge]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-18T07:30:00Z }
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
counts, and a green build does not renew it. There are three exceptions: a fix
that answers a `DO-NOT-MERGE` gets a narrow re-review, and a tests-only commit
or a clean merge of the base branch can carry the verdict forward in a comment
naming the new head. The last of these needs the **base-merge proof**: every
commit since the verdict is a conflict-free, unamended merge of the base branch,
and the base was not changed after the last full review.[^rmq]

A `DO-NOT-MERGE` is never merged under any merge policy. It stays open until a
`CLEAN` marks each of its findings answered.[^rmq][^brief] A `CLEAN` with no
"insufficient coverage" line claims the whole brief was covered, and is read as
that claim.[^agents] Before merging, the merging session checks only what needs
no judgment of the diff: that a `CLEAN` names the current head, that required
checks are green at that head, and that nothing in the thread holds the
merge.[^principles]

The base-merge proof is not the proof, in the Git workflow, that a branch has
been merged before its worktree is removed.[^git-workflow] The two share a word
and nothing else.

The verdict lasts on the pull request with the [claim](claim.md) and any merge
hold (see [Cross-agent workflow](../agents/cross-agent-workflow.md)). The
reviewer is the `reviewer` [managed agent](../agents/managed-agents.md) where
it is installed, and its prompt is a reviewer brief (see
[Words that are always qualified](qualified-words.md)).

[^rmq]: review-merge-queue, steps 3 to 5, `skills/review-merge-queue/SKILL.md`.
[^brief]: Briefing a reviewer, `skills/review-merge-queue/BRIEF.md`.
[^agents]: Agents reference, lessons on briefing, `agents/README.md`.
[^principles]: Agentic Operating Principles, R4, `docs/agentic-operating-principles.md`.
[^git-workflow]: Git workflow, cleaning up completed work, `rules/git-workflow.md`.
