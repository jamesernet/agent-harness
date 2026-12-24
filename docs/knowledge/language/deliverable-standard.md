---
type: Concept
title: Deliverable standard
description: A document under standards that says how one kind of deliverable is made, read on demand; the only thing the word standard names here.
tags: [language, standards]
generated: { by: process:codex, at: 2026-12-23T05:06:55Z }
status: draft
sources:
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
  - id: index
    resource: https://github.com/jamesernet/agent-harness/blob/319e7ac01947406ce73dd01c925bcb0c97b8f8aa/standards/README.md
    title: "Deliverable standards index"
  - id: delivery
    resource: https://github.com/jamesernet/agent-harness/blob/cf50146682997cee74dc6b93696a42aaf68bbc80/bin/build-adapters.sh
    title: "Adapter builder, shared core and triggered references"
  - id: candidates
    resource: https://github.com/jamesernet/agent-harness/issues/200
    title: "Candidate deliverable standards"
  - id: differences
    resource: https://github.com/jamesernet/agent-harness/blob/319e7ac01947406ce73dd01c925bcb0c97b8f8aa/standards/README.md
    title: "Deliverable standards index, with project and org differences"
---

# Deliverable standard

A **deliverable standard** is a document under `standards/` that says how one
kind of deliverable is made: what it must contain, how it is checked, and what
counts as not ready. An agent reads one when it is about to make that kind of
thing, not in every session. `standards/README.md` is the index and the
authority for which standards exist and what each asks of its user.[^index] Each
[tool adapter](tool-adapter.md) links every standard by path and says when to
read it.[^index]

Five are written: visualization, findings and evidence, written deliverables,
accessibility, and security. The visualization standard was the first. Other
candidates may never be written.[^differences][^candidates]

A project or client never copies a standard. It states only where it differs,
in `docs/standards/` under the standard's file name, citing the version it
differs from; each standard and each tool adapter tells the agent to look
there.[^differences]

It differs from its neighbours by what it governs. A rule under `rules/` shapes
behavior: three load in every session. The Git workflow, subagent model policy,
session messages and materials flow are read at the triggers the
[tool adapter](tool-adapter.md) names.[^delivery] A skill is a procedure for a
task, and a skill that names a format keeps it: the standard governs what that
format leaves open. An
[agent template](agent-template-and-team.md) is a persona copied into a project.

"Standard" was already in loose use for two other things, and one meaning per
term is the rule.[^adr] What `agent-harness repo diff` compares a repository against is
its resolved [repository policy](repository-policy.md) and conventions, not "the
standard". `standard` as a `level` value in a work-context file is a setting and
stays as written. See [Words that are always qualified](qualified-words.md).

[^delivery]: Adapter builder, `bin/build-adapters.sh`.
[^adr]: ADR-003, naming.
[^index]: Deliverable standards index, `standards/README.md`.
[^candidates]: Candidate deliverable standards, issue 200.
[^differences]: Deliverable standards index, with project and org differences, `standards/README.md`.
