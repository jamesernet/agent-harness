---
type: Concept
title: Account connectors
description: Connectors belong to a provider account's login, so the harness neither installs nor records them.
tags: [integrations, accounts, connectors]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README at fd55406, now in the operations reference"
  - id: settings
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/claude/settings.json
    title: "Managed Claude settings"
---

# Account connectors

A connector is a service attached to a provider account through that provider:
mail, design tools, a hosting dashboard. It belongs to the login, not to this
repository.

That is why a second [account](../language/account.md) is a second directory and
not a swapped token: each directory is a fully independent login, and connectors
keep working in both.[^readme]

The harness stays out of it. The settings it manages declare the Claude hooks
and one housekeeping value, and its merge preserves every key it does not
declare, so whatever an account has configured for itself survives an
install.[^settings][^readme]

Two consequences:

- Which connectors an account has is not recorded here. To find out, ask the
  account, not this repository.
- A [work context](../language/work-context.md) that forbids code leaving the
  machine is not enforced against a connector by anything in this repository;
  the checks do not constrain what an MCP server does.[^readme]
  The check on [MCP declarations](mcp-declarations.md) covers what a project
  declares, not what an account has attached.

The services the skills themselves call are listed under
[External services](external-services.md).

[^readme]: Original README at `fd55406`; now in `docs/operations.md`, Install and verify, Provider accounts and Environments.
[^settings]: Managed Claude settings, `claude/settings.json`.
