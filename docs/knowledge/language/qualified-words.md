---
type: Concept
title: Words that are always qualified
description: Profile, context, policy, hook, target and standard each had several meanings; the qualified forms that replace them.
tags: [language, vocabulary]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-10T22:00:00Z }
status: draft
sources:
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
  - id: adr1
    resource: https://github.com/jamesernet/agent-harness/issues/21
    title: "ADR-001, repository rename"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "README, Provider accounts"
---

# Words that are always qualified

Several words drifted into more than one meaning each. They are now written
with a qualifier, every time.[^adr]

| Say | For | Not |
|---|---|---|
| [repository profile](repository-profile.md) | `personal` or `client` in the policy file | a bare "profile" |
| AWS profile | a named AWS credential profile | a bare "profile" |
| [work context](work-context.md), work-context file | the identity and security boundary, and its TOML | "profile" or "context" for that file |
| [repository policy](repository-policy.md) | `.llmctx.json` and its keys | "policy" for model limits or work-context rules |
| Claude hook, Git hook | which tool runs it | a bare "hooks" |
| [hosting target](hosting-target.md) | a kind of deployment destination | "target" for a publish destination |
| [deliverable standard](deliverable-standard.md) | a document under `standards/` that says how one kind of deliverable is made | "the standard" for what `agent-harness repo diff` compares against |

The rule for "profile" is older than the rest: it was set when the repository
was renamed and had drifted since.[^adr1] The README states why an account, a
repository profile and a work context are three different things.[^readme]

`workstation` is written lowercase, as the repository's name.

`standard` as a `level` value in a work-context file is a setting, not prose,
and stays as written.

Where a frozen identifier uses one of these words in the old sense, the
identifier stays and the prose uses the qualified form. See
[Frozen names](frozen-names.md).

[^adr]: ADR-003, naming.
[^adr1]: ADR-001, repository rename.
[^readme]: README, Provider accounts, `README.md`.
