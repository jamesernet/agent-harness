---
type: Concept
title: MCP declarations
description: How a project names the MCP servers it expects, what the check verifies about them, and what it cannot.
tags: [integrations, mcp, environments]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: check
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/env-check.sh
    title: "Environment check"
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/repository-policy.md
    title: "Repository policy reference, environment"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Environments, now in the operations reference"
---

# MCP declarations

A project may list the MCP servers it expects, by name, in the `mcp` field of
its [environment declaration](../environments/environment-declaration.md). The
names are validated as plain slugs, and a string carrying a scheme (`://`), an `@` or a
credential shape is rejected.[^policy]

Naming a server is treated as a statement about where code may go. So an MCP
entry needs a bound
[work-context file](../environments/work-context-file.md), and the check answers
with one of three findings:[^check]

- a conflict, when the work context forbids code leaving the machine or forbids
  agents;
- missing, when the work context does not say either way;
- accepted, when it permits code egress.

Even the accepted finding says what it has not done: server registration and
permissions are not verified.[^check] The check reads a declaration and a file.
It does not look at which servers a tool has configured, does not start one, and
does not constrain what a server does once it runs.[^readme]

The harness installs no MCP server and writes no MCP configuration. See
[Account connectors](account-connectors.md) for the servers a provider account
brings with it.

[^check]: Environment check, `bin/env-check.sh`.
[^policy]: Repository policy reference, environment, `docs/repository-policy.md`.
[^readme]: Original README, Environments; now in `docs/operations.md`, Environments.
