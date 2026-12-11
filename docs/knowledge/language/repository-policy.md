---
type: Concept
title: Repository policy
description: The small committed declaration of a repository's intent, and the only thing the word policy means here.
tags: [language, policy]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/repository-policy.md
    title: "Repository policy reference"
---

# Repository policy

**Repository policy** is `.llmctx.json` and its keys: the
[repository profile](repository-profile.md), the branch, irreversible-action,
outward-action and merge policies, the protected branches, and a few declarable
conventions. It
holds no machine paths, identities or credentials.[^policy]

`docs/repository-policy.md` is the authority for the schema and for what each
key does.[^policy] `llmctx explain <key>` prints the effective value and which
tier supplied it; `llmctx repo diff` compares a repository with its resolved policy and
conventions, and changes nothing.[^policy]

"Policy" on its own means this. Two other things used to borrow the word: the
model limits that `llmctx context apply` writes into an account, and the rules a
[work context](work-context.md) carries. They are called model limits and
work-context rules.

[^policy]: Repository policy reference, `docs/repository-policy.md`.
