---
type: Concept
title: Cross-agent workflow
description: How one install configures Claude Code and Codex alike, and the three ways their sessions work together - the ticket, a session message and delegation.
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
---

# Cross-agent workflow

One install gives every Claude Code and Codex account the same rules, the same
skills and each tool's hooks, so either tool can own a ticket and either can
orchestrate the other.[^neutral] A session then works with other sessions, of
either agent, in three ways: through the ticket or PR, which is the record;
through a [session message](session-messages.md), which is a doorbell; and
through [delegation](delegation.md), which hands one slice to the other agent's
CLI.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 260}}}%%
flowchart TB
    accTitle: How Claude Code and Codex sessions are configured and work together
    accDescr: One install configures every Claude Code and Codex account with the same rules and skills and each tool's hooks. Session A, either agent, records its claim and comments on the ticket or PR with an Agent line. To reach another session B, of either agent, it runs agent-harness msg: when Claude Code lists the name, a one-shot claude -p relay limited to ToolSearch and SendMessage delivers it; otherwise codex queue queues it, by name or else by thread id. Session B reads the ticket or PR before acting. To hand off one slice, session A runs agent-harness delegate, which runs the other agent's CLI once in its own worktree with no network and no git writes, and writes the child's work as a patch file beside that worktree. Session A reviews the patch, applies it and opens the pull request itself.
    I["agent-harness install"]
    I -->|"Configures its account:<br/>rules, hooks, skills"| A["Session A<br/>Claude Code or Codex"]
    I -->|"Configures its account:<br/>rules, hooks, skills"| B["Session B<br/>Claude Code or Codex"]
    A -->|"Claims and comments,<br/>with an Agent line"| T["Ticket or PR<br/>the record"]
    A -->|"Runs<br/>agent-harness delegate"| C["The other agent's CLI,<br/>run once in its own worktree<br/>with no network or git writes"]
    A -->|"Runs<br/>agent-harness msg"| L{"Listed by<br/>Claude Code?"}
    L -->|"Yes"| R["One-shot claude -p relay<br/>with two tools:<br/>ToolSearch, SendMessage"]
    L -->|"No"| Q["codex queue,<br/>by name or by thread id"]
    R -->|"Delivers to"| B
    Q -->|"Queues for"| B
    C -->|"Helper writes<br/>its work as a patch"| P["Patch file beside<br/>the child's worktree"]
    P -->|"A reviews, applies<br/>and opens the PR"| T
    B -->|"Reads before acting"| T
```

*Routes as built at `46e344a`; draft, for review, 27 Dec 2026. Baseline:
`46e344a`, `bin/agent-msg.sh`, `bin/agent-delegate.sh`,
`rules/handoff-and-briefs.md` and `rules/session-messages.md`. Re-checked at `7d094db` after #732 added to the handoff rule a claim an orchestrator makes for its implementer; no node changes. Re-checked at `661c0d0` after #761 added `delegate codex --local`: the child's sandbox still has network access off, and `delegate` refuses a `CODEX_OSS_BASE_URL` that is not loopback; the node describes the child's sandbox, so no node changes. Re-checked at `2a42d84` after #777 refused a set `CODEX_EXEC_SERVER_URL` for every Codex child, so a remote executor cannot run the child's commands outside its sandbox; no node changes. Re-checked at `4718b86` after #794 made `delegate --local` run `models check` and refuse on its refusal, before the child starts; the child's sandbox and the patch route are unchanged, so no node changes. Re-checked at `46e344a` after #809 made `delegate --local` with Ollama refuse a model the server does not list, a check `delegate` makes before the child starts; no node changes. Either agent can
be session A or B. Not shown: B's replies, which take the same `msg` route back,
the report the delegate helper prints beside the patch, and the hooks and gates
inside each session. Every edge is solid: each route was checked against the code.
Rendered with Mermaid in Chrome at 880 px; not yet looked at on GitHub.*

The ticket or PR carries everything that has to last: the claim, the verdict, a
merge hold, a handoff. Every comment ends with an `Agent:` line, because both
agents usually post as one account.[^messages]

A message only points at that record. `msg` finds the session by name in
Claude Code's or Codex's own list of sessions, and a one-shot Claude relay or
`codex queue` delivers it.[^messages] [Session messages](session-messages.md)
draws that lookup step by step, with what is still unverified for Codex
threads.

Delegation gives the other agent's CLI one slice to do, in a worktree of its own
and a sandbox that cannot push, stage, commit or reach the network. The caller
gets a report and a patch back, and every commit, push and PR stays with the
caller and its own gates.[^delegation]

[^messages]: Issue #318, the message design and its verified routes.
[^delegation]: Issue #317, the delegation design and the sandbox measurement.
[^neutral]: Issue #336, either tool owns work.
