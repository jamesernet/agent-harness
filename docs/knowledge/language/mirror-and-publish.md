---
type: Concept
title: Mirror and publish
description: Publish is the act of copying public text into another repository; a mirror is the copy that results.
tags: [language, publishing]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: script
    resource: https://github.com/jamesernet/agent-harness/blob/2ef3e892dddf692842b97d17d1a2c257d9cb6541/bin/publish-sync.sh
    title: "Publisher before helper extraction"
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
an `llmctx:end` marker.[^script]

Which source goes to which file is a map in the
[publication library](../../../bin/lib/publish.sh), which also owns the reusable
helpers. Importing it loads definitions without publishing. The executable
`bin/publish-sync.sh` owns argument parsing and the sync loop.[^safe-import] The drift check compares the text
between the markers and ignores the marker line itself, so a marker can be out of
date while the check passes.[^script]

A plain sync writes every consumer in the map, at its main checkout, from this
working tree. `--consumer` narrows it to one consumer, `--root` writes that
consumer into another checkout such as a worktree, and `--ref` reads the sources
from a release tag, so a site's pin bump is one command, for example
`agent-harness publish sync --consumer jamesernet.com --root <worktree> --ref v0.18.0`.[^script]

Publishing is never part of installing, and only material meant to be public is
published.[^boundary] The two words were fixed when the repository was
renamed.[^adr]

[^script]: Publisher and marker implementation before helper extraction.
[^boundary]: Publication boundary, `docs/publication-boundary.md`.
[^adr]: ADR-001, repository rename.

[^safe-import]: Side-effect-free publication imports, issue 253.
