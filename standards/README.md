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
| [Visualization](visualization.md) | proposed, 1.2 | producing a chart, a diagram or other visual documentation |
| [Findings and evidence](findings-and-evidence.md) | proposed, 1.0 | recording a finding, a severity, or a claim about how something is known |
| [Written deliverables](written-deliverables.md) | proposed, 1.0 | writing a report, an audit, a review, a proposal or another document someone else will read |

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

The order, highest first:

1. An explicit requirement from the person asking.
2. Whatever a skill or a formal notation prescribes: its format, its legend,
   its scale, its label convention. `threat-model` and `review-money-movement`
   draw Mermaid so the diagram renders on the tracker, and
   `improve-codebase-architecture` has its own legend; they keep all of it.
3. A clause an organization or client marks as binding.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. The standard.
7. A tool's defaults.

The standard governs what everything above it leaves open. Each standard states
its own order in full, because an agent reads one standard at a time and its
instruction files do not resolve conflicts between layers for it.

Four things are never overridden, at any level:

- Factual accuracy.
- Saying what was not verified.
- Never stating a claim on a stronger basis than it has.
- Keeping secrets and sensitive values out.

A difference that would weaken one of these is not a difference. It is an error.

## Project and org differences

A project that differs from a standard writes only its differences, in one
place, and cites the version it differs from. Nothing upstream is copied in.

**Where.** `docs/standards/<file name of the standard>` at the project root: for
example, `docs/standards/written-deliverables.md`. Each standard tells the agent
to look there after reading it, and so does each tool adapter. A project with no
differences has no file.

**An organization or client** keeps its differences in the same shape, in the
repository it shares across its projects. The project file links to it. A
project with no differences of its own still has a file if it inherits from
one, so that the agent can find the link.

**Shape.** A template is in
[`templates/deliverables/standards-differences.md`](../templates/deliverables/standards-differences.md):

- **Frontmatter naming the standard and the version it differs from:**
  `standard: written-deliverables`, `differs-from: 1.0`, and `inherits:` with a
  link to the org or client file, or `none`.
- **Changes,** one entry per section changed, headed by that section. A change
  replaces the whole clause, never part of it, and gives the new text and a
  "Why".
- **Additions,** kept apart from changes: rules the standard does not have, each
  with a "Why".
- **In an org or client file only,** an entry may be marked **binding**. A
  binding entry outranks the project (step 3 above). Use it for obligations the
  client holds the work to, not for taste.

**Drift.** When the installed standard's version is newer than the version a
differences file cites, the agent says so when it hands the work over, and
applies each difference only where the cited section still says what the
difference assumed. Nothing checks this automatically yet.

## What does not belong here

This repository is public. Client or brand themes, examples drawn from real
work and anything else private live in the project that owns them, citing the
standard. Examples here use invented data.

## Candidates, not written

Each of these may never be written. The question that decides is in
[#200](https://github.com/jamesernet/agent-harness/issues/200).

| Candidate | What it would settle |
|---|---|
| Numbers, units, money and dates | Precision, labels and formats in prose and tables |

What the visualization standard leaves for later (tokens, renderer evaluation,
automated checks, examples, diagram patterns for payment flows) is in
[#199](https://github.com/jamesernet/agent-harness/issues/199).

## Adding a standard

Add the file here, a row to the table above, and a line to `STANDARDS` in
`bin/build-adapters.sh`; `tests/standards-test.sh` fails when a standard here
is not linked. No version in the filename; the document states its version and
status at the top. Define nothing here that a skill already owns.
