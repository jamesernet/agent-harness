# Deliverable standards

A **deliverable standard** says how one kind of deliverable is made: what it
must contain, how it is checked, and what counts as not ready. An agent reads
one when it is about to make that kind of thing, not in every session.

It is not a rule, a skill or a template:

- A rule (`rules/`) shapes how an agent behaves in every session.
- A skill (`skills/`) is a procedure for a task.
- A template (`templates/`) is a starter copied into a project.

## Standards

| Standard | Status | Read before |
|---|---|---|
| [Visualization](visualization.md) | proposed, 1.0 | producing a chart, a diagram or other visual documentation |

## How an agent reaches a standard

Each tool adapter, the generated `CLAUDE.md` for Claude Code and `AGENTS.md`
for Codex, carries one line per standard: when to read it, and its path in the
installed release. The file is not loaded into every session. If the path
cannot be read, the agent says so and does not describe its work as following
the standard.

## What a status asks of you

- **proposed**: follow it. Where it cannot be followed, or following it gives a
  worse result, say so when you hand the work over, so the standard can be
  corrected. Its numbers are starting values.
- **adopted**: the owner has reviewed it after use on real work.

## When something else disagrees

An explicit requirement from the person asking wins. Then whatever a skill or a
formal notation prescribes: its format, its legend, its label convention.
`threat-model` and `review-money-movement` draw Mermaid so the diagram renders
on the tracker, and `improve-codebase-architecture` has its own legend; they
keep all of it. The standard governs what the skill leaves open. Each standard
states its own order in full.

A project that differs from a standard writes only its differences in its own
documentation and cites the version it differs from.

## What does not belong here

This repository is public. Client or brand themes, examples drawn from real
work and anything else private live in the project that owns them, citing the
standard. Examples here use invented data.

## Candidates, not written

Each of these may never be written. The question that decides is in
[#200](https://github.com/jamesernet/agent-harness/issues/200).

| Candidate | What it would settle |
|---|---|
| Evidence and claim labels | One vocabulary for how sure a statement is, across audits, diagrams and reports |
| Findings and severity | One severity scale, or a mapping between the three in use |
| Written deliverables | Structure, provenance line, revision naming and export |
| Numbers, units, money and dates | Precision, labels and formats in prose and tables |

What the visualization standard leaves for later (tokens, renderer evaluation,
automated checks, examples, diagram patterns for payment flows) is in
[#199](https://github.com/jamesernet/agent-harness/issues/199).

## Adding a standard

Add the file here, a row to the table above, and a line to `STANDARDS` in
`bin/build-adapters.sh`; `tests/standards-test.sh` fails when a standard here
is not linked. No version in the filename; the document states its version and
status at the top. Define nothing here that a skill already owns.
