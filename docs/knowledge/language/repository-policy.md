---
type: Concept
title: Repository policy
description: The small committed declaration of a repository's intent, and the only thing the word policy means here.
tags: [language, policy]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-12T09:00:00Z }
status: draft
sources:
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/69a052eaebca33f0fd70592fd2b6508dc55e3073/docs/repository-policy.md
    title: "Repository policy reference"
---

# Repository policy

**Repository policy** is `.llmctx.json` and its keys: the
[repository profile](repository-profile.md), the branch, irreversible-action,
outward and merge policies, the protected branches, and a few declarable
conventions. It
holds no machine paths, identities or credentials.[^policy]

`docs/repository-policy.md` is the authority for the schema and for what each
key does.[^policy] `agent-harness explain <key>` prints the effective value and which
tier supplied it; `agent-harness repo diff` compares a repository with its resolved policy and
conventions, and changes nothing.[^policy]

"Policy" on its own means this. Two other things used to borrow the word: the
model limits that `agent-harness context apply` writes into an account, and the rules a
[work context](work-context.md) carries. They are called model limits and
work-context rules.

[^policy]: Repository policy reference, `docs/repository-policy.md`.
