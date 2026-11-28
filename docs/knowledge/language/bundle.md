---
type: Concept
title: Bundle
description: A named set of skills installed together; the unit of selection, as distinct from a family in the catalogue.
tags: [language, skills]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: conf
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/bundles.conf
    title: "Bundle definitions"
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/README.md
    title: "Skill catalogue"
---

# Bundle

A **bundle** is a named set of skills that installs together. The definitions
are lines of `bundle|skill` in `skills/bundles.conf`, and a bundle can include
another.[^conf]

A **family** is something else: a heading in the catalogue that groups skills by
subject, such as website audit or payments.[^catalogue] A family is for reading;
a bundle is what an account gets. They overlap without matching, and "set" is
not used for either.

How bundles are chosen per account is in [Bundles](../skills/bundles.md).

[^conf]: Bundle definitions, `skills/bundles.conf`.
[^catalogue]: Skill catalogue, `skills/README.md`.
