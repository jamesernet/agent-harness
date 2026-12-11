---
type: Concept
title: Gate, notice and backstop
description: The three kinds of hook, named for what each can do when it fires.
tags: [language, guardrails]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-11T12:00:00Z }
status: draft
sources:
  - id: adr4
    resource: https://github.com/jamesernet/agent-harness/issues/89
    title: "ADR-004, outward actions need a grant"
  - id: settings
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/claude/settings.json
    title: "Managed Claude settings"
  - id: backstop
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/git-hooks/pre-commit
    title: "Git pre-commit backstop"
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
---

# Gate, notice and backstop

Hooks are named by kind, and the kind says what the hook is able to do.[^adr]

- A **gate** is a Claude `PreToolUse` hook. It runs before a tool call and can
  refuse it. The four gates are registered in `claude/settings.json`.[^settings][^adr4]
- A **notice** is a Claude `SessionStart` hook. It runs once when a session
  opens and can only tell the person and the agent something.[^settings]
- The **backstop** is the Git `pre-commit` hook. Git runs it for every
  committer, whatever tool made the commit.[^backstop]

Say "Claude hook" or "Git hook", never a bare "hooks": the two are installed
into different places and fail differently. "Guard", "tripwire" and "policy" as
the name of a hook file are retired.[^adr]

Each kind has its own concept: [Gates](../guardrails/gates.md),
[Notices](../guardrails/notices.md) and
[Git backstop](../guardrails/git-backstop.md).

[^settings]: Managed Claude settings, `claude/settings.json`.
[^adr4]: ADR-004, outward actions need a grant, issue 89.
[^backstop]: Git pre-commit backstop, `bin/git-hooks/pre-commit`.
[^adr]: ADR-003, naming.
