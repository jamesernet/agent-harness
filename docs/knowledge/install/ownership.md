---
type: Concept
title: What install owns
description: The files an install may rewrite, and the unmanaged settings, hooks and skills it is built to leave alone.
tags: [install, ownership]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-12T09:00:00Z }
status: draft
sources:
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/operations.md
    title: "Operations reference"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Provider accounts and Skills and provenance, now in the operations reference"
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
---

# What install owns

An install owns five things in an account: the generated
[tool adapters](../language/tool-adapter.md), the keys that
`claude/settings.json` declares, the hook scripts it ships into the account's
`hooks/` directory, skill and agent copies that carry its marker, and this
repository's own Git-hook components.[^ops][^readme]

Everything else is preserved, and each case has its own mechanism:

- **Settings.** Keys this repository does not declare survive the merge, and so
  does a hook entry naming a script this repository does not ship.[^readme]
- **Skills.** Each installed copy carries `.llmctx-managed.json` with its source,
  release and content hash. Only marked copies and known development links are
  updated or pruned; an unrelated directory of the same name is reported as a
  conflict and left.[^readme]
- **Hooks directory.** It is installed into and never pruned, so a hand-written
  hook survives. `agent-harness doctor` reports an unmanaged hook per account and
  deletes nothing.[^readme] The one file an install removes there is the marked
  shim that v0.10.0 left for one release at each renamed hook's old
  name.[^adr]
- **Accounts.** `agent-harness account remove` unregisters a directory and never
  deletes it.[^readme]

The same boundary holds between repositories: this one owns portable behaviour,
a project owns its own instructions, and `workstation` owns machine setup and
private values.[^readme]

See [Source to installed](data-flow.md) for what is written, and
[Releases and updates](release-and-update.md) for when.

[^ops]: Operations reference, `docs/operations.md`.
[^readme]: Original README, Provider accounts and Skills and provenance; now in `docs/operations.md`, Provider accounts and Skills and provenance.
[^adr]: ADR-003, naming.
