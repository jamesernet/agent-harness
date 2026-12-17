---
type: Concept
title: Cross-agent workflow
description: How one install configures Claude Code and Codex alike, and the three ways one of their sessions works with the other's - the ticket, a session message and delegation.
tags: [agents, sessions, coordination, delegation]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-17T01:40:00Z }
status: draft
sources:
  - id: messages
    resource: https://github.com/jamesernet/agent-harness/issues/318
    title: "Claude and Codex sessions message each other by session name"
  - id: delegation
    resource: https://github.com/jamesernet/agent-harness/issues/317
    title: "An orchestrator can delegate one slice to the other agent (Claude ⇄ Codex) without widening its access"
  - id: neutral
    resource: https://github.com/jamesernet/agent-harness/issues/336
    title: "Either coding tool can own work, and shared directions describe Codex capabilities accurately"
  - id: vscode
    resource: https://github.com/jamesernet/agent-harness/issues/347
    title: "Verify whether queueing a Codex VS Code thread by ID runs it twice"
---

# Cross-agent workflow

One install gives every Claude Code and Codex account the same rules, the same
skills and each tool's hooks, so either tool can own a ticket and either can
orchestrate the other.[^neutral] A session then works with the other agent's
sessions in three ways: through the ticket or PR, which is the record; through a
[session message](session-messages.md), which is a doorbell; and through
[delegation](delegation.md), which hands one slice to the other agent's CLI.

```mermaid
flowchart TB
    accTitle: How Claude Code and Codex sessions are configured and work together
    accDescr: One install configures every Claude Code and Codex account with the same rules, hooks and skills. Session A, which can be either agent, records its claim and comments on the ticket or PR with an Agent line. To reach session B it runs agent-harness msg, which delivers through a one-shot claude -p relay limited to ToolSearch and SendMessage when Claude Code lists the name, and through codex queue otherwise, by name or else by thread id. Session B reads the ticket or PR before acting. To hand off one slice, session A runs agent-harness delegate, which runs the other agent's CLI once in its own worktree with no network and no git writes; the helper returns a report and writes the work as a patch file, which session A reviews, applies and publishes in its own pull request.
    I["agent-harness install"]
    I -->|"Configures its account:<br/>rules, hooks, skills"| A["Session A<br/>Claude Code or Codex"]
    I -->|"Configures its account:<br/>rules, hooks, skills"| B["Session B<br/>the other agent"]
    A -->|"Claims and comments,<br/>with an Agent line"| T["Ticket or PR<br/>the record"]
    A -->|"agent-harness delegate"| C["Other agent's CLI, run once<br/>own worktree, no network<br/>or git writes"]
    A -->|"agent-harness msg"| L{"Does Claude Code<br/>list the name?"}
    L -->|"Yes"| R["One-shot claude -p relay<br/>ToolSearch and<br/>SendMessage only"]
    L -->|"No"| Q["codex queue<br/>by name, else thread id"]
    R -->|"Delivers to"| B
    Q -->|"Queues for"| B
    C -->|"Helper returns a report<br/>and writes a patch"| P["Patch file beside<br/>the child's worktree"]
    P -->|"A reviews, applies<br/>and opens the PR"| T
    B -->|"Reads before acting"| T
```

*Routes as shipped in v0.26.0; draft, for review, 16 Dec 2026. Baseline:
`83f290a`, `bin/agent-msg.sh`, `bin/agent-delegate.sh` and
`rules/handoff-and-briefs.md`. Either agent can be session A. Not shown: B's
replies, which take the same `msg` route back, and the hooks and gates inside
each session. Rendered with Mermaid in Chrome at 880 px; not yet looked at on
GitHub.*

The ticket or PR carries everything that has to last: the claim, the verdict, a
merge hold, a handoff. Every comment ends with an `Agent:` line, because both
agents usually post as one account.[^messages]

A message only points at that record. `msg` asks Claude Code whether it lists
the name; if it does, a one-shot relay delivers the message, and if it does not,
`codex queue` takes it, by name while Codex has the thread loaded and by the
thread's id otherwise.[^messages] A thread open in the Codex VS Code extension
is reached through its id, and the extension delivers the message itself:
Codex refuses a second copy of the thread while the extension holds it.[^vscode]

Delegation gives the other agent's CLI one slice to do, in a worktree of its own
and a sandbox that cannot push, stage, commit or reach the network. The caller
gets a report and a patch back, and every commit, push and PR stays with the
caller and its own gates.[^delegation]

[^messages]: Issue #318, the message design and its verified routes.
[^delegation]: Issue #317, the delegation design and the sandbox measurement.
[^neutral]: Issue #336, either tool owns work.
[^vscode]: Issue #347, the VS Code queue check of 16 Dec 2026.
