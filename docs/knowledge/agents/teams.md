---
type: Concept
title: Teams
description: Several personas with a shared brief and their own runtime, copied whole into an organisation's repository.
tags: [agents, templates, teams]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: teams
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/templates/teams/README.md
    title: "Teams"
  - id: gallery
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/templates/teams/opinion-gallery/README.md
    title: "Opinion gallery team"
  - id: boundary
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/docs/publication-boundary.md
    title: "Publication boundary"
---

# Teams

A team is a directory under `templates/teams/`: several personas, a brief they
all read, rules on how they argue, and code that schedules them. It is copied
whole into an organisation's own repository. The pattern lives here and the
instance lives there.[^teams]

A team runs on its own. It does not run inside Claude Code and does not inherit
the rules in `rules/`.[^teams] It never publishes, deploys or merges; it produces
something a person reviews.[^teams]

There is one today. In `opinion-gallery`, a handful of personas read a news feed
on an organisation's behalf, stay quiet by default, draft when one has a strong
opinion, and hand the result to a person. Its README is the authority for how it
runs.[^gallery]

What an organisation adds stays in its own repository: its feed lists, reviewers
and private knowledge. The only contract shipped here is a public example.[^boundary]

A single persona is an [agent template](agent-templates.md).

[^teams]: Teams, `templates/teams/README.md`.
[^gallery]: Opinion gallery team, `templates/teams/opinion-gallery/README.md`.
[^boundary]: Publication boundary, `docs/publication-boundary.md`.
