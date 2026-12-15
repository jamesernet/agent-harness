---
standard: <file name of the standard, without .md, for example written-deliverables>
differs-from: <the version this file was written against, for example 1.0>
inherits: <link to one organization or client differences file, pinned to a commit or tag, or none>
maintainer: <who decides changes to this file>
---

<!--
Template: a project's or an organization's differences from one deliverable
standard. Copy it to docs/standards/<file name of the standard> at the project
root, for example docs/standards/written-deliverables.md. Write only what
differs. Never copy the standard's own text in, beyond the opening words each
change quotes. Delete this comment and every <angle-bracket> placeholder before
committing.

The convention, including what a clause is and what happens on drift, is in
standards/README.md, "Project and org differences".
-->

# <Standard name>: differences for <project or organization>

<One or two sentences: why this project differs at all.>

## Changes

### Section <N>, <section title>: replaces one clause

**Replaces:** "<the opening words of the clause, quoted exactly>…"

<The whole clause that applies here instead, written as a rule.>

**Why:** <The reason: a client obligation, a house style, a tool limit.>

## Additions

### Addition 1: <short name>, after section <N>

<A rule the standard does not have.>

**Why:** <The reason.>

<!--
In an organization's or client's file only, an entry the client holds the work
to may be marked binding. It then outranks a skill's format and the project's
own differences:

### Section <N>, <section title>: replaces one clause (binding)
-->
