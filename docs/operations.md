# Operations

## Install and verify

Run `./install.sh` from a checked-out release, then `bin/agent-harness doctor`. Installation owns the generated Claude/Codex adapters, the portable keys declared by `claude/settings.json`, the hook scripts it ships into each account's `hooks/` directory, the Codex hook's entry in each Codex account's `hooks.json`, marked skill copies, and this repository's installed Git-hook components. Personal permission keys, other unmanaged settings, the owner's own Codex hooks, and unmarked skill directories are preserved.

`doctor --json` is the stable machine-readable health interface. `doctor --quiet` emits nothing and communicates health only through its exit code.

Installation covers every registered Claude account, not only `~/.claude`. Register one with `bin/agent-harness account add <name> <dir>` before installing; `~/.claude` is always covered as `default`. In `doctor --json`, the default account keeps the `claude-skills` check id and each additional account appears as `claude-skills[<name>]`, so existing consumers are unaffected and a lagging second account cannot hide behind an aggregate result.

The `claude-model` check, named per account the same way, reports each account's `model`, `effortLevel` and any `availableModels`/`maxEffortLevel` ceiling. It always passes: those keys are machine-local and this repository does not manage them. It reads the account's `settings.json` only, so `unset` means that file sets nothing, not that a session runs the default: an environment variable, a project setting or `/model` can still choose. With more than one account, `claude-model-agreement` says whether they match and lists them when they differ; if any account's file could not be read it says so and compares nothing.

With multiple accounts in scope, `claude-logins` fails when readable recorded logins share an `organizationUuid`, naming the organisation and the matching accounts. It reads `oauthAccount` in `~/.claude.json` for `default` and `<account-directory>/.claude.json` for other accounts. Missing or unreadable metadata is omitted; fewer than two recorded logins are reported as not compared. `--account` skips the comparison. This is the last recorded login, not live authentication: use the reported `CLAUDE_CONFIG_DIR` with `claude auth status` to inspect it, and with `claude auth logout` / `claude auth login` to correct it.

The `claude-imports` check, named per account the same way, reads the `@import` lines out of each account's generated `CLAUDE.md` and fails on a target that is not on disk. Claude Code reports nothing for an unresolved import — the session runs without those rules — so without this the loss is invisible. It checks **direct** imports only, which the PASS line says in as many words; a target that imports further files is not followed. `build-adapters.sh --check` runs the same scan and reports it separately from drift, because an unresolvable target is the case where the installed file matches what would be generated and is still wrong. References an adapter links without importing — the Git workflow, and the deliverable standards under `standards/` — are not imports and are outside this check; the build and `build-adapters.sh --check` refuse one that is missing, empty or unreadable.

## Update

Fetch tags, deliberately check out the desired release, run `install.sh`, then run `doctor`. Then run `bin/install-git-hooks.sh` with no arguments, on each machine: `install.sh` refreshes the Git hook and its policy library in this checkout only and `doctor` checks only those, so every other repository's copy stays at the old release until this runs (Release step 7 says what it prints). Do not automate `git pull` against `main`. The workstation repository should choose the release; this repository should remain unaware of machine inventory and Git identities.

## Develop skills

Run `bin/agent-harness skills install --dev` to replace managed copies with links into the current checkout. Return to release-like behavior with `bin/agent-harness skills install`. Both modes preserve unrelated real directories and fail on name conflicts. `bin/agent-harness agents install --dev` does the same for `agents/`, linking single files; an agent file the installer did not write is preserved, and a source name colliding with one is a conflict.

## Publish

`bin/agent-harness publish sync` updates marker-delimited public content in known, already-cloned consumer repositories. `--check` is read-only. Publication is never part of installation. `--consumer <name> --root <path> --ref <tag>` writes one consumer's mirrors into another checkout, such as a site worktree, from a release; README "Publishing" has an example.

## Release

1. Run `bin/lint-skills.sh`, `bin/vendor-check.sh`, and `tests/run.sh`.
2. Run `pre-commit run --all-files`.
3. Merge the reviewed change to `main`.
4. Create a signed `vMAJOR.MINOR.PATCH` tag on that exact tested commit.
   - Before creating it, fetch tags and run `git tag --contains <commit>`. With
     several sessions at work another may already have released that commit,
     and a second tag would release nothing new.
   - Write the subject as `Agent Harness vX.Y.Z: <what changed, as a claim>`.
     Nothing parses it, which is how one tag went out with a placeholder for a
     subject and another with only its version.
   - So far a new capability has been a minor version, and a fix or a
     documentation change a patch.
   - A pushed tag is never replaced. A machine that already fetched it refuses
     the new object, so a wrong subject stays as it is.
5. Push `main` and the explicit tag ref, then verify both remote refs. In a
   Claude Code session both pushes get the policy whatever is granted (they
   ask, or are refused under `deny`): `main` is protected, and `push` never
   covers a tag.
6. Let tag CI verify the tag and portable suite before workstation automation adopts it.
7. Refresh the estate's git hooks from the released checkout: `bin/install-git-hooks.sh`
   with no arguments walks the built-in repositories and every `llmctx.repo`
   registration and prints `current`, `refreshed` or `installed` per repository
   with a summary. The hook and its policy library live in `.git/`, which is
   never cloned, so a release that changes either leaves every repository's
   guard behind until this runs; a `refreshed` line is one that had.

If `fetch.pruneTags=true` is configured, do not fetch between creating and
pushing a new tag: Git may prune the local-only tag because it does not exist on
the remote yet. Publish the signed tag first, then resume normal fetching.

Tags and branches are not created or pushed by repository scripts. Those
external Git actions remain explicit.

## Recovery

Re-running `install.sh` is idempotent and repairs stale managed files. If `doctor` reports a conflict, inspect it before removal: conflicts indicate content that is not marked as owned by agent-harness. For repositories using Husky, Lefthook, or another `core.hooksPath`, integrate the branch check through that framework rather than overwriting it.
