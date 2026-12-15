# Contributing

Thanks for helping improve `agent-harness`. This repository contains portable,
public defaults for coding agents. Keep changes focused on behavior that is
safe and useful across machines and repositories.

For a small fix, open a pull request directly, with a line
`No issue: <reason>` in its body. For a substantial behavior, policy, or
interface change, start with an issue so the approach and ownership boundary
can be agreed before implementation. Report vulnerabilities through
the private process described in [SECURITY.md](SECURITY.md), not a public issue.

## Keep the public boundary intact

Do not add credentials, personal permissions, machine-specific identities,
private client details, or workstation configuration. Those values belong in a
private machine-configuration repository. Project-specific instructions belong
in the project that owns them.

Content under `brand/` is intentionally public but remains reserved personal
material. Original code, skills, and documentation are Apache-2.0; vendored
content retains its upstream terms. Read [LICENSING.md](LICENSING.md) before
changing or reusing content across those boundaries.

## Make changes at the source

- Edit canonical files in this repository, not generated files under
  `~/.claude` or `~/.codex`.
- Preserve settings and skill directories that the installer does not manage.
- Treat `vendor/` as immutable upstream content. Update it only with
  `bin/update-vendor.sh <tag-or-commit>`; floating branches are not accepted.
- Keep shell code portable across supported macOS and Linux environments.
- Name a new script in `bin/` for the `agent-harness` subcommand it backs
  (`skills-install.sh` backs `agent-harness skills install`), or verb-noun when it has
  no subcommand. Three older scripts keep their names: `bootstrap.sh` backs
  `agent-harness install`, and an `install.sh` there would sit beside the one at the
  root; `env-check.sh` backs two subcommands; `worktree.sh` has none.
- Keep each change small and limited to one concern.

## Verify the change

Run the full local checks before opening a pull request:

```sh
bin/lint-skills.sh
bin/vendor-check.sh
tests/run.sh
pre-commit run --all-files
```

Also run `actionlint .github/workflows/ci.yml` after changing CI, and run
`bin/agent-harness repo diff .` after changing repository-policy conventions.

In the pull request, explain the user-visible effect, the ownership boundary
affected, and the checks you ran. Name the issue in the body: `Closes #N`,
`Fixes #N`, `Part of #N` or the issue's URL, or a line `No issue: <reason>`. A
change under `bin/` or a skill's `scripts/` ships a change under `tests/`, or
the body has a line `No test: <reason>`. A change to `vendor.lock.json` or a
new top-level directory names its decision record (`ADR-NNN`), or the body has
a line `No ADR: <reason>`. CI's `pr-body` job fails the pull request without
these; fix the body and save it, or push the test, and the check runs again (a
first-time contributor's run waits for a maintainer to approve it). The
required check is `ci`, which passes only when every CI job did. A pull request
runs on Linux only; main, release tags and a manual run of the `ci` workflow
also run on macOS. A macOS-only break therefore shows up on main after the
merge. When a change could behave differently on macOS, for example under
`/bin/bash` 3.2 or BSD tools, run the `ci` workflow on your branch by hand
before merging.
