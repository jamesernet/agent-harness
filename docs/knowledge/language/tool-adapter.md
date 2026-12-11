---
type: Concept
title: Tool adapter
description: The generated instruction file in each account that carries the shared rules to one tool.
tags: [language, install]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-10T22:30:00Z }
status: draft
sources:
  - id: builder
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/build-adapters.sh
    title: "Adapter builder"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "README, Data flow"
  - id: standards
    resource: https://github.com/jamesernet/agent-harness/issues/200
    title: "Candidate deliverable standards"
---

# Tool adapter

A **tool adapter** is the instruction file generated into an account for one
tool: `CLAUDE.md` for Claude Code and `AGENTS.md` for Codex. Both come from the
files under `rules/`.[^readme]

The two are built differently because the tools differ. Claude Code supports
`@import`, so its adapter names the rules files by path. Codex does not, so its
adapter has the same files concatenated inline.[^builder]

An adapter also names, by path, references that are read on demand and never
loaded: the Git workflow under `rules/`, and each
[deliverable standard](deliverable-standard.md) under `standards/`.[^standards]
The builder, `bin/build-adapters.sh`, refuses to write a path it cannot read.

An adapter is never edited in place. Change the source, rebuild with
`llmctx install`, and verify with `llmctx doctor`.[^readme] Why the by-path form
needs care is in [Source to installed](../install/data-flow.md).

[^builder]: Adapter builder, `bin/build-adapters.sh`.
[^readme]: README, Data flow, `README.md`.
[^standards]: Candidate deliverable standards, issue 200.
