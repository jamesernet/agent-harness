---
type: Concept
title: Naming a skill
description: Verb first, name the outcome, and keep the provider out of the name; with the ten renames that applied it.
tags: [skills, naming]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/README.md
    title: "Skill catalogue"
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
  - id: contributing
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/CONTRIBUTING.md
    title: "Contributing, Make changes at the source"
  - id: lint
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/lint-skills.sh
    title: "Skill lint"
---

# Naming a skill

A skill's name starts with a verb and says the outcome: `review-money-movement`,
`audit-metadata`, `create-motion`. No provider or model appears in the name,
because a skill outlives the provider it calls today. A platform may appear when
it is the subject of the work, as in `review-shopify-storefront`.[^catalogue]

The rule applies to new skills. Ten existing skills were renamed to it in
2026-11, and the catalogue keeps the old-to-new table under "Renamed". The
others keep the names people already type.[^catalogue][^adr]

A rename has to move the directory, the `name` in the skill's frontmatter and
its lines in the [bundle](../language/bundle.md) file together:
`bin/lint-skills.sh` fails when the name and the directory disagree, or when a
bundle names a skill that is not there.[^lint] An installed copy the harness owns is replaced on the next
install; a copy made by hand keeps its old name until someone removes
it.[^catalogue]

A name that already exists outside this repository is not renamed with its
skill. See [Frozen names](../language/frozen-names.md) for the two directories
kept that way.

A new script in `bin/` follows a related rule, stated in `CONTRIBUTING.md`: it is
named for the `agent-harness` subcommand it backs, or verb-noun when it has none. A few
older scripts keep their names, and that file lists them.[^contributing]

[^catalogue]: Skill catalogue, `skills/README.md`.
[^adr]: ADR-003, naming.
[^contributing]: Contributing, Make changes at the source, `CONTRIBUTING.md`.
[^lint]: Skill lint, `bin/lint-skills.sh`.
