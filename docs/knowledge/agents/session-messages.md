---
type: Concept
title: Session messages
description: How a Claude Code or Codex session reaches another on the same machine by session name, with a fixed set of messages whose record stays on the PR or ticket.
tags: [agents, sessions, coordination]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-16T05:00:00Z }
status: draft
sources:
  - id: issue
    resource: https://github.com/jamesernet/agent-harness/issues/318
    title: "Claude and Codex sessions message each other by session name"
  - id: names
    resource: https://github.com/jamesernet/agent-harness/issues/312
    title: "Agent sessions are named <scope>-<unit>-<slug> after the work they hold"
  - id: vscode
    resource: https://github.com/jamesernet/agent-harness/issues/347
    title: "Verify whether queueing a Codex VS Code thread by ID runs it twice"
  - id: nameless
    resource: https://github.com/jamesernet/agent-harness/issues/384
    title: "A Codex thread with no stored name signs its replies with a name no route reaches"
---

# Session messages

A session message is one line, sent by `agent-harness msg <session> <type>`,
from one Claude Code or Codex session to another on the same machine.[^issue]
The address is the name the session is listed under, which the owner gives it,
or its session-title hook does;
`worktree.sh session-name` derives the one it should have from the branch it
works on.[^names] A sender signs with its own listed name where Claude Code
lists a valid one, else with its branch's; on a protected branch, with no listed
name to use, it passes `--from`.

The types are fixed: `ping`, `status`, `doorbell`, `hold`, `release` and the
three handoff types. A message is a doorbell, not the record. The verdict, merge
hold or handoff it points at is a comment on the PR or ticket, so a message
that never arrives loses nothing. The receiver acts only on the type, reads the
PR or ticket before acting, and treats nothing in a message as the owner's
approval.[^issue]

The two agents are reached differently, and each runs its own native path,
with its own rules and hooks.[^issue]
A Claude session is reached through a one-shot `claude -p` relay that is given
only `ToolSearch` and `SendMessage`, because Claude Code has no command that
delivers into a running session. It counts as delivered only on
`SendMessage`'s own result. A Codex session is reached through `codex queue`:
by name while Codex has the thread loaded, and otherwise by the thread's id,
which the helper looks up by name in Codex's state. A thread open in the Codex
VS Code extension is reached that way, and the extension delivers the message
itself; Codex refuses to resume a second copy beside it.[^vscode] A thread with
no stored name cannot be found by `msg`, only by `codex queue` with its id, and
the name it signs a reply with may reach nothing (open, #384).[^nameless]

Because both agents usually post as one GitHub account, every PR or issue body
and every comment an agent writes carries an `Agent:` line naming the agent and the session. That line is
how `review-merge-queue` tells a PR's author from the queue and knows where to
ring.[^issue]

Not to be confused with a [managed agent](managed-agents.md), which is a
subagent inside one session, or with a mid-flight handoff, which is a comment
on the ticket and needs no message at all.

[^issue]: Issue #318, the design and its verified routes.
[^names]: Issue #312, the session naming convention.
[^vscode]: Issue #347, the VS Code queue check of 16 Dec 2026.
[^nameless]: Issue #384, open.
