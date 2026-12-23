---
type: Concept
title: Subagent models
description: How an agent chooses the model a subagent runs on, by its role or, for work no role covers, against its caller, and where each model setting is defined and installed for Claude Code and Codex.
tags: [agents, install]
generated: { by: "process:codex", at: 2026-12-23T15:31:19Z }
status: draft
sources:
  - id: rule
    resource: https://github.com/jamesernet/agent-harness/blob/2855fb8631d75306278012a2d8857e80c3a78c77/rules/subagent-models.md
    title: "Subagent models rule"
  - id: agents
    resource: https://github.com/jamesernet/agent-harness/blob/fbc4d0a7ff08967cef6a5a1fdf0024fcf18d913c/agents/README.md
    title: "Agents reference"
  - id: placement-adapters
    resource: https://github.com/jamesernet/agent-harness/blob/fbc4d0a7ff08967cef6a5a1fdf0024fcf18d913c/bin/build-adapters.sh
    title: "Model-rule links in the Claude and Codex adapters"
  - id: placement-installer
    resource: https://github.com/jamesernet/agent-harness/blob/fbc4d0a7ff08967cef6a5a1fdf0024fcf18d913c/bin/lib/agents.sh
    title: "Canonical Claude definitions and supported native Codex roles"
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

A run of the other coding agent, through [delegation](delegation.md) or a second
opinion, is work no role covers: `agent-harness delegate` requires `--model`,
and the skills pass the model to the other CLI.[^cross] The rule compares the
two tools' models by tier: `fable` with gpt-6.3, `opus` with gpt-6.2, `sonnet`
with gpt-6.1, `haiku` with `gpt-6-luna` and older. The pairing is a working
judgment, not a measurement.[^rule]

## Where each setting lives

The canonical rule lives in `rules/subagent-models.md`. Both [tool adapters](../language/tool-adapter.md)
link to it with an on-demand reading trigger; neither inlines that rule.[^placement-adapters]
`agents install` copies managed Markdown definitions to Claude. Its native
Codex renderer supports only `reviewer` and `scout`, writing each role's
`codex-model:` and `codex-effort:` fields into TOML when set.[^placement-installer]
The orchestrator definition is for a Claude main session; it has no native
Codex role.[^agents] Roleless native defaults remain the owner's external
configuration.[^agents]

![Placement as designed at fbc4d0a7ff08: rules/subagent-models.md reaches both Claude and Codex through an on-demand adapter link; agents install copies managed definitions to Claude and renders only reviewer and scout to native Codex TOML. Orchestrator is a Claude main-session definition. External native defaults and live installation are not verified by this source check.](subagent-models-placement.svg)

Placement baseline: `fbc4d0a7ff08`, 23 Dec 2026; for review. Checked against
the adapter and agent installer source, with the rendered diagram inspected at
720 px and twice that content width. Shows the source design; external default
values, their application and live installation were not checked.[^placement-adapters][^placement-installer]

`scout` pins `gpt-6-luna`. `reviewer` pins the owner's Codex session model and
`high` effort, so a configured default cannot replace the review that gates a merge; that pin has
to follow the session model when it changes.[^agents] The cited overlay change records workstation's `codex-settings.py` applying
the `[agents]` default; this diagram review did not recheck that external
installation or its current values.[^overlay][^config] Codex model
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

[^placement-adapters]: Adapter rule links, `bin/build-adapters.sh`, `render_subagent_models`.
[^placement-installer]: Managed role enumeration and rendering, `bin/lib/agents.sh`.
