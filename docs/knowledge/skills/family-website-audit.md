---
type: Concept
title: Website audit skills
description: Four skills that measure a site, one that compiles their output for a client, and one that reviews the words.
tags: [skills, family, website]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/README.md
    title: "Skill catalogue"
  - id: package
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/website-audit-package/SKILL.md
    title: "website-audit-package skill"
  - id: register
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/website-audit-package/scripts/register.py
    title: "Audit register builder"
---

# Website audit skills

For anything people look at. They install with the `website`
[bundle](bundles.md), except `audit-metadata`, which is in `core`.[^catalogue]

Four measure:

- `site-visual-baseline` captures reproducible screenshots across viewports.
- `review-product-ux` drives the running product and labels each finding as
  observed, inferred or guessed.
- `audit-metadata` walks the machine-readable layer: crawl rules, canonical
  tags, structured data.
- `review-shopify-storefront` reviews a store's prices, discounts and offers.

The vendored `web-perf` skill is the performance leg.[^catalogue]

One compiles. `website-audit-package` assembles the others' output into a single
deliverable with a fixed folder shape and a machine-written evidence
layer.[^package] Its register cites the `audit-metadata` decision tree by path,
and it accepts the path under that skill's earlier name so a package built
before the rename still validates.[^register]

One reviews prose. `review-prose` runs three independent readers and reports
where they agree; it uses a [managed agent](../agents/managed-agents.md) for
each pass.[^catalogue]

[^catalogue]: Skill catalogue, `skills/README.md`.
[^package]: website-audit-package skill, `skills/website-audit-package/SKILL.md`.
[^register]: Audit register builder, `skills/website-audit-package/scripts/register.py`.
