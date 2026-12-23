---
type: Concept
title: Tool adapter
description: The generated instruction entry point that carries shared rules to one runner, installed into an account or rendered for inspection.
tags: [language, install]
generated: { by: "process:codex", at: 2026-12-23T08:39:46Z }
status: draft
sources:
  - id: routing
    resource: https://github.com/jamesernet/agent-harness/issues/336
    title: "Either supported coding tool can own work"
  - id: builder
    resource: https://github.com/jamesernet/agent-harness/blob/2db7ee9790cc8fd3346f0cab2f59c78bf2d4b63c/bin/build-adapters.sh
    title: "Adapter builder"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Data flow, now in the operations reference"
  - id: standards
    resource: https://github.com/jamesernet/agent-harness/blob/45e1ddec4349afefd5a518b27bdfc44d4712e15f/standards/README.md
    title: "Deliverable standards index"
  - id: runners
    resource: https://github.com/jamesernet/agent-harness/blob/2db7ee9790cc8fd3346f0cab2f59c78bf2d4b63c/docs/runner-adapters.md
    title: "Runner integration outputs and limits"
  - id: gemini
    resource: https://github.com/jamesernet/agent-harness/blob/2db7ee9790cc8fd3346f0cab2f59c78bf2d4b63c/bin/gemini-hooks/gemini-gate.sh
    title: "Gemini CLI protocol adapter"
---

# Tool adapter

A **tool adapter** is an instruction entry point generated for one runner.
Claude Code receives `CLAUDE.md` and Codex receives `AGENTS.md` through managed
installation. Grok has an explicit rendered `AGENTS.md` entry point without a
managed account or hook installation. Gemini CLI has rendered `GEMINI.md`
instructions and hook settings for manual wiring, with no managed installation
or verified native behavior.[^gemini] All use canonical shared rules.[^runners]

Shared rules let either supported coding tool own implementation, orchestration
and review. Tool-specific mechanics, including hooks, approvals and session
addressing, belong in the active adapter. A missing integration is stated as a
limitation of the harness rather than a claim that the tool lacks the capability.[^routing]

The managed adapters are built differently because the tools differ. Claude Code supports
`@import`, so its adapter names the rules files by path. Codex does not, so its
adapter has the same files concatenated inline.[^builder]

An adapter also names references by path for reading on demand rather than in
every session: the Git workflow, the session messages rule and the materials flow under
`rules/`, the subagent model rule before delegation, and each
[deliverable standard](deliverable-standard.md) under `standards/`.[^standards]
It names the agent-harness command by absolute path too. Rules and skills refer
to "the agent-harness command named in your tool adapter" because they are read
in every repository, where neither `bin/agent-harness` nor a bare
`agent-harness` resolves. The builder, `bin/build-adapters.sh`,
refuses to write a path it cannot read, or a command it cannot run.

Managed adapters are never edited in place. Change the source, rebuild with
`agent-harness install`, and verify with `agent-harness doctor`.[^readme]
`agent-harness runner render` prints instructions without installing or
consulting account registration; Grok uses references to avoid truncating a
long rule file. Inspect native discovery separately.[^runners] Why the by-path form
needs care is in [Source to installed](../install/data-flow.md).

[^builder]: Adapter builder, `bin/build-adapters.sh`.
[^readme]: Original README, Data flow; now in `docs/operations.md`, Data flow.
[^standards]: Deliverable standards index, `standards/README.md`.

[^routing]: Shared work ownership, issue 336.
[^runners]: Runner integration outputs and limits, `docs/runner-adapters.md`.
[^gemini]: Gemini CLI protocol adapter, `bin/gemini-hooks/gemini-gate.sh`; integration limits in `docs/runner-adapters.md`.
