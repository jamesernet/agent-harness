---
type: Concept
title: Deliverable standard
description: A document under standards that says how one kind of deliverable is made, read on demand; the only thing the word standard names here.
tags: [language, standards]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-10T22:00:00Z }
status: draft
sources:
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
  - id: candidates
    resource: https://github.com/jamesernet/agent-harness/issues/200
    title: "Candidate deliverable standards"
---

# Deliverable standard

A **deliverable standard** is a document under `standards/` that says how one
kind of deliverable is made: what it must contain, how it is checked, and what
counts as not ready. An agent reads one when it is about to make that kind of
thing, not in every session. `standards/README.md` is the index and the
authority for which standards exist and what each status asks. Each
[tool adapter](tool-adapter.md) links every standard by path and says when to
read it.

The first is the visualization standard, `standards/visualization.md`. Others
are candidates only, and may never be written.[^candidates]

It differs from its neighbours by what it governs. A rule under `rules/` shapes
behavior in every session. A skill is a procedure for a task, and a skill that
names a format keeps it: the standard governs what that format leaves open. An
[agent template](agent-template-and-team.md) is a persona copied into a project.

"Standard" was already in loose use for two other things, and one meaning per
term is the rule.[^adr] What `llmctx repo diff` compares a repository against is
its resolved [repository policy](repository-policy.md) and conventions, not "the
standard". `standard` as a `level` value in a work-context file is a setting and
stays as written. See [Words that are always qualified](qualified-words.md).

[^adr]: ADR-003, naming.
[^candidates]: Candidate deliverable standards, issue 200.
