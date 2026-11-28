---
type: Concept
title: Frozen names
description: Identifiers that keep an old spelling because installed tooling compares them for equality.
tags: [language, compatibility]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/README.md
    title: "README, Why the CLI is still called llmctx"
  - id: adr1
    resource: https://github.com/jamesernet/agent-harness/issues/21
    title: "ADR-001, repository rename"
  - id: skillslib
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/bin/lib/skills.sh
    title: "Skill ownership marker"
  - id: adr3
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
---

# Frozen names

Some names here read as out of date and are kept on purpose. `llmctx` is a
protocol identifier, not a label: it is in Git configuration keys, in
`.llmctx.json` and `.llmctx-managed.json`, in the mirror markers, in the marker
inside installed Git hooks and in other repositories' version pins. Tooling
already installed elsewhere compares those strings for equality, so changing one
would be a migration with a window in which every consumer reads as
unmanaged.[^readme][^adr1]

The same reasoning keeps the owner string written into each installed skill's
marker at its original value; `bin/lib/skills.sh` says so at the line.[^skillslib]

Frozen names that contradict the current vocabulary are documented, not
changed.[^adr3] The ones a reader meets most:

- the `profile` key in `.llmctx.json`, which holds the
  [repository profile](repository-profile.md);
- the Git key `llmctx.contextProfile`, which points at a
  [work-context file](work-context.md);
- the policy keys `branchPolicy` and `irreversiblePolicy`, which name settings,
  not hook files.

Two directory names were kept for the same kind of reason when their skills were
renamed: a project's `.gemini-motion/` run log and `evidence/metadata-audit/`
inside an audit package. Both are state that already exists outside this
repository. See [Naming a skill](../skills/naming-rule.md).

[^readme]: README, Why the CLI is still called llmctx, `README.md`.
[^adr1]: ADR-001, repository rename.
[^skillslib]: Skill ownership marker, `bin/lib/skills.sh`.
[^adr3]: ADR-003, naming.
