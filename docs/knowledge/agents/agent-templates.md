---
type: Concept
title: Agent templates
description: Single-file personas a project copies into its own agent directory and then deepens against real work.
tags: [agents, templates]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: templates
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/templates/agents/README.md
    title: "Agent templates"
---

# Agent templates

An agent template is one file under `templates/agents/`. A project copies it
into its own agent directory, or a person into an account's, and then deepens it
against the work it is doing.[^templates]

A template is a point of view, where a skill is a procedure: who is looking,
what they are tuned to notice, and what they will refuse to do. The same
codebase read through two templates returns two different lists, and that is the
point. Where a template's job overlaps a skill, the template defers to the
skill.[^templates]

The README there states their status plainly: they are shells, each useful on a
first run and none yet hardened against a real engagement.[^templates] It is
the authority for the list and for the shape of a template.

Rules that apply to every agent do not belong in a template. They live in
`rules/` and reach an agent through the installed
[tool adapter](../language/tool-adapter.md).[^templates]

The harness installs none of these; compare
[managed agents](managed-agents.md). Several personas run together are a
[team](teams.md).

[^templates]: Agent templates, `templates/agents/README.md`.
