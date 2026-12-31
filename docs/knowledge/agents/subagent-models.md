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
  - id: force
    resource: https://github.com/jamesernet/agent-harness/issues/568#issuecomment-8236475068
    title: "Native measurement of CLAUDE_CODE_SUBAGENT_MODEL_FORCE on Claude Code 2.1.352"
  - id: tiers
    resource: https://github.com/jamesernet/agent-harness/issues/751
    title: "Models outside Claude and Codex get a tier from private per-machine configuration"
  - id: approvals
    resource: https://github.com/jamesernet/agent-harness/blob/47fb465522ca890433ef1b1f3911926dcee681f9/rules/behavioral-guidelines.md
    title: "Behavioral guidelines, the Approvals rule"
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
asks.[^rule] On Claude Code, the agent first checks that
`CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset, and asks if it is set:
measured on 2.1.352 with it set to `1`, it made the default subagent model
replace a role's pin and its `inherit`, the merge-gating reviewer's
included.[^force] On Codex, a model passed at launch does not change a pinned
role's model at all.[^codex-pin] `agents/README.md` records why each gating
role keeps the session model.[^agents] A per-PR review of a pull request that has
already merged gates no merge, so it is not sized as a gating launch: it is sized as
work no role covers, even through a pinned role.[^rule]

Work no role covers runs on the smallest model that can do it, named
explicitly and smaller than the launcher's own, ranked by the order the rule
gives. Before launching it on an equal or larger model, the agent asks the
user, giving the task, why a smaller model will not do, the model and the
number of agents. That approval, like any other, covers only the action and
the effects the agent described.[^approvals] A machine's default subagent model
only supplies a model when a launch names none.[^rule]

![Decision tree, as of #570, #532, #427, #751 and #819: only the main session launches a gating role, the reviewer and integration-reviewer agents are gating roles, and a subagent that needs a gating review or a design reports back; a run of the other coding agent is covered by no role and goes straight to the size check; a per-PR review of a pull request that has already merged skips the role steps and goes straight to the size check; a reviewer, integration reviewer or design-it-twice agent runs on the session model; on Claude Code the agent first checks that `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset and asks the user if it is set; then the agent names the session model at launch or uses a role pinned to it, and asks if neither is possible or the role is pinned to another model; a managed role launches on its pin whoever launches it, and asks above the pin; work no role covers launches the smallest capable model, smaller than yours, comparing the other agent's models by tier and any other model by its declared tier, or asks the user when none can be named; on either path a model outside Claude and Codex first meets `models check`, where ask asks the user and refuse stops the launch.](subagent-models-decision.svg)

*The rule's decision tree, as designed; draft, for review, 29 Dec 2026, updated 31 Dec 2026.
Baseline: `de765e8`, `rules/subagent-models.md` and `agents/README.md`, which
gives the pins; re-checked after #607 added the orchestrator, a main session
that the tree does not size and that changed no subagent's pin, and it still
holds. The first decision also asks about a run of the other coding agent: the
text equivalent has described that path since #579, and the image now draws
it. Re-checked at `4718b86` after #794 gave models outside Claude and Codex a declared tier
and a data rule: the other nodes still hold. The green node for the smallest
capable model now gives such a model its declared tier and says that `models check`
comes first, where ask asks the user and refuse stops; the amber node says the
check applies on the ask path too. Re-checked at `de765e8` after #819 added a check
before a gating launch: the green node for a gating role now starts with it, on
Claude Code, where a set `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` means asking the
user. #800 only described the variable, and the other nodes still hold. Rendered
in Chrome at 940 px, at twice that and on a dark page.*

A run of the other coding agent, through [delegation](delegation.md) or a second
opinion, is work no role covers: `agent-harness delegate` requires `--model`,
and the skills pass the model to the other CLI.[^cross] The rule compares the
two tools' models by tier: `fable` with gpt-6.3, `opus` with gpt-6.2, `sonnet`
with gpt-6.1, `haiku` with `gpt-6-luna` and older. The pairing is a working
judgment, not a measurement.[^rule]

Any other model, such as Grok, Gemini or a local model, has a tier only where
the owner's private, per-machine declaration gives it one, in the file the Git
key `llmctx.modelTiers` names. `agent-harness models check` reads that
declaration and the repository's work context, and gives one verdict: run,
ask or refuse. A hosted model needs code egress allowed, and only a model
declared local runs where egress is off. get-second-opinion runs the check
before asking Grok, and `delegate --local` refuses what it refuses.[^tiers] The
check's own decision tree is in [Model tiers](../../operations.md#model-tiers).

## Where each setting lives

The rule reaches both tools through their [tool adapters](../language/tool-adapter.md).
The managed agents carry the per-role models for both tools. A Codex role pins
its model with `codex-model:`, written into the rendered TOML.[^agents] Codex
also applies a default to any subagent that names no model. That default is a
person's choice, so it lives in their workstation overlay, not here. The owner's
overlay sets `gpt-6-luna` at medium effort; it is private, so this page does not
link it.

![Where each setting is defined and installed, as designed at agent-harness de765e8: build-adapters writes a link to rules/subagent-models.md into Claude's CLAUDE.md and Codex's AGENTS.md, read when work is delegated; agents install copies agents/*.md to Claude as Markdown and renders only reviewer and scout as TOML for Codex, where reviewer pins gpt-6.1-sol at high effort and scout pins gpt-6-luna; the orchestrator, a Claude main-session role pinned to fable, is copied with the other definitions and has no Codex counterpart; a personal overlay outside this repository sets Codex's [agents] default for a subagent that names no model, not checked here. The agent-harness pieces reach a machine only after a release is pinned and installed.](subagent-models-placement.svg)

*Where each setting is defined and installed, as designed; draft, for review,
29 Dec 2026, updated 31 Dec 2026. Baseline: `de765e8`, `rules/subagent-models.md`,
`bin/build-adapters.sh`, `bin/lib/agents.sh`, `agents/README.md` and
`agents/orchestrator.md`; re-checked after #607 added the orchestrator, and
again at `57d2663`, where #742 changed only a cleanup trap in `bin/build-adapters.sh`;
re-checked at `4718b86`, where #794 added to the rule a bullet on models outside Claude
and Codex but changed no pin and not which file the adapters link, so no node changes;
re-checked at `de765e8`, where #819 described
`CLAUDE_CODE_SUBAGENT_MODEL_FORCE` in the rule and #800 in `agents/README.md`. It
is a machine-local setting the diagram does not place, like Claude Code's default
subagent model, `CLAUDE_CODE_SUBAGENT_MODEL`. Neither PR changed a pin in `agents/` or which
file the adapters link, so no node changes. The
overlay's part comes from outside this repository and was not checked; its
arrow is dashed. Rendered in Chrome at 920 px and at twice that.*

The orchestrator is for a Claude main session, launched with
`claude --agent orchestrator`; it pins `fable`, and it has no native Codex
role.[^agents] `scout` pins `gpt-6-luna`. `reviewer` pins the owner's Codex session model and
`high` effort, so a configured default cannot replace the review that gates a merge; that pin has
to follow the session model when it changes.[^agents] The overlay's `[agents]`
default is applied by workstation's `codex-settings.py`. Codex model
names carry a version, and the rule ranks them by version, not by a published
size.[^rule]

[^rule]: Subagent models, `rules/subagent-models.md`.
[^decision]: Issue #530, the owner's decision of 23 Dec 2026 to size a subagent by
    its role, carried out in #570.
[^agents]: Agents reference, `agents/README.md`.
[^approvals]: Behavioral guidelines, `rules/behavioral-guidelines.md`, the Approvals
    rule.
[^cross]: Issue #379, the model option for a run of the other coding agent.
[^force]: Issue #568, a native measurement on Claude Code 2.1.352: with the value
    `1`, the default subagent model replaced `reviewer`'s `inherit` and
    `prose-reviewer`'s `sonnet` pin; with the value `opus`, nothing moved.
[^tiers]: Issue #751, per-machine tiers and the data rule for models outside Claude
    and Codex, from #741 decisions 3 to 5.
[^codex-pin]: Issue #427, four Codex 0.178.0 runs in its `multi_agent` mode (not
    `multi_agent_v2`) on 21 Dec 2026: a role's pin
    wins over a model passed at launch, in both directions.
