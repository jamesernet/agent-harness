---
type: Concept
title: Bundles
description: How an account gets a subset of the skills, why the choice has to be made globally, and which bundles exist.
tags: [skills, bundles, install]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: conf
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/bundles.conf
    title: "Bundle definitions"
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/README.md
    title: "Skill catalogue"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "README, Daily commands"
---

# Bundles

A project should not see every skill. `skills/bundles.conf` names the sets, the
harness installs the chosen ones into an account, and it prunes the managed
copies that are no longer chosen.[^catalogue]

| Bundle | For a project that is |
|---|---|
| `core` | any codebase |
| `website` | something people look at; includes `core` |
| `webapp` | a website that holds user data; includes `website` |
| `platform` | a backend other things depend on; includes `core` |
| `fintech` | somewhere money moves; additive |
| `metered` | willing to spend on a third-party API; additive, and never part of `all` |

The file is the authority for which skill is in which bundle.[^conf]

The choice has to be made where skills are installed. A project's own skill
directory is additive and cannot hide a globally installed skill, so until the
installed set is narrowed every project sees everything.[^readme]

The choice persists in global Git configuration, with a per-account key that
overrides the general one. Without that, the next plain install would widen the
set again. An unknown bundle name is refused and changes nothing.[^readme]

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
[^readme]: README, Daily commands, `README.md`.
