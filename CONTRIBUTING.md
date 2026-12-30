# Contributing

Thanks for helping improve `agent-harness`. This repository contains portable,
public defaults for coding agents. Keep changes focused on behavior that is
safe and useful across machines and repositories.

For a small fix, open a pull request directly, with a line
`No issue: <reason>` in its body. For a substantial behavior, policy, or
interface change, start with an issue so the approach and ownership boundary
can be agreed before implementation. Report vulnerabilities through
the private process described in [SECURITY.md](SECURITY.md), not a public issue.

## Contribution flow

For maintainer work using the independent-review path, the intended flow is:

```mermaid
stateDiagram-v2
    accTitle: Intended maintainer contribution flow
    accDescr: Agree scope and claim the work, implement in an isolated worktree, publish a checked pull request when authorized, address findings, and merge only after clean review, green CI and merge permission.
    direction TB
    state "Agreed scope" as Scope
    state "Isolated work" as Work
    state "Open pull request" as PR
    state "Merged" as Merged
    Scope --> Work: Claim work
    Work --> PR: Check and publish with permission
    PR --> Work: Address blocking findings
    PR --> Merged: Clean review, CI and merge permission
```

*Maintainer workflow as designed, for review, 27 Dec 2026. Baseline: `7d094db`,
[grab](skills/grab/SKILL.md), [review queue](skills/review-merge-queue/SKILL.md)
and [Git workflow](rules/git-workflow.md). This is a working procedure, not a
claim that GitHub enforces every step. Re-checked at `7d094db` after #732 added to `grab` step 1 a claim an orchestrator makes for its implementer; no node changes.*

Claim agreed work before implementation and use a feature branch, with a
separate worktree when sessions run concurrently. Blocking findings go back
through a fix and narrow re-review; the queue procedure defines the bounded
loop and when a verdict carries forward. Review and CI must apply to the current head.
Publication needs authorization; a clean review does not itself grant a merge.
The repository's merge policy may hold the PR, leave it for a queue, or allow
an independently reviewed merge. Read the linked skills for their precise
rules and exceptions. The small-fix `No issue:` route above remains available.

## Keep the public boundary intact

Do not add credentials, personal permissions, machine-specific identities,
private client details, or workstation configuration. Those values belong in a
private machine-configuration repository. Project-specific instructions belong
in the project that owns them.

Content under `brand/` is intentionally public but remains reserved profile
and brand material, including Emergent Labs' organization voice. Personal
author voice and other brands' guides stay with their own sources. Original
code, skills, and documentation are Apache-2.0; third-party content retains
its upstream terms. Read [LICENSING.md](LICENSING.md) before changing or reusing
content across those boundaries.

## Make changes at the source

- Edit canonical files in this repository, not generated files under
  `~/.claude` or `~/.codex`.
- Preserve settings and skill directories that the installer does not manage.
- Treat `vendor/` as immutable upstream content. Update it only with
  `bin/update-vendor.sh <tag-or-commit>`. Give it a release tag or a commit:
  the script refuses `main`, `master` and `HEAD`, but not other branch names.
- Keep shell code portable across supported macOS and Linux environments.
- Name a new script in `bin/` for the `agent-harness` subcommand it backs
  (`skills-install.sh` backs `agent-harness skills install`), or verb-noun when it has
  no subcommand. Some scripts keep other names on purpose
  ([ADR-003](https://github.com/jamesernet/agent-harness/issues/159));
  `bin/agent-harness` maps each subcommand to the script that backs it.
- Keep each change small and limited to one concern.

## Verify the change

Run `just check` (requires just and uv) before opening a pull request. It
runs these checks; the opinion-gallery suite must run, and a skip is not a pass:

```sh
bin/lint-skills.sh
bin/vendor-check.sh
tests/run.sh
pre-commit run --all-files
```

`agent-harness install` installs hooks that run the fast checks on each commit
and the full suite on each push, so push from the worktree that has the branch checked out; see
[this checkout's Git hooks](docs/operations.md#install-and-verify).

Read [ACCESSIBILITY.md](ACCESSIBILITY.md) before changing anything a person
reads or uses, and follow its contributor expectations.

Also run `actionlint` after changing CI, and run
`bin/agent-harness repo diff .` after changing repository-policy conventions.

For tests that snapshot this source checkout, use
[`copy_source_tree`](tests/fixtures/copy-source-tree.sh). It selects tracked
files and nonignored new files, copying their current working-tree contents.
Ignored environments and build output stay out unless tracked. Keep full
copies between constructed fixtures when they carry their own ignored files.

In the pull request, explain the user-visible effect, the ownership boundary
affected, and the checks you ran. Name the issue in the body: `Closes #N`,
`Fixes #N`, `Part of #N` or the issue's URL, or a line `No issue: <reason>`. A
change under `bin/` or a skill's `scripts/` ships a change under `tests/`, or
the body has a line `No test: <reason>`. A change to `vendor.lock.json` or a
new top-level directory names an `ADR-NNN` decision record, or the body has
a line `No ADR: <reason>`. A change to a probed skill's files (the skills in
`tests/skill-scenarios/cases.json`, with the files `evaluate.py files` lists
for each) has a line `Probe: <skill> <passed>/<total>, <model>` for each skill
it changes, with that skill's case count as the total, from a local `just probe <skill> --agent claude|codex --model <model>` (see
`tests/skill-scenarios/README.md`), or a line `No probe: <reason>`. The required `PR description` check validates this information on each push and description edit.
The separate required `ci` check runs Linux verification on each PR revision.
Use focused tests between local commits and push when the behavior, regression
tests and instructions are ready for review together. Retargeting a PR reruns
Linux verification against the new merge tree, even with the same head commit.

Run the full `ci` workflow manually on the current branch before merging
platform-sensitive changes, including changes to installers, shell portability
or platform-specific tools. Confirm the successful run names the reviewed SHA.
Ordinary main pushes run Linux and request a macOS checkpoint. During a burst
of merges the running checkpoint finishes and newer requests replace the
pending checkpoint. Manual and release-tag runs verify both platforms.

When rolling out the split checks, exercise the workflow on its PR first.
After code CI succeeds, edit the description to fail its issue check, then fix
it. Confirm that a description edit starts only metadata validation, preserves
the existing `ci` result, and that a manual code run cannot satisfy the
metadata check. Before merging the workflow change, add
`PR description` from GitHub Actions to the required checks on main alongside
`ci`. Update other open PR branches after the rollout so they emit both checks.
