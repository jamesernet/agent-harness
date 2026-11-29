---
type: Concept
title: Agent template and team
description: An agent template is one persona copied into a project; a team is several personas run together by their own code.
tags: [language, agents]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: templates
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/templates/agents/README.md
    title: "Agent templates"
  - id: teams
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/templates/teams/README.md
    title: "Teams"
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
---

# Agent template and team

An **agent template** is a single file under `templates/agents/` that a project
copies into its own agent directory and then deepens. It is one point of
view.[^templates] It was once called an agent profile; that phrase is retired
because "profile" already means something else (see
[Words that are always qualified](qualified-words.md)).

A **team** is a directory under `templates/teams/`: several personas, a brief
they all read, rules for how they argue, and code that schedules them. It runs
on its own and never publishes, deploys or merges.[^teams] It was once called a
pack.[^adr]

Neither is installed by the harness. The agents that are installed are
[managed agents](../agents/managed-agents.md).

[^templates]: Agent templates, `templates/agents/README.md`.
[^teams]: Teams, `templates/teams/README.md`.
[^adr]: ADR-003, naming.
