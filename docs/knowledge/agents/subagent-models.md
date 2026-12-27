---
type: Concept
title: Subagent models
description: How an agent chooses the model a subagent runs on, by its role or, for work no role covers, against its caller, and where each model setting is defined and installed for Claude Code and Codex.
tags: [agents, install]
generated: { by: "process:codex", at: 2026-12-22T09:43:36Z }
status: draft
sources:
  - id: rule
    resource: https://github.com/jamesernet/agent-harness/blob/2855fb8631d75306278012a2d8857e80c3a78c77/rules/subagent-models.md
    title: "Subagent models rule"
  - id: agents
    resource: https://github.com/jamesernet/agent-harness/blob/2855fb8631d75306278012a2d8857e80c3a78c77/agents/README.md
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
  - id: decision
    resource: https://github.com/jamesernet/agent-harness/issues/530#issuecomment-7987361487
    title: "A subagent is sized by its role, not by whoever launches it"
  - id: issue
    resource: https://github.com/jamesernet/agent-harness/issues/376
    title: "Subagents default to the smallest capable model"
  - id: cross
    resource: https://github.com/jamesernet/agent-harness/issues/379
    title: "agent-harness delegate and get-second-opinion can name the child's model"
---

# Subagent models

A subagent is sized by its role, not by whoever launches it (decided on
#530).[^decision] A [managed agent](managed-agents.md) runs on the model the
routing table in `agents/README.md` pins for it, whoever launches it and
without a question, even when the pin is larger than the launcher's model. The
agent asks the user before a launch goes above that pin. A subagent never
inherits the session's model silently.[^rule][^agents]

The gating roles are pinned to the session model: a fresh reviewer whose
verdict gates a merge, the integration reviewer whose verdict gates closing a
parent plan, and codebase-design's design-it-twice agents. Only the
main session launches one, and the `reviewer` and `integration-reviewer` agents count as gating roles; a subagent that needs a gating review reports back. They
launch with the session model named, passed at launch or pinned by their role,
whether or not a default subagent model is configured. That needs no question;
if neither way is possible, or the role pins a different model, the agent
asks.[^rule] On Codex, a model passed at launch does not change a pinned
role's model at all.[^codex-pin] `agents/README.md` records why each gating
role keeps the session model.[^agents] A per-PR review of a pull request that has
already merged gates no merge, so it is not sized as a gating launch: it is sized as
work no role covers, even through a pinned role.[^rule]

Work no role covers runs on the smallest model that can do it, named
explicitly and smaller than the launcher's own, ranked by the order the rule
gives. Before launching it on an equal or larger model, the agent asks the
user, giving the task, why a smaller model will not do, the model and the
number of agents. An approval covers only that scope. A machine's default
subagent model only supplies a model when a launch names none.[^rule]

![Decision tree, as of #570, #532 and #427: only the main session launches a gating role, the reviewer and integration-reviewer agents are gating roles, and a subagent that needs a gating review or a design reports back; a run of the other coding agent is covered by no role and goes straight to the size check; a per-PR review of a pull request that has already merged skips the role steps and goes straight to the size check; a reviewer, integration reviewer or design-it-twice agent runs on the session model, named at launch or by a role pinned to it, and asks if neither is possible or the role is pinned to another model; a managed role launches on its pin whoever launches it, and asks above the pin; work no role covers launches the smallest capable model, smaller than yours and comparing the other agent's models by tier, or asks the user when none can be named.](subagent-models-decision.svg)

*The rule's decision tree, as designed; draft, for review, 23 Dec 2026.
Baseline: `f12d036`, `rules/subagent-models.md`. The figure's own line names
`2855fb8`, the branch commit #599 merged as `f12d036`; the rule is the same in both.*

A run of the other coding agent, through [delegation](delegation.md) or a second
opinion, is work no role covers: `agent-harness delegate` requires `--model`,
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

*Where each setting is defined and installed, as of v0.28.1; draft, for review,
17 Dec 2026. Baseline: `7fbc0e2`, `rules/behavioral-guidelines.md`,
`bin/build-adapters.sh`, `bin/lib/agents.sh` and `agents/README.md`. The overlay's
part comes from outside this repository. Out of date: #569 records what has
changed since, and #608 redraws it.*

`scout` pins `gpt-6-luna`. `reviewer` pins the owner's Codex session model and
`high` effort, so a configured default cannot replace the review that gates a merge; that pin has
to follow the session model when it changes.[^agents] The overlay's `[agents]`
default is applied by workstation's `codex-settings.py`.[^overlay] Codex model
names carry a version, and the rule ranks them by version, not by a published
size.[^rule]

[^rule]: Subagent models, `rules/subagent-models.md`.
[^decision]: Issue #530, the owner's decision of 23 Dec 2026 to size a subagent by
    its role, carried out in #570.
[^agents]: Agents reference, `agents/README.md`.
[^cross]: Issue #379, the model option for a run of the other coding agent.
[^overlay]: Codex subagent defaults, workstation #77: the mechanism, merged in
    workstation #78. The value that issue gives is not the one merged.
[^codex-pin]: Issue #427, four Codex 0.178.0 runs in its `multi_agent` mode (not
    `multi_agent_v2`) on 21 Dec 2026: a role's pin
    wins over a model passed at launch, in both directions.
[^config]: workstation-config #166, the owner's value: `gpt-6-luna` at medium
    effort.
