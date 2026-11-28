---
type: Concept
title: Managed agents
description: The subagent definitions the harness installs into Claude accounts, so delegated work has a default model, effort and turn budget.
tags: [agents, install]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: agents
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/agents/README.md
    title: "Agents reference"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/README.md
    title: "README, Skills and provenance"
---

# Managed agents

A managed agent is a Claude Code subagent definition under `agents/`. An install
copies each into every Claude account's `agents/` directory and records what it
owns in a sidecar marker, so a file added by hand is preserved and a managed one
is updated or pruned. Codex has no subagent format and gets none.[^readme]

They exist because a skill that spawns subagents otherwise spawns them on the
session's model at the session's effort. The agent file is where that work gets
a default that travels with it; a hook can see a subagent start but cannot
change its model. A caller can still override per call, so it is a default and
not a cap.[^agents]

There are four: `scout` for read-only enumeration, `reviewer` for an independent
read of code or a diff, `prose-reviewer` for one pass of a prose review, and
`implementer` for one slice built from a brief. The table in `agents/README.md`
is the routing record and the authority for each one's model, effort and turn
budget.[^agents]

The same file records what was learned about briefing them, including that a
reviewer brief should state its budget and that a merge decision gets a fresh
reviewer, never the context that wrote the change.[^agents]

A ceiling on models, where one applies, is not set here. It is written per
account from a [work-context file](../environments/work-context-file.md).

Not to be confused with an
[agent template or a team](../language/agent-template-and-team.md), which are
copied out and never installed.

[^agents]: Agents reference, `agents/README.md`.
[^readme]: README, Skills and provenance, `README.md`.
