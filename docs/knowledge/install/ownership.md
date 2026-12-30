---
type: Concept
title: What install owns
description: The files an install may rewrite, and the unmanaged settings, hooks and skills it is built to leave alone.
tags: [install, ownership]
generated: { by: process:codex-portable-setup, at: 2026-12-29T12:30:56Z }
status: draft
sources:
  - id: private-setup
    resource: https://github.com/jamesernet/agent-harness/issues/418
    title: "ADR-006, public mechanisms and private consumer setup"
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/operations.md
    title: "Operations reference"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README at fd55406, now in the operations reference"
  - id: skills
    resource: https://github.com/jamesernet/agent-harness/blob/edc59d92c8aaf6ca48d03626241b6947de115e06/bin/skills-install.sh
    title: "Skill installer, directory adoption"
  - id: comparison
    resource: https://github.com/jamesernet/agent-harness/blob/edc59d92c8aaf6ca48d03626241b6947de115e06/bin/lib/skills.sh
    title: "Skill installer adoption comparison"
  - id: targets
    resource: https://github.com/jamesernet/agent-harness/issues/584
    title: "Shared physical skills targets use equivalent selections"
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

Ownership is checked through these mechanisms:

- **Settings.** Keys this repository does not declare survive the merge, and so
  does a hook entry naming a script this repository does not ship.[^readme]
- **Skills.** Each installed copy carries `.llmctx-managed.json` with its source,
  release and content hash. Managed copies and known development links can be
  updated or pruned.[^readme] A selected unmanaged real directory can be adopted
  only after a separate filesystem comparison: entry names, types and POSIX
  permission bits must match, as must regular-file bytes. Hidden files and empty
  directories count. Either tree containing a symlink (including a broken one),
  special entry or entry named `.llmctx-managed.json` anywhere is a conflict,
  even when both trees match. Filesystem aliases of that marker pathname are
  also reserved. A difference or failed comparison leaves that destination
  unchanged. The persistent content-hash format is unchanged; hash equality is
  not used for adoption. Copy mode does not support regular-file names containing
  newlines and can fail before comparison; development mode does not have that
  copy-hash limitation.[^comparison] Adoption replaces the whole directory:
  copy mode installs a marked copy, while development mode installs a source
  link. Timestamps, ownership, ACLs, extended attributes and hard-link identity
  are not compared or guaranteed to be preserved. It is then managed and can be
  updated or pruned later. A per-skill content conflict can still leave other
  selected skills changed; unmarked directories outside the selection are
  preserved.[^skills] Before writing any destination, the installer rejects
  selected provider/account paths that share one physical skills target but resolve to
  different skill-name sets, including symlink aliases. Such a rejection leaves
  every target unchanged, including previously absent directories. Equivalent
  sets are accepted in copy and development modes. Comparing absent spellings
  can require a disposable filesystem probe in an existing ancestor outside
  every selected skills destination. Preflight never creates an absent account
  home. If no safe writable probe location can establish equality, installation
  fails before destination writes instead of assuming case behavior.[^targets]
- **Hooks directory.** It is installed into and never pruned, so a hand-written
  hook survives. `agent-harness doctor` reports an unmanaged hook per account and
  deletes nothing.[^readme] The one file an install removes there is the marked
  shim that v0.10.0 left for one release at each renamed hook's old
  name.[^adr]
- **Accounts.** `agent-harness account remove` unregisters a directory and never
  deletes it.[^readme]

The same boundary holds between repositories: this one owns portable behaviour,
a project owns its own instructions, and workstation tooling owns shared
machine-setup mechanisms. Personal setup and live destination lists belong to a
private overlay or machine-local Git configuration.[^private-setup]

See [Source to installed](data-flow.md) for what is written, and
[Releases and updates](release-and-update.md) for when.

[^comparison]: Skill adoption comparison, `bin/lib/skills.sh`.
[^skills]: Skill installer, `bin/skills-install.sh`.
[^targets]: Shared physical skills target contract, issue #584; implementation in `bin/lib/skills.sh`, which `bin/skills-install.sh` refuses through (issue #717).
[^ops]: Operations reference, `docs/operations.md`.
[^readme]: Original README at `fd55406`; now in `docs/operations.md`, Install and verify, Provider accounts and Skills and provenance, and in `README.md`, What this solves.
[^adr]: ADR-003, naming.

[^private-setup]: ADR-006, consumer-owned configuration.
