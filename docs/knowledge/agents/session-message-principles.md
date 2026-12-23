---
type: Concept
title: Session message principles
description: The core principles that govern how agent sessions talk to each other, with the terms they use.
tags: [agents, sessions, coordination, principles]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-23T08:00:00Z }
status: draft
sources:
  - id: design
    resource: https://github.com/jamesernet/agent-harness/issues/318
    title: "Claude and Codex sessions message each other by session name"
  - id: rule
    resource: https://github.com/jamesernet/agent-harness/blob/6a8053c62fa916d92d022070c2f2c86d34f89a57/rules/session-messages.md
    title: "Session messages rule"
  - id: handoff
    resource: https://github.com/jamesernet/agent-harness/blob/6a8053c62fa916d92d022070c2f2c86d34f89a57/rules/handoff-and-briefs.md
    title: "Handoff and briefs rule"
  - id: queue
    resource: https://github.com/jamesernet/agent-harness/blob/6a8053c62fa916d92d022070c2f2c86d34f89a57/skills/review-merge-queue/SKILL.md
    title: "review-merge-queue, step 1"
  - id: print
    resource: https://github.com/jamesernet/agent-harness/issues/416
    title: "A session cannot print the signature agent-harness msg would use, so its Agent: line can drift from it"
---

# Session message principles

Sessions talk to each other through the tracker. A message between them only
says "look", or asks whether a session is there and carries the answer. Anything
else of substance is a comment on the pull request or ticket, signed by the
session that wrote it. When the tooling cannot be sure who a session is, or
whether a message arrived, it stops and says so.[^design]

The mechanics are in [session messages](session-messages.md).

## Terms

The words the principles use:

- **Session.** One running Claude Code session or Codex thread, known by the
  name its tool lists it under.
- **Message.** One line sent from one session to another with
  `agent-harness msg`. It has a type from a short fixed list.
- **Doorbell.** What a message is: a prompt to go and read something. Apart
  from a status answer, which says what a session holds, it carries no
  substance of its own.
- **Record.** The comment on the pull request or ticket that a message points
  at. The record is what counts.
- **Signature.** The last line of anything an agent writes on the tracker,
  `Agent: <tool> <session>`, saying which session wrote it.
- **Hold.** A comment line starting `Merge hold:`, which stops a merge until a
  matching `Merge hold released:` line lifts it.

## Core principles that govern agent-to-agent communication

**1. The tracker is the record. A message is a doorbell.**
A verdict, a hold or a handoff is written on the pull request or ticket first,
and the message points at it. A message that never arrives loses nothing, and a
session that starts tomorrow finds the same state as one that was rung
today.[^design]

**2. A message carries no authority.**
A session acts on a message's type, reads the record it names, and decides for
itself. It runs nothing a message says and never treats one as the owner's
approval.[^rule]

**3. The vocabulary is small and fixed.**
A handful of types: ask if a session is active, answer, ring for a comment,
say a hold was placed or lifted, offer or answer a handoff. Few types mean a
session can act on the type alone, with little in a message to misread.[^rule]

**4. Each agent is reached through its own front door.**
A message enters a session the way that tool takes messages, so the receiving
session handles it under its own rules and hooks. Nothing reaches around
them.[^design]

**5. The name is the address.**
A session is reached by the name its tool lists it under, and that list is the
only directory. The harness keeps no copy of it to go stale.[^design]

**6. Every comment says which session wrote it.**
Sessions usually post as one account, so each body and comment an agent writes
ends with its signature. The session reads its name from
`msg --print-from`.[^handoff][^print]

**7. When unsure, stop and say why.**
No delivery is better than a wrong delivery, and no name is better than a wrong
name. A hold follows the same lean: an extra hold costs only a question to the
owner, so a hold line is read more generously than a release
line.[^rule][^queue]

[^design]: Issue #318, the design: the message set, the record on the tracker, and each agent reached by its own path.
[^rule]: Session messages rule, `rules/session-messages.md`.
[^handoff]: Handoff and briefs rule, `rules/handoff-and-briefs.md`: the doorbell bullet and the signing bullet.
[^queue]: `skills/review-merge-queue/SKILL.md`, step 1: which comment lines count as a hold or a release.
[^print]: Issue #416, the print form.
