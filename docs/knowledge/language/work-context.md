---
type: Concept
title: Work context
description: An identity and security boundary for a body of work, described by a private work-context file.
tags: [language, environments]
generated: { by: codex/gpt-6.1-sol, at: 2026-12-23T13:29:33Z }
status: draft
sources:
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Work contexts and Environments, now in the operations reference"
  - id: scope
    resource: https://github.com/jamesernet/agent-harness/issues/489
    title: "The harness's policy view and workstation schema ownership"
---

# Work context

A **work context** is an identity and security boundary: which Git identity,
which provider accounts, which cloud roles and whether an agent may be run
against the code at all. The TOML file that describes one is a **work-context
file**.[^readme]

The workstation or personal configuration owns the full work-context schema.
This repository documents only the policy view its readers consume, in
`templates/work-context.example.toml`; instances stay private.[^scope]

A machine binds a directory to a work-context file with the Git key
`llmctx.contextProfile`. The key says "profile" and is a
[frozen name](frozen-names.md); the thing it points at is a work-context
file.[^readme]

How the file is read and what is checked against it is in
[Work-context file](../environments/work-context-file.md).

[^readme]: Original README, Work contexts and Environments; now in `docs/operations.md`, Work contexts and Environments.
[^scope]: Policy-view scope and schema ownership, issue #489.
