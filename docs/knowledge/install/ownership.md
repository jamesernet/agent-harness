---
type: Concept
title: What install owns
description: The files an install may rewrite, and the unmanaged settings, hooks and skills it is built to leave alone.
tags: [install, ownership]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/docs/operations.md
    title: "Operations reference"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/README.md
    title: "README, Provider accounts and Skills and provenance"
---

# What install owns

An install owns four things in an account: the generated
[tool adapters](../language/tool-adapter.md), the keys that
`claude/settings.json` declares, skill and agent copies that carry its marker,
and this repository's own Git-hook components.[^ops]

Everything else is preserved, and each case has its own mechanism:

- **Settings.** Keys this repository does not declare survive the merge, and so
  does a hook entry naming a script this repository does not ship.[^readme]
- **Skills.** Each installed copy carries `.llmctx-managed.json` with its source,
  release and content hash. Only marked copies and known development links are
  updated or pruned; an unrelated directory of the same name is reported as a
  conflict and left.[^readme]
- **Hooks directory.** It is installed into and never pruned, so a hand-written
  hook survives. `llmctx doctor` reports an unmanaged hook per account and
  deletes nothing.[^readme]
- **Accounts.** `llmctx account remove` unregisters a directory and never
  deletes it.[^readme]

The same boundary holds between repositories: this one owns portable behaviour,
a project owns its own instructions, and `workstation` owns machine setup and
private values.[^readme]

See [Source to installed](data-flow.md) for what is written, and
[Releases and updates](release-and-update.md) for when.

[^ops]: Operations reference, `docs/operations.md`.
[^readme]: README, Provider accounts and Skills and provenance, `README.md`.
