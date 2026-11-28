---
type: Concept
title: Payments and fintech skills
description: Three additive skills for systems where money moves, each a rule set with a review procedure.
tags: [skills, family, fintech]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/README.md
    title: "Skill catalogue"
  - id: money
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/review-money-movement/SKILL.md
    title: "review-money-movement skill"
---

# Payments and fintech skills

The `fintech` [bundle](bundles.md) is additive: it is named on top of another
bundle and brings these three.[^catalogue]

- `review-money-movement` reviews a payment flow end to end. It draws the state
  machine first and walks every failure mode, and it carries two rule sets, one
  for representing money and one for ledgers.[^money]
- `scope-pci-dss` maps where cardholder data flows, with the aim of shrinking
  the environment that is in scope.
- `review-kyc-aml` traces one customer and one alert through identity
  verification, screening and monitoring.[^catalogue]

They sit beside the
[security and compliance skills](family-security-and-compliance.md), which cover
the data and threat side of the same systems.

[^catalogue]: Skill catalogue, `skills/README.md`.
[^money]: review-money-movement skill, `skills/review-money-movement/SKILL.md`.
