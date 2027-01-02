---
type: Concept
title: Environment declaration
description: The block in a repository's policy file that names what the project needs to run and deploy, and never a value.
tags: [environments, policy]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Environments, now in the operations reference"
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/repository-policy.md
    title: "Repository policy reference, environment"
  - id: check
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/env-check.sh
    title: "Environment check"
---

# Environment declaration

A project declares what it needs in the `environment` block of the same
`.llmctx.json` it already commits: a
[hosting target](../language/hosting-target.md), cloud identifiers, the names of
secrets, and the names of tools and MCP servers.[^readme]

It holds names and nothing else. The validator constrains every field: cloud
keys and values must be plain identifiers, tool and MCP names plain slugs, and any string
that carries a scheme (`://`), an `@` or a known credential shape is rejected wherever
it appears. A vault path or a sign-on URL here would be a map of a client's
identity in a repository that client can read.[^policy]

Two commands read it, and `bin/env-check.sh` is the authority for both.[^check]

- `agent-harness env check` reports whether the declaration resolves on this machine.
  It uses no network and no credentials, and it never sources `.envrc`, because
  that would run repository code during a check.
- `agent-harness env explain` prints the declaration with the steps that remain
  manual.[^readme]

A value is layered from three places, lowest to highest: the target file, the
repository's declaration, then the machine's binding, which `workstation` owns.
Nothing here writes a declaration; this repository reports and a scaffolding
tool writes.[^readme]

Cloud and MCP entries also need a
[work-context file](work-context-file.md). What the check does not prove is under
[What is not checked](../guardrails/not-checked.md).

[^readme]: Original README, Environments; now in `docs/operations.md`, Environments.
[^policy]: Repository policy reference, environment, `docs/repository-policy.md`.
[^check]: Environment check, `bin/env-check.sh`.
