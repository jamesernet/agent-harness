---
type: Concept
title: Repository profile
description: The personal or client setting a repository commits in its policy file, which sets how strict the defaults are.
tags: [language, policy]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/repository-policy.md
    title: "Repository policy reference"
---

# Repository profile

A **repository profile** is one of two values, `personal` or `client`, that a
repository may commit in `.llmctx.json`. It moves defaults: a `client`
repository profile makes the branch policy default to `deny`, where the built-in
`personal` default is `remind`.[^policy]

The key in the file is spelled `profile`. That spelling is a frozen name (see
[Frozen names](frozen-names.md)), so the key stays and the prose always says
"repository profile". A bare "profile" is ambiguous here; see
[Words that are always qualified](qualified-words.md).

The repository profile is one key of the [repository policy](repository-policy.md).
How a value is chosen between tiers is in
[Policy resolution](../guardrails/policy-resolution.md).

[^policy]: Repository policy reference, `docs/repository-policy.md`.
