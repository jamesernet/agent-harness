---
type: Concept
title: Mirror and publish
description: Publish is the act of copying public text into another repository; a mirror is the copy that results.
tags: [language, publishing]
generated: { by: process:codex-portable-setup, at: 2026-12-29T12:30:56Z }
status: draft
sources:
  - id: destinations
    resource: https://github.com/jamesernet/agent-harness/blob/b025e6fdfb516399c3771c9523467f724560b088/bin/lib/publish.sh
    title: "Publication helpers and private map loader"
  - id: script
    resource: https://github.com/jamesernet/agent-harness/blob/b025e6fdfb516399c3771c9523467f724560b088/bin/publish-sync.sh
    title: "Publisher, configured destinations and sync"
  - id: safe-import
    resource: https://github.com/jamesernet/agent-harness/issues/253
    title: "Reusable publication definitions load without running a sync"
  - id: boundary
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/publication-boundary.md
    title: "Publication boundary"
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/21
    title: "ADR-001, repository rename"
---

# Mirror and publish

**Publish** is the verb: `agent-harness publish sync` copies intentionally public text
from this repository into other repositories that are already cloned. A
**mirror** is the result: a block in a file there, between an `llmctx:begin` and
an `llmctx:end` marker.[^script][^destinations]

Which source goes to which file is consumer-owned data in global Git
configuration, under `llmctx.publish`, including private includes. The
[publication library](../../../bin/lib/publish.sh) reads it when the command runs;
with no entries the publisher reports a successful no-op. Repository-local
configuration cannot add destinations.[^destinations] The library also owns
reusable helpers. Importing it loads definitions without publishing. The executable
`bin/publish-sync.sh` owns argument parsing and the sync loop.[^safe-import] The drift check compares the text
between the markers and ignores the marker line itself, so a marker can be out of
date while the check passes.[^script]

A plain sync writes every consumer in the map, at its configured root, from this
working tree. `--consumer` narrows it to one consumer, `--root` writes that
consumer into another checkout such as a worktree, and `--ref` reads the sources
from a release tag, so a site's pin bump is one command, for example
`agent-harness publish sync --consumer docs.example --root ~/sites/docs-worktree --ref v0.18.0`.[^script]

Publishing is never part of installing, and only material meant to be public is
published.[^boundary] The two words were fixed when the repository was
renamed.[^adr]

[^script]: Publication command and drift check, `bin/publish-sync.sh`.
[^boundary]: Publication boundary, `docs/publication-boundary.md`.
[^adr]: ADR-001, repository rename.

[^safe-import]: Side-effect-free publication imports, issue 253.

[^destinations]: Private map loader, marker construction and block sync, `bin/lib/publish.sh`.
