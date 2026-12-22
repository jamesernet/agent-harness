---
type: Concept
title: Subagent models
description: How an agent chooses the model a subagent runs on, the two exceptions that keep the session model, and where each model setting is defined and installed for Claude Code and Codex.
tags: [agents, install]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-17T01:30:00Z }
status: draft
sources:
  - id: rule
    resource: https://github.com/jamesernet/agent-harness/blob/4c3e95d836452e90e11be0a2161ecc74af5a53b0/rules/behavioral-guidelines.md
    title: "Behavioral guidelines, Subagent models"
  - id: agents
    resource: https://github.com/jamesernet/agent-harness/blob/47e6454eae4720815880616da34351aa4ca1c7bb/agents/README.md
    title: "Agents reference"
  - id: overlay
    resource: https://github.com/jamesernet/workstation/issues/77
    title: "Codex subagent defaults"
  - id: config
    resource: https://github.com/jamesernet/workstation-config/pull/166
    title: "Codex subagents that name no model default to gpt-6-luna at medium effort"
  - id: codex-pin
    resource: https://github.com/jamesernet/agent-harness/issues/427
    title: "Subagent models page cites the merged overlay value, and the pin-mismatch case is checked on Codex"
  - id: issue
    resource: https://github.com/jamesernet/agent-harness/issues/376
    title: "Subagents default to the smallest capable model"
  - id: cross
    resource: https://github.com/jamesernet/agent-harness/issues/379
    title: "agent-harness delegate and get-second-opinion can name the child's model"
---

# Subagent models

A subagent runs on the smallest model that can do its work, named explicitly
and smaller than the session's own model, ranked by the order the rule
gives. It never inherits the session's model
silently. Before launching one on an equal or larger model, the agent asks the
user, giving the task, why a smaller model will not do, the model and the number
of agents. An approval covers only that scope.[^rule]

Two kinds of work keep the session model: a fresh reviewer whose verdict gates
a merge, and codebase-design's design-it-twice agents. The list is closed and
named by role, so it holds under Codex too. They launch with the session model
named, passed at launch or pinned by their role, whether or not a default
subagent model is configured. That needs no question; if neither way is
possible, or the role pins a different model, the agent asks.[^rule] On Codex,
a model passed at launch does not change a pinned role's model at all.[^codex-pin]
`agents/README.md` records why each exception exists.[^agents] Any other
[managed agent](managed-agents.md) whose pinned model is no larger than the
session's launches on that pin without a question, except for a review of a
pull request that has already merged: it gates no merge, so the agent asks
before running it on an equal or larger model, even through a pinned
role.[^rule]

![Decision tree, as of #444 and #427: a run of the other coding agent goes through the same tree; a merge-gating reviewer or design-it-twice agent keeps the session model, named at launch for a role with no pin or by a role pinned to it, and asks if neither is possible or the role is pinned to another model; a review of a pull request that has already merged skips the pinned-agent step and goes straight to the size check, and a role pinned at or above your model does not give it a smaller one; a managed agent pinned at or below the session's model launches on its pin; otherwise launch the smallest capable model, comparing the other agent's models by tier, or ask the user when none can be named.](subagent-models-decision.svg)

A run of the other coding agent, through [delegation](delegation.md) or a second
opinion, follows the same rule: `agent-harness delegate` requires `--model`,
and the skills pass the model to the other CLI.[^cross] The rule compares the
two tools' models by tier: `fable` with gpt-6.3, `opus` with gpt-6.2, `sonnet`
with gpt-6.1, `haiku` with `gpt-6-luna` and older. The pairing is a working
judgment, not a measurement.[^rule]

## Where each setting lives

The rule reaches both tools through their [tool adapters](../language/tool-adapter.md).
The managed agents carry the per-role models for both tools. A Codex role pins
its model with `codex-model:`, written into the rendered TOML.[^agents] Codex
also applies a default to any subagent that names no model. That default is a
person's choice, so it lives in their workstation overlay, not here.[^overlay][^config]

![Where each setting is defined and installed, as of 2026-12-17 with agent-harness #377 and #381 merged and released in v0.28.0, and workstation #78 and workstation-config #166 merged: the rule in behavioral-guidelines.md is imported into Claude's CLAUDE.md and inlined into Codex's AGENTS.md; agents/*.md is copied to Claude and rendered as TOML for Codex, where scout gets gpt-6-luna and reviewer gets gpt-6.1-sol; the overlay's codex/model-defaults.toml sets Codex's [agents] default subagent model to gpt-6-luna. The agent-harness pieces arrive only after a release is pinned and installed.](subagent-models-placement.svg)

`scout` pins `gpt-6-luna`. `reviewer` pins the owner's Codex session model and
`high` effort, so a configured default cannot replace the review that gates a merge; that pin has
to follow the session model when it changes.[^agents] The overlay's `[agents]`
default is applied by workstation's `codex-settings.py`.[^overlay] Codex model
names carry a version, and the rule ranks them by version, not by a published
size.[^rule]

[^rule]: Behavioral guidelines, Subagent models, `rules/behavioral-guidelines.md`.
[^agents]: Agents reference, `agents/README.md`.
[^cross]: Issue #379, the model option for a run of the other coding agent.
[^overlay]: Codex subagent defaults, workstation #77: the mechanism, merged in
    workstation #78. The value that issue gives is not the one merged.
[^codex-pin]: Issue #427, four Codex 0.178.0 runs in its `multi_agent` mode (not
    `multi_agent_v2`) on 21 Dec 2026: a role's pin
    wins over a model passed at launch, in both directions.
[^config]: workstation-config #166, the owner's value: `gpt-6-luna` at medium
    effort.
