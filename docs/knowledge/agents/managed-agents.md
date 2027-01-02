---
type: Concept
title: Managed agents
description: Shared agent instructions for delegated work and an orchestrator main session, installed as native definitions.
tags: [agents, install]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: codex-native
    resource: https://learn.chatgpt.com/docs/agent-configuration/subagents
    title: "Native Codex agent defaults and inherited permissions"
  - id: agents
    resource: https://github.com/jamesernet/agent-harness/blob/00ff82638025e3625f5ff5a15341dd83c14521a3/agents/README.md
    title: "Agents reference"
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/2855fb8631d75306278012a2d8857e80c3a78c77/docs/operations.md
    title: "Operations reference, Skills and provenance"
---

# Managed agents

A managed agent is a definition under `agents/`. An install copies the
canonical Markdown into Claude accounts and renders `reviewer` and `scout` as
native TOML in Codex accounts, reusing the same instruction bodies. A sidecar
marker records ownership, so a file added by hand is preserved and a managed
one is updated or pruned.[^ops]

Claude definitions exist because a skill that spawns subagents otherwise spawns
them on the session's model at the session's effort. The agent file is where that work gets
a default that travels with it. A caller can still override per call, so it is
a default and not a cap (whether an override survives
`CLAUDE_CODE_SUBAGENT_MODEL_FORCE` on Claude Code was not measured); a hook that could enforce one is measured but not
shipped.[^agents]

The delegated roles are `scout` for read-only enumeration, `reviewer` for an independent
read of code or a diff, `prose-reviewer` for one pass of a prose review,
`integration-reviewer` for a parent plan across its child PRs,
`implementer` for one slice built from a brief, and `researcher` for one
question answered with sources. The tables in `agents/README.md` are the
routing record and the authority for each one's model, effort, turn budget,
the context it is given and whether it can start agents of its own, in Claude
Code. A subagent launched without one of these roles and without a named
model takes the machine's default subagent model, which the person sets in
their workstation overlay and `agent-harness doctor` reports. The subagent
model rule still sizes such a launch below its caller's model. A role may pin a Codex model or effort with
`codex-model:` and `codex-effort:` in its frontmatter. `scout` pins a small
model. `reviewer` pins the owner's Codex session model and `high` effort, so
that a configured default subagent model or effort does not replace those of
the review that gates a merge.
`integration-reviewer` keeps the main session model and gates closing the
parent even when children have merged. It is launched only by the main session,
with the parent criteria, the complete child set and the overlap report. Its
native Codex definition is not installed: the main session supplies the role
instructions to a fresh agent and explicitly names its session model.
Permissions come from the parent; read-only instructions do not create another
sandbox.[^agents][^codex-native]

`orchestrator` is a Claude main-session definition, excluded from child-role
selection. It preloads `orchestrate`, the sole procedure for coordinating a
plan from its parent issue ledger. Agent installation is independent of skill
selection: select `core` or `all` explicitly before launch so that skill is
available. The default skill bundle stays unchanged. The main-session
compaction window comes from the launch flag, not the definition's
`autoCompactWindow`; the README documents both launch forms. A bounded native
trial observed the Fable model and a fresh session resuming from the ledger.
It did not cover a live install, child dispatch, or the effort that took
effect.[^agents]

The same file records what was learned about briefing them, including that a
reviewer brief should state its budget and that a merge decision gets a fresh
reviewer, never the context that wrote the change.[^agents]

A ceiling on models, where one applies, is not set here. It is written per
account from a [work-context file](../environments/work-context-file.md).

Not to be confused with an
[agent template](../language/agent-template.md), which is copied out and never
installed.

[^agents]: Agents reference, `agents/README.md`.
[^ops]: Operations reference, Skills and provenance, `docs/operations.md`.

[^codex-native]: Codex custom-agent configuration and precedence.
