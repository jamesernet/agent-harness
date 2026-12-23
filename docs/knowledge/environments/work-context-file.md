---
type: Concept
title: Work-context file
description: The private TOML that states a work context's rules, how a machine binds it to a directory, and the two things that read it.
tags: [environments, work-context]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Environments and Work contexts, now in the operations reference"
  - id: lib
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/lib/context-policy.sh
    title: "Work-context reader"
  - id: apply
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/context-apply.sh
    title: "Model limits renderer"
  - id: template
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/templates/work-context.example.toml
    title: "Work-context file template"
---

# Work-context file

A work-context file is the TOML that describes one
[work context](../language/work-context.md). It is private, lives outside the
project, and is bound to a directory on the machine with the Git key
`llmctx.contextProfile`, either set locally or supplied for a whole tree by a
conditional include.[^readme] The shape is in
`templates/work-context.example.toml`.[^template]

Two things read it.

**The environment check** reads the rules that bear on a declaration: the
read-only AWS profile a session may hold, a separate one for a person stepping
up, and whether code may leave the machine or an agent may be used at all. The
file is parsed, never sourced; `bin/lib/context-policy.sh` is the authority for
which fields count and for the older spellings still accepted.[^lib] A missing
file, contradictory fields, or an MCP entry under a context that forbids agents
is a finding.[^readme]

**`agent-harness context apply`** renders one narrow part, the model limits for a
Claude account, into that account's settings: which models are available and
the highest effort. It writes those keys and preserves every other. `client
apply` is the same command under an older name.[^apply]

A work context can also be stored as two files: a *definition*, holding the
client's facts, policy and model limits, and a *binding*, holding one person's
identity and accounts. This is the shape the workstation repository uses.
`context apply` then takes `--binding`. It reads the limits from the
definition and the account from the binding, which defaults to the context ID.
It refuses a field placed in the wrong file.[^apply]

Two ideas carry most of the file's value: a single enforcement level that
expands into several settings, and a section recording whether running an agent
against the code is permitted at all.[^readme]

The check at session start that uses this file is
[Session preflight](session-preflight.md).

[^readme]: Original README, Environments and Work contexts; now in `docs/operations.md`, Environments and Work contexts.
[^lib]: Work-context reader, `bin/lib/context-policy.sh`.
[^apply]: Model limits renderer, `bin/context-apply.sh`.
[^template]: Work-context file template, `templates/work-context.example.toml`.
