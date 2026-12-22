---
type: Concept
title: Managed agents
description: Shared subagent instructions installed as native Claude definitions and rendered Codex roles.
tags: [agents, install]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: codex-native
    resource: https://learn.chatgpt.com/docs/agent-configuration/subagents
    title: "Native Codex agent defaults and inherited permissions"
  - id: agents
    resource: https://github.com/jamesernet/agent-harness/blob/47342a049f7d0665061fec69c4270bd0bea10df9/agents/README.md
    title: "Agents reference"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/47342a049f7d0665061fec69c4270bd0bea10df9/README.md
    title: "Original README, Skills and provenance, now in the operations reference"
---

# Managed agents

A managed agent is a subagent definition under `agents/`. An install copies the
canonical Markdown into Claude accounts and renders `reviewer` and `scout` as
native TOML in Codex accounts, reusing the same instruction bodies. A sidecar
marker records ownership, so a file added by hand is preserved and a managed
one is updated or pruned.[^readme]

Claude definitions exist because a skill that spawns subagents otherwise spawns
them on the session's model at the session's effort. The agent file is where that work gets
a default that travels with it; a hook can see a subagent start but cannot
change its model. A caller can still override per call, so it is a default and
not a cap.[^agents]

They are `scout` for read-only enumeration, `reviewer` for an independent
read of code or a diff, `prose-reviewer` for one pass of a prose review, and
`implementer` for one slice built from a brief. The table in `agents/README.md`
is the routing record and the authority for each one's model, effort and turn
budget in Claude Code. A role may pin a Codex model or effort with
`codex-model:` and `codex-effort:` in its frontmatter. `scout` pins a small
model. `reviewer` pins the owner's Codex session model, so that a configured
default subagent model does not replace the model of the review that gates a
merge.
Permissions come from the parent; read-only instructions do not create another
sandbox.[^agents][^codex-native]

The same file records what was learned about briefing them, including that a
reviewer brief should state its budget and that a merge decision gets a fresh
reviewer, never the context that wrote the change.[^agents]

A ceiling on models, where one applies, is not set here. It is written per
account from a [work-context file](../environments/work-context-file.md).

Not to be confused with an
[agent template or a team](../language/agent-template-and-team.md), which are
copied out and never installed.

[^agents]: Agents reference, `agents/README.md`.
[^readme]: Original README, Skills and provenance; now in `docs/operations.md`, Skills and provenance.

[^codex-native]: Codex custom-agent configuration and precedence.
