---
type: Concept
title: Releases and updates
description: Machines install a tested, signed tag and never a moving branch; the steps and what follows a release.
tags: [install, release]
generated: { by: process:codex-portable-setup, at: 2026-12-29T12:30:56Z }
status: draft
sources:
  - id: registry
    resource: https://github.com/jamesernet/agent-harness/blob/b025e6fdfb516399c3771c9523467f724560b088/bin/install-git-hooks.sh
    title: "Registry-only Git-hook refresh"
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/b025e6fdfb516399c3771c9523467f724560b088/docs/operations.md
    title: "Operations reference, Update and Release"
  - id: boundary
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/publication-boundary.md
    title: "Publication boundary"
  - id: version
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/version.sh
    title: "Version report"
  - id: bootstrap
    resource: https://github.com/jamesernet/agent-harness/blob/69a052eaebca33f0fd70592fd2b6508dc55e3073/bin/bootstrap.sh
    title: "Bootstrap, which install.sh runs"
---

# Releases and updates

A machine installs a release: a `vMAJOR.MINOR.PATCH` tag on a commit that passed
the full checks. To update, fetch tags, check out the release on purpose, run
`install.sh`, then run `agent-harness doctor`. Pulling `main` on a schedule is the thing
not to do.[^ops]

A release is an immutable input to whatever automation installs it.[^boundary]
The tag is signed and placed on the exact tested commit by hand; repository
scripts create no tag and push neither tags nor branches.[^ops]

One thing follows a release, and follows an update on each machine. Git hooks
installed in other repositories live in `.git/`, which is never cloned, and
`install.sh` refreshes only the one in its own checkout, so
`bin/install-git-hooks.sh` is run with no arguments to refresh repositories
registered through global `llmctx.repo`, including private includes. An empty
registry refreshes none. Explicit arguments select exactly those repositories;
bootstrap passes its own checkout explicitly.[^registry][^bootstrap]

`agent-harness version --json` reports the tag, the full revision and whether the
checkout is dirty; `bin/version.sh` is the authority for how.[^version]

The choice of which release a machine runs belongs to the `workstation`
repository. This one stays unaware of machine inventory.[^ops] See also
[What install owns](ownership.md).

[^ops]: Operations reference, Update and Release, `docs/operations.md`.
[^boundary]: Publication boundary, `docs/publication-boundary.md`.
[^version]: Version report, `bin/version.sh`.
[^bootstrap]: Bootstrap, which `install.sh` runs, `bin/bootstrap.sh`.

[^registry]: Registered Git-hook refresh targets, `bin/install-git-hooks.sh`.
