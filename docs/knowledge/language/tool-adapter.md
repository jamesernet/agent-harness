---
type: Concept
title: Tool adapter
description: The generated instruction file in each account that carries the shared rules to one tool.
tags: [language, install]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-11T08:00:00Z }
status: draft
sources:
  - id: routing
    resource: https://github.com/jamesernet/agent-harness/issues/336
    title: "Either supported coding tool can own work"
  - id: builder
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/build-adapters.sh
    title: "Adapter builder"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "README, Data flow"
  - id: standards
    resource: https://github.com/jamesernet/agent-harness/blob/45e1ddec4349afefd5a518b27bdfc44d4712e15f/standards/README.md
    title: "Deliverable standards index"
---

# Tool adapter

A **tool adapter** is the instruction file generated into an account for one
tool: `CLAUDE.md` for Claude Code and `AGENTS.md` for Codex. Both come from the
files under `rules/`.[^readme]

Shared rules let either supported coding tool own implementation, orchestration
and review. Tool-specific mechanics, including hooks, approvals and session
addressing, belong in the active adapter. A missing integration is stated as a
limitation of the harness rather than a claim that the tool lacks the capability.[^routing]

The two are built differently because the tools differ. Claude Code supports
`@import`, so its adapter names the rules files by path. Codex does not, so its
adapter has the same files concatenated inline.[^builder]

An adapter also names, by path, references that are read on demand and never
loaded: the Git workflow, the session messages rule and the materials flow under
`rules/`, and each
[deliverable standard](deliverable-standard.md) under `standards/`.[^standards]
It names the agent-harness command by absolute path too. Rules and skills refer
to "the agent-harness command named in your tool adapter" because they are read
in every repository, where neither `bin/agent-harness` nor a bare
`agent-harness` resolves. The builder, `bin/build-adapters.sh`,
refuses to write a path it cannot read, or a command it cannot run.

An adapter is never edited in place. Change the source, rebuild with
`agent-harness install`, and verify with `agent-harness doctor`.[^readme] Why the by-path form
needs care is in [Source to installed](../install/data-flow.md).

[^builder]: Adapter builder, `bin/build-adapters.sh`.
[^readme]: README, Data flow, `README.md`.
[^standards]: Deliverable standards index, `standards/README.md`.

[^routing]: Shared work ownership, issue 336.
