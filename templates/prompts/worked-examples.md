# Worked prompt examples

Filled starters based on public agent-harness work on 12 Dec 2026, starting
from revision `69a052e`. These are manual walkthroughs, not prompt benchmarks.
They show how to bound a request and assess the result; later revisions may
already contain the fixes. Replace the starting state before reusing one.
For new findings or reports, follow the current
[findings-and-evidence](../../standards/findings-and-evidence.md) and
[written-deliverables](../../standards/written-deliverables.md) standards.
The observations below describe the dated baseline above.

## Research: a squash-merged parent

Based on [the research starter](research.md) and [issue #217](https://github.com/jamesernet/agent-harness/issues/217).

```text
Goal: Find a safe way to reconcile a stacked child after its parent is squash-merged.

Context: The parent added a file the child edits. Retargeting the child produces
an add/add conflict even though the squash has the parent's content.

Inputs: The issue's reproduction and the official Git merge and checkout manuals:
https://git-scm.com/docs/git-merge
https://git-scm.com/docs/git-checkout
Browsing is available.

Constraints: Check the documentation as of 2026-12-12. Use disposable repositories
for experiments. Preserve the child's content and later unrelated trunk changes.
Do not push, rewrite published history, or change the repository's merge method.

Expected output: A short procedure with explicit preconditions and stopping points.
Separate what the manuals establish from what a scratch experiment demonstrates.

Success criteria: Reproduce the conflict, prove the squash matches the parent,
verify the reconciled index matches the child, and preserve a later trunk change.
```

The walkthrough reproduced the conflict and verified an unchanged child tree
after merging the exact, verified squash commit. A later normal trunk merge
preserved an independent file. This supports a guarded recipe, not a blanket
instruction to select ours for every conflict.

## Discussion: challenge a grant design

Based on [the discussion starter](discussion.md), [issue #210](https://github.com/jamesernet/agent-harness/issues/210)
and the trial proposed in [issue #220](https://github.com/jamesernet/agent-harness/issues/220).

```text
Goal: Decide whether the missing GitHub writes fit the existing grant mechanism.

Context: The outward gate already has verb tables, per-command flag tables and
item grants. We want explicit approval for writes without prompting on reads.

Inputs: The #210 acceptance criteria, the current diff, repository instructions,
and the installed gh command help. Starting revision: 69a052e; gh: 2.107.
Thesis: Extend the existing tables and item-grant parser. Item-level writes use
the matching grant; delete, transfer, revert and develop receive outwardPolicy.
A develop --list operation remains a read.

Constraints: Challenge the thesis, including its read exceptions. Run one design
review and two independent security reviews, each with one question and at most
15 read-only tool calls. Never execute the GitHub commands under examination.

Expected output: Findings with file:line, basis and certainty under the current
repository standard, triggering state, and smallest fix; what each reviewer could not check; whether the thesis
survives. Compare the duplicate lens before proposing another skill.

Success criteria: Find concrete counterexamples or say none were found. Record
whether the duplicate adds a materially different finding. Do not treat agreement
as exhaustive verification or ask the reviewers for merge advice.
```

One security pass found that the first read exception rejected the documented
repository-selected list form and the supported URL form. The other security
pass and the design pass did not find that case. Regression cases then reproduced
the false positive. The resulting change classified consumed flags and boolean
values consistently in both readers.

This single trial supports keeping the challenger request as a reusable brief
example. It does not establish enough benefit to add a new skill or make duplicate
reviews a default. Its reports also distinguished untested scope from a clean result.

## Coding: protected branch ambiguity

Based on [the coding starter](coding.md) and [issue #213](https://github.com/jamesernet/agent-harness/issues/213).

```text
Goal: Keep the protected main branch protected when a tag or remote shares its name.

Context: In agent-harness at 69a052e, symbolic-ref --short can return heads/main.
The branch gate and Git pre-commit backstop compare that with the name main.
Follow AGENTS.md and the canonical Git workflow before editing.

Inputs: Issue #213, bin/claude-hooks/branch-gate.sh, bin/git-hooks/pre-commit,
and their existing test suites. Reproduce through the hook interfaces in scratch
repositories; do not create ambiguous refs in the real checkout.

Constraints: Change branch resolution only. Preserve unborn-main protection,
detached-HEAD behavior, feature-branch behavior and fail-open policy semantics.
Use TDD. Authorized actions: inspect, edit, run checks and commit locally.

Expected output: A small patch with a failing regression before the fix, results
for both affected suites, and any untested cases or blocked checks.

Success criteria: A tag and a remote named main cannot hide the protected branch.
Detached HEAD and feature branches remain allowed. Verify Bash 5 and Bash 3.2,
then run the repository-required quality and full-suite checks.
```

The first tag regression failed through each affected hook. Full symbolic refs
with the `refs/heads/` prefix removed passed the tag and remote cases while
preserving the controls. Both suites passed on Bash 5 and Bash 3.2, followed by
the normal commit checks.

## What to assess

For each use, check whether the request bounded the work, exposed the relevant
uncertainty, and made the result verifiable. Record missing inputs or unnecessary
fields. Compare actual outputs before adding a drafting skill or generator;
a filled template alone does not demonstrate a quality improvement.
