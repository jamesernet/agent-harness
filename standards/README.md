# Deliverable standards

A **deliverable standard** says how one kind of deliverable is made: what it
must contain, how it is checked, and what counts as not ready. An agent reads
one when it is about to make that kind of thing, not in every session.

It is not a rule, a skill or a template:

- A rule (`rules/`) shapes how an agent behaves. Three load in every session;
  the Git workflow, subagent model policy, session messages and materials flow
  are read at the triggers each tool adapter names.
- A skill (`skills/`) is a procedure for a task.
- A template (`templates/`) is a starter copied into a project.

## Standards

| Standard | Version | Read before |
|---|---|---|
| [Visualization](visualization.md) | 1.3 | producing a chart, a diagram or other visual documentation |
| [Findings and evidence](findings-and-evidence.md) | 1.4 | recording a finding or a severity, or labelling the evidence for a claim, in a review, an audit or a report |
| [Written deliverables](written-deliverables.md) | 1.2 | writing a report, an audit, a review, a proposal or another document someone else will read |
| [Accessibility](accessibility.md) | 1.0 | building a user interface, a web page or other output a person uses or reads |
| [Security](security.md) | 1.2 | changing code, configuration, CI or dependencies that cross a trust boundary or handle secrets or personal data, or making a page or message that asks a person to consent, pay or cancel, or that speaks for an organization |

## How an agent reaches a standard

Each tool adapter, the generated `CLAUDE.md` for Claude Code and `AGENTS.md`
for Codex, carries one line per standard: when to read it, and its path in the
installed release. The file is not loaded into every session. If the path
cannot be read, the agent says so and does not describe its work as following
the standard.

### Which date goes in a client report?

Before writing a client report, follow the adapter's link to
[Written deliverables](written-deliverables.md). Then read the project's
`docs/standards/written-deliverables.md` and any client file it inherits.

The [Fabrikam Outdoor example](../templates/deliverables/examples/docs-standards-written-deliverables.md)
quotes the opening words of the prose date rule in version 1.0. They still match
[section 9](written-deliverables.md#9-dates-numbers-and-money) in 1.2.
If no [higher requirement](#when-something-else-disagrees) sets the date style,
the project wins for prose. Write “The sale ended Dec 12, 2026.” Keep
`2026-12-12` in tables and the “As of” field.

[The standards test](../tests/standards-test.sh) checks the adapter link.
It never reads the report. If the prose says “12 Dec 2026”, the
[independent reviewer](written-deliverables.md#11-quality-check) asks for a
correction and rechecks it before approval. Name the reviewer in both
“Checked by” and “Coverage and limits”. In the coverage section, say what they
checked and what they left unchecked.

## What a standard asks of you

A standard on `main` is one this repository recommends: the default wherever
nothing above it in the order below says otherwise. It is recommended, not
enforced. No hook checks work against a standard, and a project's or
organization's differences rank above it. A standard carries no status
([#536](https://github.com/jamesernet/agent-harness/issues/536)).

- **Follow it.** Where it cannot be followed, or following it gives a worse
  result, say so when you hand the work over, so the standard can be corrected.
- **Its house numbers are starting values.** A number it cites from an outside
  source, such as WCAG, is that source's.
- **Its last section says what real use it has had** and what that use did not
  reach. Read that as how far the standard has been tried.

A draft stays on a branch or in a pull request until it is ready. An idea goes
under "Candidates, not written" below.

## Versions

A standard's version moves whenever what one of its clauses asks changes: a
rule added, changed or removed, or a word in one of its vocabularies changed.
The number after the dot moves (1.1 to 1.2). A fix to wording, a link or a
typo that changes no requirement does not move it. A project's differences file
cites the version it differs from, so a change inside one version would be
invisible to it. The version line at the top of each standard and its row in the
table above show the same number; `tests/standards-test.sh` checks that.
The same test compares shared precedence, the never-overridden paragraph and
tier meanings, preserving subject-specific examples and obligations.

## When something else disagrees

The order, highest first:

1. An explicit requirement from the person asking.
2. A clause an organization or client marks as binding: an obligation the work
   is held to, such as a contract term.
3. Whatever a skill or a formal notation prescribes: its format, its legend,
   its scale, its label convention. `threat-model` and `review-money-movement`
   draw Mermaid so the diagram renders on the tracker, and
   `improve-codebase-architecture` has its own legend; they keep all of it.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. The standard.
7. A tool's defaults.

The standard governs what everything above it leaves open. Each standard states
its own order in full, because an agent reads one standard at a time and its
instruction files do not resolve conflicts between layers for it.

Never overridden, at any level: factual accuracy, saying what was not verified,
never giving a claim a basis or certainty it does not have, and keeping secrets
and sensitive values out. A difference that would weaken one of these is not a
difference. It is an error.

## Project and org differences

A project that differs from a standard writes only its differences, in one
place, and cites the version it differs from. Nothing upstream is copied in.

**Where.** `docs/standards/<file name of the standard>` at the project root: for
example, `docs/standards/written-deliverables.md`. Each standard tells the agent
to look there after reading it, and so does each tool adapter. A project with no
differences has no file.

**An organization or client** keeps its differences in the same shape, in the
repository it shares across its projects. The project file links to it. A
project that only inherits still gets a short file holding the link.

**Shape.** A template is in
[`templates/deliverables/standards-differences.md`](../templates/deliverables/standards-differences.md),
and a worked example in
[`templates/deliverables/examples/`](../templates/deliverables/examples/):

- **Frontmatter:** `standard: written-deliverables`, `differs-from: 1.0`,
  `inherits:` with a link to one org or client file pinned to a commit or tag,
  or `none`, and `maintainer:`, who decides changes to the file.
- **Changes.** A clause is one numbered rule, one bullet, one table row or one
  paragraph of the standard. Each change names one clause by its section, quotes the clause's
  opening words, replaces the whole clause, never part of it, and gives a "Why".
- **Additions,** kept apart from changes: rules the standard does not have, each
  with a "Why".
- **In an org or client file only,** an entry may be marked **binding**. A
  binding entry outranks a skill's format and the project's differences (step 2
  above). Use it for obligations the client holds the work to, not for taste.
  A project file may list the binding entries it inherits by their headings,
  without their text, so a reader of the project file sees them.

**Inheritance.** One parent at most. The agent reads the project file, then its
parent, then that file's parent, and stops at a file it has already read. If a
parent cannot be read, the agent says so when it hands the work over and applies
the files it could read.

**Drift.** When the installed standard's version is newer than `differs-from`,
the agent checks each change: if the quoted opening words are no longer in that
section of the installed standard, the change is unresolved. The agent follows
the standard there, and says so when it hands the work over. Nothing checks this
automatically yet.

## What does not belong here

This repository is public. Client or brand themes, examples drawn from real
work and anything else private live in the project that owns them, citing the
standard. Examples here use invented data.

## Candidates, not written

Each of these may never be written. The question that decides is in
[#224](https://github.com/jamesernet/agent-harness/issues/224).

| Candidate | What it would settle |
|---|---|
| Numbers, units, money and dates | More than the floor in section 9 of written deliverables: precision by domain, house formats, units in charts and tables |

What the visualization standard leaves for later (tokens, renderer evaluation,
automated checks, examples, diagram patterns for payment flows) is in
[#224](https://github.com/jamesernet/agent-harness/issues/224).

## Adding a standard

Add the file here, a row to the table above, and a line to `STANDARDS` in
`bin/build-adapters.sh`; `tests/standards-test.sh` fails when a standard here
is not linked. No version in the filename; the document states its version at
the top. Define nothing here that a skill already owns.
