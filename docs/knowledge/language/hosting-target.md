---
type: Concept
title: Hosting target
description: A kind of deployment destination, described by one file under targets and named in an environment declaration.
tags: [language, environments]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: targets
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/targets/README.md
    title: "Hosting target format"
---

# Hosting target

A **hosting target** is a kind of destination a project deploys to, such as a
static site built by a hosting provider from a branch. Each is one flat
`key=value` file under `targets/`; adding a target is adding a file, and nothing
enumerates them.[^targets]

A target describes the kind, never the instance. Account identifiers, profile
names, vault names and credentials do not belong in one; which account and which
vault are per project and per machine.[^targets]

"Target" is reserved for this. It is not used for the repositories that
[publishing](mirror-and-publish.md) writes to, nor for the directory a command
acts on. A project names its hosting target in its
[environment declaration](../environments/environment-declaration.md).

[^targets]: Hosting target format, `targets/README.md`.
