---
type: Concept
title: Design and engineering skills
description: The skills for any codebase, which share one design vocabulary and feed each other.
tags: [skills, family, design]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/README.md
    title: "Skill catalogue"
  - id: design
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/codebase-design/SKILL.md
    title: "codebase-design skill"
---

# Design and engineering skills

These are for any codebase and all install with the `core`
[bundle](bundles.md).[^catalogue]

`codebase-design` supplies the vocabulary the others reuse: module, interface,
seam, adapter, depth, leverage and locality.[^design] The rest apply it:

- `improve-codebase-architecture` scans for shallow modules and argues a top
  recommendation in those terms.
- `tdd` builds in vertical slices, treating the interface as the test surface.
- `domain-modeling` keeps the glossary and the decision records as decisions
  land.
- `repo-knowledge` builds a source-backed library such as this one.
- `interview-me` is the one-question-at-a-time primitive several other skills
  call.
- `diagnose-bugs` refuses a hypothesis until a fast, repeatable failing command
  exists.
- `audit-docs-drift` checks the instruction files the others read against the
  tree.[^catalogue]

The catalogue row for each says what it adds over asking the model cold, and
each `SKILL.md` is the authority for its own procedure.[^catalogue]

Work usually arrives through the [intake pipeline](family-intake-pipeline.md).

[^catalogue]: Skill catalogue, `skills/README.md`.
[^design]: codebase-design skill, `skills/codebase-design/SKILL.md`.
