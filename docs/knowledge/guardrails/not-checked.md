---
type: Concept
title: What is not checked
description: The actions no hook judges and the limits of the checks that exist, each left that way on purpose.
tags: [guardrails, limits]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-12T09:00:00Z }
status: draft
sources:
  - id: adr4
    resource: https://github.com/jamesernet/agent-harness/issues/89
    title: "ADR-004, outward actions need a grant"
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/repository-policy.md
    title: "Repository policy reference"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README at fd55406, now in the operations reference"
  - id: hook
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/git-hooks/pre-commit
    title: "Git pre-commit backstop"
  - id: forms
    resource: https://github.com/jamesernet/agent-harness/issues/413
    title: "Gate forms table, issue 413"
  - id: rules
    resource: https://github.com/jamesernet/agent-harness/blob/a0b3e19c5a436177e4d919fd8e95350706db6ab8/rules/behavioral-guidelines.md
    title: "Behavioral guidelines, Operating safety"
  - id: settings
    resource: https://github.com/jamesernet/agent-harness/blob/d2ecd30d1bf1afc291833012adbf369de6c48569/claude/settings.json
    title: "Managed Claude Code settings, hooks"
  - id: models
    resource: https://github.com/jamesernet/agent-harness/blob/6a8053c62fa916d92d022070c2f2c86d34f89a57/rules/subagent-models.md
    title: "Subagent models rule"
  - id: codex
    resource: https://github.com/jamesernet/agent-harness/blob/d2ecd30d1bf1afc291833012adbf369de6c48569/bin/codex-hooks/codex-gate.sh
    title: "Codex gate, attached to the shell tool"
  - id: delegate
    resource: https://github.com/jamesernet/agent-harness/blob/d2ecd30d1bf1afc291833012adbf369de6c48569/bin/agent-delegate.sh
    title: "agent-harness delegate, the --model requirement"
  - id: lint
    resource: https://github.com/jamesernet/agent-harness/blob/d2ecd30d1bf1afc291833012adbf369de6c48569/bin/lint-skills.sh
    title: "Skills lint, managed agent definitions"
---

# What is not checked

A guard that is wrong on ordinary work gets switched off, and then it protects
nothing. Several things are left unchecked for that reason.[^readme]

**Actions no hook judges**

- Dropping a database, or running a migration against a non-local environment.
  Neither can be recognised from a command string without guessing which
  connection string points where.[^policy]
- `git rebase` and `git commit --amend`. They are the ordinary way to tidy a
  branch before review.[^policy]
- A call to a connector (MCP) tool. The managed Claude Code settings attach the
  gates to the shell and file-edit tools, and the account gate also to the
  file-read tools, and declare no permission
  entries, and the Codex gate is attached to the shell tool alone, so a write
  made through a connector is judged by no harness gate: an email sent, a chat
  message posted, a database migration run or a file published. It rests on the
  agent tool's own permission settings.[^settings][^codex] A commit a connector
  makes still meets the [Git backstop](git-backstop.md) where that is installed,
  if the connector runs Git's hooks.
- The model of a native subagent launch. No hook reads the model an agent
  launch names, so the subagent model rule's ask for the smallest capable
  model, and for the owner's yes before an equal or larger one, is checked
  nowhere.[^models] Two parts of it are checked: `agent-harness delegate`
  refuses a run of the other coding agent with no `--model`,[^delegate] and the
  skills lint fails a managed agent definition that pins no model.[^lint]

**Limits of the checks that exist**

- The outward [gate](gates.md) judges `git push` and a named set of `gh`
  commands. Every other `gh` command that writes, and a write to `.git/config`
  from the shell that does not go through `git config`, are not judged.[^adr4]
- No gate reads a command passed as a string to another shell, or held in a
  variable: `eval "…"`, `bash -c '…'`, `sh -c`, `zsh -c`, a command piped into
  `bash`, `xargs … sh -c '…'`, or `c='…'; $c`. This holds for the outward,
  irreversible, branch and Codex gates alike, because judging those means
  evaluating shell, which no gate does. A table runs every gate against each
  of these forms and the others it reads, and gives the reason for each form a
  gate does not read.[^forms]
- A [notice](notices.md) cannot block. It informs.[^readme]
- The [Git backstop](git-backstop.md) cannot prompt, so `ask` and `remind`
  degrade to a warning there.[^hook]
- The account gate is not a billing boundary.[^readme]
- The environment checks verify that a declaration resolves on this machine.
  They do not prove IAM permissions, remove ambient credentials, constrain what
  an MCP server does, or authorise a deployment.[^readme] The production-name
  notice reads names, not values, so a live key under an ordinary name goes
  unnoticed.

Prose covers part of what the hooks do not. The rules every session loads ask an
agent to stop and confirm before dropping a database or migrating a non-local
environment.[^rules] They also say never to push or open a pull request without
being asked: under Claude Code the outward gate stands behind that rule, and
under any other tool only the prose does.[^rules][^adr4] The shared rules also
require confirmation before a history rewrite, except a rebase or an amend of
a branch that was neither pushed nor shared, although these hooks do not judge
either command.[^rules] The hooks are the
part that does not depend on an agent having read the rules; the actions they
do check are in [Gates](gates.md).

[^adr4]: ADR-004, outward actions need a grant, issue 89.
[^policy]: Repository policy reference, `docs/repository-policy.md`.
[^readme]: Original README at `fd55406`; now in `docs/operations.md`, Provider accounts, Environments and Repository policy.
[^hook]: Git pre-commit backstop, `bin/git-hooks/pre-commit`.
[^rules]: Behavioral guidelines, Operating safety, `rules/behavioral-guidelines.md`.
[^forms]: Gate forms table, `tests/gate-forms-test.sh`, issue 413.
[^settings]: Managed Claude Code settings, hooks, `claude/settings.json`.
[^models]: Subagent models rule, `rules/subagent-models.md`.
[^codex]: Codex gate, `bin/codex-hooks/codex-gate.sh`.
[^delegate]: agent-harness delegate, `bin/agent-delegate.sh`.
[^lint]: Skills lint, `bin/lint-skills.sh`.
