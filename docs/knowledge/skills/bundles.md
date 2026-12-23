---
type: Concept
title: Bundles
description: How an account gets a subset of the skills, how selection is configured, and which bundles exist.
tags: [skills, bundles, install]
generated: { by: "process:codex", at: 2026-12-22T10:16:00Z }
status: draft
sources:
  - id: conf
    resource: https://github.com/jamesernet/agent-harness/blob/d95428c7b0c0ad5260a2e654e6434e6f69e00cf5/skills/bundles.conf
    title: "Bundle definitions"
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/d95428c7b0c0ad5260a2e654e6434e6f69e00cf5/skills/README.md
    title: "Skill catalogue"
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/6a8053c62fa916d92d022070c2f2c86d34f89a57/docs/operations.md
    title: "Operations reference, Skill bundles"
  - id: resolver
    resource: https://github.com/jamesernet/agent-harness/blob/d95428c7b0c0ad5260a2e654e6434e6f69e00cf5/bin/lib/skills.sh
    title: "Shared bundle selection resolver"
---

# Bundles

A project should not see every skill. `skills/bundles.conf` names the sets, the
harness installs the chosen ones into an account, and it prunes the managed
copies that are no longer chosen.[^catalogue]

| Bundle | For a project that is |
|---|---|
| `default` | wants a small starting set: `repo-knowledge`, `diagnose-bugs` and `tdd` |
| `core` | any codebase |
| `website` | something people look at; includes `core` |
| `webapp` | a website that holds user data; includes `website` |
| `platform` | a backend other things depend on; includes `core` |
| `fintech` | somewhere money moves; additive |
| `metered` | willing to spend on a third-party API; additive, and never part of `all` |

The file is the authority for which skill is in which bundle.[^conf]

The choice has to be made where skills are installed. A project's own skill
directory is additive and cannot hide a globally installed skill, so until the
installed set is narrowed every project sees everything.[^ops]

The choice persists in global Git configuration. Selection precedence is the
installer's `--bundle`, provider-qualified account key
`llmctx.skillBundle.<provider>.<account>.value`, legacy
`llmctx.skillBundle.<account>` for Claude only, global `llmctx.skillBundle`,
then `default`. Provider names are `claude` and `codex`; same-named accounts
can use different bundles. An unknown bundle name is refused and changes
nothing.[^resolver] The `.value` suffix is fixed so numeric account names are
valid Git configuration keys.

Every skill must appear in at least one bundle, and `bin/lint-skills.sh` enforces
it.[^catalogue]

The families the bundles draw from:
[design and engineering](family-design-and-engineering.md),
[intake pipeline](family-intake-pipeline.md),
[website audit](family-website-audit.md),
[security and compliance](family-security-and-compliance.md),
[payments and fintech](family-payments-and-fintech.md),
[media](family-media.md) and
[materials](family-materials.md).

[^conf]: Bundle definitions, `skills/bundles.conf`.
[^catalogue]: Skill catalogue, `skills/README.md`.
[^ops]: Operations reference, Skill bundles, `docs/operations.md`.
[^resolver]: Shared bundle selection resolver, `bin/lib/skills.sh`.
