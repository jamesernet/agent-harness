---
type: Concept
title: Website audit skills
description: Four skills that measure a site, one that compiles their output for a client, and one that reviews the words.
tags: [skills, family, website]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/README.md
    title: "Skill catalogue"
  - id: package
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/website-audit-package/SKILL.md
    title: "website-audit-package skill"
  - id: register
    resource: https://github.com/jamesernet/agent-harness/blob/b6123970b5187144590646e40effe951b2322272/skills/website-audit-package/scripts/register.py
    title: "Audit register builder"
  - id: tree-hash
    resource: https://github.com/jamesernet/agent-harness/issues/459
    title: "The audit register records the decision tree it cites, and validate refuses mixed-era citations"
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
layer.[^package] Its register cites the `audit-metadata` decision tree by path
and line. It accepts the path under that skill's earlier name, and the lines
the tree had before it was rewritten as lists, so a package built before
either change still validates. One register may not mix old and new lines, and
a register built since the hash was added records it and may cite only the new
lines.[^register][^tree-hash]

One reviews prose. `review-prose` runs three independent readers and reports
where they agree; it uses a [managed agent](../agents/managed-agents.md) for
each pass.[^catalogue]

[^catalogue]: Skill catalogue, `skills/README.md`.
[^package]: website-audit-package skill, `skills/website-audit-package/SKILL.md`.
[^register]: Audit register builder, `skills/website-audit-package/scripts/register.py`.
[^tree-hash]: Issue #459, the recorded tree hash and the one-tree rule.
