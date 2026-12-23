---
type: Concept
title: Account
description: One provider login directory, such as a Claude or Codex configuration directory, and the unit everything is installed into.
tags: [language, accounts]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Provider accounts, now in the operations reference"
  - id: registry
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/lib/accounts.sh
    title: "Account registry library"
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
---

# Account

An **account** is one provider login directory: `~/.claude`, `~/.codex`, or a
second directory registered beside them. Claude Code keys its credential store
by `CLAUDE_CONFIG_DIR`, so a second directory is a second, independent login
and not a swapped token.[^readme]

The default directories are always installed into under the name `default` and
cannot be unregistered. Others are added with `agent-harness account add <name> <dir>`
and kept in global Git configuration, which `bin/lib/accounts.sh` reads; that
file is the authority for how the registry is resolved.[^registry]

An account is not a [repository profile](repository-profile.md) and not a
[work context](work-context.md). The three answer different questions: which
login a session runs on, how strict a repository is, and whose identity and
security boundary the work sits inside.[^readme]

Use "account" as the noun for what is registered and installed into. "Home"
and "config directory" are retired as names for it.[^adr] A sentence can still
say config directory when it means the directory on disk, as the README does. What reaches an account is
described in [Source to installed](../install/data-flow.md).

[^readme]: Original README, Provider accounts; now in `docs/operations.md`, Provider accounts.
[^registry]: Account registry library, `bin/lib/accounts.sh`.
[^adr]: ADR-003, naming.
