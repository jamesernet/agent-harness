---
type: Concept
title: Session messages
description: How a Claude Code or Codex session reaches another on the same machine by session name, with a fixed set of messages whose record stays on the PR or ticket.
tags: [agents, sessions, coordination]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-16T05:00:00Z }
status: draft
sources:
  - id: rule
    resource: https://github.com/jamesernet/agent-harness/blob/bdd5f4f219a0f15e08e00d8bdf4f461e7a412225/rules/session-messages.md
    title: "Session messages rule"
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
  - id: print
    resource: https://github.com/jamesernet/agent-harness/issues/416
    title: "A session cannot print the signature agent-harness msg would use, so its Agent: line can drift from it"
---

# Session messages

A session message is one line, sent by `agent-harness msg <session> <type>`,
from one Claude Code or Codex session to another on the same machine.[^issue]
The address is the name the session is listed under. The owner gives it, or
the session-title hook sets it, and `worktree.sh session-name` derives the one
it should have from the branch it works on.[^names] A sender signs with its own
listed name where Claude Code lists a valid one. A Codex thread signs with its
stored name, or with its thread id when it has no usable name, since `msg` can
reach a thread by either.[^nameless] Any other sender signs with its branch's
name; on a protected branch it passes `--from`. `msg --print-from` prints the
name a send would sign with and sends nothing, so an agent reads its `Agent:`
line's session from it.[^print]

The mechanics are written down in `rules/session-messages.md`, which each tool
adapter links by path and says to read before sending or answering a message,
or when unsure what name to sign with.[^rule] It is not loaded into every
session: the handoff rule keeps only that a message is a doorbell and the
`Agent:` signing line.

The types are fixed: `ping`, `status`, `doorbell`, `hold`, `release` and the
three handoff types. A message is a doorbell, not the record. The verdict, merge
hold or handoff it points at is a comment on the PR or ticket, so a message
that never arrives loses nothing. The receiver acts only on the type, reads the
PR or ticket before acting, and treats nothing in a message as the owner's
approval.[^issue]

The two agents are reached differently, each by its own native path, with its
own rules and hooks.[^issue] A Claude session is reached through a one-shot
`claude -p` relay that is given only `ToolSearch` and `SendMessage`, because
Claude Code has no command that delivers into a running session; it counts as
delivered only on `SendMessage`'s own result. A Codex session is reached through
`codex queue`.

The harness keeps no address book of its own. `msg` reads each agent's own list
of sessions when it sends, in the order the diagram shows. A name must be
letters, digits, `.`, `_` and `-`, so a session whose title has spaces cannot be
messaged until it is renamed. `worktree.sh sessions` shows one repository's
share of the Claude list, found by working directory or by a name that starts
with the repository's scope, with each session's ticket and state.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 260}}}%%
flowchart TB
    accTitle: How agent-harness msg finds the session a message is for
    accDescr: Two live lists hold the sessions a message can reach. Claude Code lists every running Claude session in claude agents --json, with its name, working directory, kind and state; the name comes from claude -n, /rename, the session-title hook or the session's branch. Codex records every thread in the threads table of its state database, with its id, name, archived flag and the kind of thread it is, and its daemon holds the threads it has loaded; Codex's rename-thread gives a thread its name. agent-harness msg accepts only a name of letters, digits, dots, underscores and hyphens. It first counts the Claude sessions with exactly that name: one means a relay delivers with SendMessage; more than one means the message is not sent. With none it asks codex queue for the name: if the Codex daemon has it, the message is queued by name. If Codex answers that no session is active, msg filters the newest thread store for unarchived threads with exactly that name that are not a subagent's or a guardian review's: one id means it is queued by id and the thread's client delivers it; none or several means it is not sent.
    CS["A Claude session starts,<br/>named by claude -n, /rename,<br/>session-title hook or its branch"]
    XS["A Codex thread starts;<br/>rename-thread names it"]
    CL["Claude's live list<br/>claude agents --json:<br/>name, cwd, kind, state"]
    XD["Codex daemon<br/>threads it has loaded"]
    XT["Codex thread store<br/>threads table: id, name,<br/>archived, thread_source"]
    M["agent-harness msg<br/>name: letters, digits, . _ -"]
    CS -->|"Listed while it runs"| CL
    XS -->|"Recorded"| XT
    XS -->|"Held while loaded"| XD
    M -->|"Counts exact<br/>name matches"| D1{"Claude sessions<br/>with this name?"}
    CL -->|"Searched"| D1
    D1 -->|"One"| R["Relay delivers<br/>with SendMessage"]
    D1 -->|"More than one"| X["Not sent"]
    D1 -->|"None"| D2{"Does the Codex<br/>daemon have it?"}
    XD -->|"Searched"| D2
    D2 -->|"Yes"| QN["Queued by name"]
    D2 -->|"No active session"| F["Filter: unarchived,<br/>not a subagent or<br/>guardian review, exact name"]
    XT -->|"Searched,<br/>newest store"| F
    F -->|"One id"| QI["Queued by id;<br/>its client delivers"]
    F -->|"None or several"| X
```

*How `msg` finds a session, as built; draft, for review, 27 Dec 2026. Baseline:
`273db6a`, `bin/agent-msg.sh`. Every edge is solid: each step was read in the code.
Not shown: a Claude list that cannot be read or is not exactly one list, which stops the send before Codex
is tried, and what each session does with the message. Rendered with Mermaid in
Chrome at 880 px; not yet looked at on GitHub.*

A message queued by id to a thread open in the Codex VS Code extension was
delivered by the extension, and Codex refused to resume a second copy beside
it; whether `msg` finds such a thread by name is unverified.[^vscode] A thread
with no stored name cannot be found by `msg` by name, which is why it signs
with its id.

Because both agents usually post as one GitHub account, every PR or issue body
and every comment an agent writes carries an `Agent:` line naming the agent
and the session. That line is how `review-merge-queue` tells a PR's author from
the queue and knows where to ring.[^issue]

The ideas behind session messages are in
[session message principles](session-message-principles.md).

Not to be confused with a [managed agent](managed-agents.md), which is a
subagent inside one session, or with a mid-flight handoff, which is a comment
on the ticket and needs no message at all.

[^rule]: Session messages rule, `rules/session-messages.md`.
[^issue]: Issue #318, the design and its verified routes.
[^names]: Issue #312, the session naming convention.
[^vscode]: Issue #347, the VS Code queue check of 16 Dec 2026.
[^print]: Issue #416, the print form.
[^nameless]: Issue #384, the nameless Codex thread, and the check that a Codex shell carries its thread id.
