---
type: Concept
title: Materials skills
description: The skill that puts an organization's public GitHub page under a master in its materials repo.
tags: [skills, family, materials]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-16T12:00:00Z }
status: draft
sources:
  - id: skill
    resource: https://github.com/jamesernet/agent-harness/blob/main/skills/setup-org-profile/SKILL.md
    title: "setup-org-profile skill"
  - id: rule
    resource: https://github.com/jamesernet/agent-harness/blob/main/rules/materials-flow.md
    title: "Materials flow rule"
---

# Materials skills

One skill today: `setup-org-profile` puts a GitHub organization's profile page
under a master in the org's materials repo.[^skill]

The rule is the authority. Its section "The org profile is a public subset"
says what the master holds and how it is published; the skill is the order of
work and the questions the owner answers.[^rule][^skill]

It is slash-only, because it creates files in two repositories and ends in
pull requests that publish a public page. Nothing is pushed or published until
the owner asks, one step at a time.[^skill]

It installs with the `website` [bundle](bundles.md): an org page is something
people look at.

[^skill]: setup-org-profile skill, `skills/setup-org-profile/SKILL.md`.
[^rule]: Materials flow rule, `rules/materials-flow.md`.
