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
  - id: gating
    resource: https://github.com/jamesernet/agent-harness/issues/750
    title: "A Codex or Claude review of the other tool's work can gate a merge, on the paired tier equal to the session model"
  - id: approvals
    resource: https://github.com/jamesernet/agent-harness/blob/47fb465522ca890433ef1b1f3911926dcee681f9/rules/behavioral-guidelines.md
    title: "Behavioral guidelines, the Approvals rule"
---

# Subagent models

A subagent is sized by its role, not by whoever launches it (decided on
#530).[^decision] A [managed agent](managed-agents.md) runs on the model the
routing table in `agents/README.md` pins for it, whoever launches it and
without a question, even when the pin is larger than the launcher's model.
On Claude Code the pin holds while `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset:
set to `1`, it made the default subagent model replace a pin.[^force] The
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

A merge-gating review may also be a run of the other coding agent: Codex
launched from a Claude Code session, or Claude Code from a Codex one. It runs on
the other tool's model at the session model's tier in the pairing below, named
at launch and without a question. It is briefed as any gating review is, with no
authoring context, and writes only inside a throwaway copy of the pull request's
head; the session posts its verdict. No other family gives one: a Grok, Gemini
or local model's answer stays advisory.[^gating]

Work no role covers runs on the smallest model that can do it, named
explicitly and smaller than the launcher's own, ranked by the order the rule
gives. Before launching it on an equal or larger model, the agent asks the
user, giving the task, why a smaller model will not do, the model and the
number of agents. That approval, like any other, covers only the action and
the effects the agent described.[^approvals] Where `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is
unset, a machine's default subagent model only supplies a model when a launch
names none.[^rule]

![Decision tree, as of #570, #532, #427, #750, #751, #819 and #832: only the main session launches a gating role, the reviewer and integration-reviewer agents are gating roles, and a subagent that needs a gating review or a design reports back; a run of the other coding agent that does not gate a merge is covered by no role and goes straight to the size check; a per-PR review of a pull request that has already merged skips the role steps and goes straight to the size check; a reviewer, integration reviewer or design-it-twice agent runs on the session model, named at launch or by a role pinned to it, and asks if neither is possible or the role is pinned to another model, or on Claude Code if `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is set, and a merge-gating review by the other coding agent runs on its model at the session model's tier, and asks where it has no model at that tier or the session model has none; a run of any other family never gates a merge; a managed role launches on its pin whoever launches it, and asks above the pin; on Claude Code, the pin holds while `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset; work no role covers launches the smallest capable model, smaller than yours, comparing the other agent's models by tier and any other model by its declared tier, or asks the user when none can be named; on either path a model outside Claude and Codex first meets `models check`, where ask asks the user and refuse stops the launch.](subagent-models-decision.svg)

*The rule's decision tree, as designed; draft, for review, 29 Dec 2026, updated 1 Jan 2027.
Baseline: `841fec1`, `rules/subagent-models.md` and `agents/README.md`, which
gives the pins. Re-checked at `841fec1`: #840 is the change for #832 described
next, and neither file has changed since, so no node changes. Changed for #832, as it qualifies the rule and README: the
footer, the text equivalent and the alt text say that on Claude Code a pin holds
while `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset, and no node changes, since
the agent's step is unchanged: it still launches the role without asking. Re-checked at `f92f645`: #819 made a gating launch on Claude
Code ask when `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is set, and the gating box now
says so; #800 changed `agents/README.md`'s text on force and effort but no pin.
Re-checked at `8c800a9`, as #750 changes the rule and README: the first decision no longer sends a
merge-gating review by the other coding agent to the size check, and the gating
box names that run's model, the other tool's at the session's tier, asks where
there is none, and never takes another family. Earlier re-checks still hold:
#607 added the orchestrator, a main session that the tree does not size and
that changed no subagent's pin; the first decision also asks about a run of the
other coding agent, which the text equivalent has described since #579; and at
`4718b86`, after #794 gave models outside Claude and Codex a declared tier and a
data rule, the green node for the smallest capable model gives such a model its
declared tier and says that `models check` comes first, where ask asks the user
and refuse stops, and the amber node says the check applies on the ask path
too. Rendered in Chrome at 940 px and at twice that.*

Any other run of the other coding agent, through [delegation](delegation.md) or an
advisory second opinion, is work no role covers: `agent-harness delegate` requires `--model`,
and the skills pass the model to the other CLI.[^cross] The rule compares the
two tools' models by tier: `fable` with gpt-6.3, `opus` with gpt-6.2, `sonnet`
with gpt-6.1, `haiku` with `gpt-6-luna` and older. The pairing is a working
judgment, not a measurement.[^rule]

Any other model, such as Grok, Gemini or a local model, has a tier only where
the owner's private, per-machine declaration gives it one, in the file the Git
key `llmctx.modelTiers` names. `agent-harness models check` reads that
declaration and the repository's work context, and gives one verdict: run,
ask or refuse. Where the work context turns code egress off, only a model
declared local runs; where it does not say, the verdict is ask. get-second-opinion runs the check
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

![Where each setting is defined and installed, as designed at agent-harness d643613: build-adapters writes a link to rules/subagent-models.md into Claude's CLAUDE.md and Codex's AGENTS.md, read when work is delegated; agents install copies agents/*.md to Claude as Markdown and renders only reviewer and scout as TOML for Codex, where reviewer pins gpt-6.1-sol at high effort and scout pins gpt-6-luna; the orchestrator, a Claude main-session role pinned to fable, is copied with the other definitions and has no Codex counterpart; a personal overlay outside this repository sets Codex's [agents] default for a subagent that names no model, not checked here. The agent-harness pieces reach a machine only after a release is pinned and installed.](subagent-models-placement.svg)

*Where each setting is defined and installed, as designed; draft, for review,
29 Dec 2026. Baseline: `d643613`, `rules/subagent-models.md`,
`bin/build-adapters.sh`, `bin/lib/agents.sh`, `agents/README.md` and
`agents/orchestrator.md`; re-checked after #607 added the orchestrator, and
again at `57d2663`, where #742 changed only a cleanup trap in `bin/build-adapters.sh`;
re-checked at `4718b86`, where #794 added to the rule a bullet on models outside Claude
and Codex but changed no pin and not which file the adapters link, so no node changes;
and at `8c800a9` for #750, which adds a bullet on cross-tool gating reviews and moves
no setting; and at `f92f645`, where #800 and #819 added text on the force
variable to `agents/README.md` and the rule but changed no pin and no adapter
link, and #800, #797 and #820 changed other sections of `docs/operations.md`,
not Model tiers, so no node changes. Re-checked at `d643613`: #830 changed the Provider accounts section of
`docs/operations.md` and #823 a caption under Model tiers, not its text on the
tier declaration, so no node changes. The figure does not draw the private model-tier declaration #751 added,
which `docs/operations.md` "Model tiers" describes. The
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
[^gating]: Issue #750, a merge-gating review by the other coding agent at the
    paired equal tier, from #741 decision 2.
[^codex-pin]: Issue #427, four Codex 0.178.0 runs in its `multi_agent` mode (not
    `multi_agent_v2`) on 21 Dec 2026: a role's pin
    wins over a model passed at launch, in both directions.
