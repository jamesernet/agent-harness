---
type: Concept
title: Claim
description: The comment that tells every other session a ticket is taken, and why the comment, not the assignee, says whose it is.
tags: [language, tracker, sessions]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-18T07:40:14Z }
status: draft
sources:
  - id: handoff
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/rules/handoff-and-briefs.md
    title: "Handoff and briefs rule"
  - id: grab
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/skills/grab/SKILL.md
    title: "grab, step 1"
  - id: orchestrator-claim
    resource: https://github.com/jamesernet/agent-harness/issues/720
    title: "A claim an orchestrator makes for its implementer"
  - id: race
    resource: https://github.com/jamesernet/agent-harness/issues/305
    title: "Two sessions built the same issue"
---

# Claim

A **claim** is how a session takes a ticket before it implements it, whatever
route brought it there: `/grab`, a direct request, or a ticket picked up
mid-session.[^handoff] It is a comment on the ticket naming the session and the
branch it will use, ending with the `Agent:` line every agent comment carries,
and the session also assigns the ticket where the tracker allows.[^grab]

The comment is the claim, not the assignee. Parallel sessions usually post as
one account, so the assignee cannot say which session holds the ticket.[^grab]
Two sessions once built the same issue because one read it minutes before the
other's claim appeared, and never posted one of its own.[^race]

A claim is checked before and after it is made. A session that finds the ticket
already assigned or claimed asks the owner. The one exception is a claim an
[orchestrator](../agents/managed-agents.md) made for the session it dispatched:
the session's brief cites it, it names that session's branch, and its `Agent:`
line names the orchestrator the brief says started the session.[^orchestrator-claim] After posting, it reads the ticket
again; if an earlier claim it had not seen is there, it withdraws its own and
asks, unless the owner had already told it to go past that
claim.[^handoff][^grab] Only the owner decides what happens to another session's
claim: a session does not resume, take over or release one on its own.[^grab]
On a tracker the owner does not run, a claim is a public comment, so the
session asks before making it.[^handoff]

The claim is part of the record that lasts on the ticket or pull request, with
the [verdict](verdict.md), a merge hold and a handoff (see
[Cross-agent workflow](../agents/cross-agent-workflow.md)). A session that
[delegates](../agents/delegation.md) a slice delegates only from a ticket it has
claimed.

[^handoff]: Handoff and briefs rule, `rules/handoff-and-briefs.md`.
[^grab]: grab, step 1, `skills/grab/SKILL.md`.
[^orchestrator-claim]: Issue 720, a claim an orchestrator makes for its implementer.
[^race]: Issue 305, two sessions built the same issue.
