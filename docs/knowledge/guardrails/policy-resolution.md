---
type: Concept
title: Policy resolution
description: The four tiers a setting is looked up through, and how to see which tier answered.
tags: [guardrails, policy]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-12T09:00:00Z }
status: draft
sources:
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/69a052eaebca33f0fd70592fd2b6508dc55e3073/docs/repository-policy.md
    title: "Repository policy reference, Resolution"
  - id: lib
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/lib/policy.sh
    title: "Policy library"
  - id: invalid-irreversible
    resource: https://github.com/jamesernet/agent-harness/pull/265
    title: "Invalid irreversible-policy diagnostics and branch isolation"
---

# Policy resolution

A policy value is looked up in up to four places, and the first that answers
wins:[^policy]

1. the repository's local Git configuration;
2. the committed `.llmctx.json`;
3. global Git configuration, where the key supports it;
4. the built-in default.

So a strict setting can be committed with a repository, and a local override
stays local. `bin/lib/policy.sh` is the authority for the lookup, and both the
branch [gate](gates.md) and the [Git backstop](git-backstop.md) read through
it.[^lib]

`agent-harness explain <key>` prints the effective value and names the tier that
supplied it.[^policy]

For an invalid effective `irreversiblePolicy`, `explain` reports an error instead
of a normal value, and `repo diff` reports a conflict. The shared resolver keeps
that diagnostic separate so an independently valid branch policy still reaches
the branch gate and Git backstop.[^invalid-irreversible]

The keys `agent-harness explain` accepts are resolved this way. Not every key has every
tier: the repository profile has no global tier, so it comes from the
repository or from the default.[^lib]

Who reads a key differs. `branchPolicy`, `irreversiblePolicy` and
`outwardPolicy` are read by hooks. `mergePolicy` is read by skills: it says what a session may do with a pull
request it has finished, and it does not change the rule that nothing is pushed
or opened without being asked.[^policy]

The keys themselves are described under
[Repository policy](../language/repository-policy.md).

[^policy]: Repository policy reference, Resolution, `docs/repository-policy.md`.
[^lib]: Policy library, `bin/lib/policy.sh`.

[^invalid-irreversible]: Invalid irreversible-policy diagnostics and branch isolation, PR 265.
