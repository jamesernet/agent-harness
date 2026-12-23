---
type: Concept
title: Source to installed
description: Which directory in this repository becomes which file in an account, and the one path that can fail without an error.
tags: [install, data-flow]
generated: { by: process:codex, at: 2026-12-23T05:06:55Z }
status: draft
sources:
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/66989d84ae201dcf2b72ef5953d483866110f31a/README.md
    title: "Original README data-flow mapping, now in the operations reference"
  - id: builder
    resource: https://github.com/jamesernet/agent-harness/blob/cf50146682997cee74dc6b93696a42aaf68bbc80/bin/build-adapters.sh
    title: "Adapter builder"
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/66989d84ae201dcf2b72ef5953d483866110f31a/docs/operations.md
    title: "Operations reference"
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
  - id: standards
    resource: https://github.com/jamesernet/agent-harness/blob/45e1ddec4349afefd5a518b27bdfc44d4712e15f/bin/build-adapters.sh
    title: "Adapter builder, at the release that added standards"
---

# Source to installed

Installation maps the following into registered provider
[accounts](../language/account.md), with provider-specific destinations. The
[operations reference](../../operations.md#data-flow) carries the full mapping
moved from the README.[^readme] The adapter builder owns the provider-specific
installation steps.[^builder]

| Source here | Becomes | How |
|---|---|---|
| `rules/` | the account's [tool adapter](../language/tool-adapter.md) | rendered |
| `standards/` | a link in the account's tool adapter | named by path, nothing copied |
| `claude/settings.json` | a Claude account's `settings.json` | portable keys merged in |
| `bin/claude-hooks/` | a Claude account's `hooks/` | copied |
| `bin/codex-hooks/` and shared hook helpers | a Codex account's `hooks/` and command-gate/startup-notice entries in `hooks.json` | copied and registered; Codex requires trust |
| `skills/` and `vendor/` | the account's `skills/` | copied with an ownership marker |
| `agents/` | a Claude account's `agents/`, and TOML rendered into a Codex account's `agents/` | copied or rendered with an ownership marker |

The Codex `SessionStart` notice reuses `bin/claude-hooks/environment-notice.sh`
and shared libraries under `bin/lib/`; its registration is separate from the
`PreToolUse` gate. Both require native trust.[^builder]

`brand/` is not on this list. It reaches other repositories only through an
explicit [publish](../language/mirror-and-publish.md).[^readme]

One path needs care. The Claude adapter names the rules files by absolute path
and does not contain them, and Claude Code reports nothing when an import does
not resolve: the session simply runs without those rules.[^readme] Three things
follow from that:

- `bin/build-adapters.sh` refuses to install from a linked worktree unless told
  to with an explicit override, because the paths it would write die with the
  worktree.[^builder]
- `agent-harness doctor` reads the import lines out of each account's adapter and fails
  on a target that is not on disk.[^ops]
- When `global/` was renamed to `rules/`, the old name stayed for one release as
  a link to the new one, so an account not yet reinstalled kept
  resolving.[^readme] The link has since been removed, so an account still
  naming `global/` fails the `agent-harness doctor` check above.[^adr]

A [deliverable standard](../language/deliverable-standard.md) is linked the
same way, by absolute path, so its link also dies with a worktree.[^standards]
It is not an import: the `agent-harness doctor` import check does not read it, and
what guards it is `bin/build-adapters.sh`, which refuses to build or pass
`--check` when a standard it names is missing, empty or unreadable.

What is and is not overwritten is in [What install owns](ownership.md).

[^readme]: Original README, Data flow; current mapping in `docs/operations.md`.
[^builder]: Adapter builder, `bin/build-adapters.sh`.
[^ops]: Operations reference, `docs/operations.md`.
[^adr]: ADR-003, naming.
[^standards]: Adapter builder at v0.16.0, `bin/build-adapters.sh`.
