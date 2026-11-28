---
type: Concept
title: Security and compliance skills
description: Three skills for systems that hold user data, and for the diligence that comes before an engagement.
tags: [skills, family, security]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/README.md
    title: "Skill catalogue"
  - id: conf
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/bundles.conf
    title: "Bundle definitions"
---

# Security and compliance skills

For anything that holds user data or money.[^catalogue]

- `threat-model` takes one flow: a data-flow diagram, trust boundaries, an
  enumeration of threats and ranked mitigations.
- `review-data-privacy` inventories personal data and follows its retention,
  deletion and sharing paths.
- `tech-due-diligence` is a diligence pass over a codebase and its team for an
  investor or acquirer, or before an engagement.[^catalogue]

They do not arrive together. `tech-due-diligence` is in `core`,
`review-data-privacy` comes with `website` and `platform`, and `threat-model`
with `webapp` and `platform`; the [bundle](bundles.md) file is the
authority.[^conf]

Where money moves, the
[payments and fintech skills](family-payments-and-fintech.md) add to these.

[^catalogue]: Skill catalogue, `skills/README.md`.
[^conf]: Bundle definitions, `skills/bundles.conf`.
