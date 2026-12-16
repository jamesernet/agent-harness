---
name: setup-org-profile
description: Put a GitHub organization's profile page under a master in its materials repo - survey the org, ask the owner the decisions the pattern leaves open, create org-profile/ with a settings file and README, copy and adapt the reference publish script with its tests in CI, then prepare the materials and .github pull requests when the owner asks. User-invoked as /setup-org-profile <org>.
disable-model-invocation: true
---

# Set up an org profile

The authority is the section "The org profile is a public subset" in the
agent-harness rule `rules/materials-flow.md`. Read all of it before step 1.
This skill is the order of work and the questions to ask; where the two
disagree, the rule wins. The starting files are in `templates/org-profile/`:
`settings.example.toml`, two README skeletons, and the reference
`publish_org_profile.py` with `test_publish_org_profile.py`.

Both live in the agent-harness runtime, the directory above the `bin/` that
holds the agent-harness command named in your tool adapter. If you can't find
them there, read them from the agent-harness repository. Don't work from
memory of either: both change.

Slash-only, because it creates files in two repositories and ends in pull
requests that publish a public page.

## Procedure

1. **Survey the org, read-only, and report before asking anything.**
   - **`.github`:** does `<org>/.github` exist, and is it public? List every
     file under `profile/` and at the root (`gh api repos/<org>/.github/contents/profile`).
     A `profile/README.md` without a generated-from line on line 1 was
     published by hand, so step 3 adopts it rather than starting fresh.
   - **Org fields:** `gh api orgs/<org>`, for the description, website
     (`blog`) and email.
   - **Materials repo:** is there one? If so, record its register format,
     its naming rule, the check's list of material folders, `.gitattributes`,
     its CI, how releases are tagged, and the site publish step with its
     never-publish list, if any.
   - **Account route:** which provider account the org's local tree is routed
     to (`doctor`, run with the agent-harness command, lists the routes). If this session runs under
     a different account, stop and say so. A client org's master is the
     client's, worked on under the client's account.

2. **Ask the owner the decisions the pattern leaves open.** One question at a
   time, each with a recommended answer and the evidence from step 1 (the
   [interview-me](../interview-me/) pattern). Don't guess any of them.
   - **No materials repo:** whether to create one. Recommend the minimal repo
     the rule describes: a register, its check, CI and `org-profile/`, with
     brand files later.
   - **Stealth stance:** in stealth, `README.skeleton.md`; with a live
     product, `README.live.skeleton.md`.
   - **Public email:** the `[org].email` value, or leave the field out so the
     live value is left alone.
   - **Security-report channel:** where reports go, and whether counsel words
     any safe-harbor statement. Until both are settled, leave `SECURITY.md`
     out of `[root]`.
   - **Claims rule:** which of the project's documents the copy is held to.
   - **For a hand-published page,** each live image that isn't a registered
     file: register an export of it, or switch to a registered master.

3. **Create the master on a branch in the materials repo,** following that
   repo's branch and worktree conventions.
   - From the templates, write the README and the settings file under
     `org-profile/`, named by the repo's naming rule, at `v01`.
   - For a hand-published page, follow the rule's "Bringing a hand-published
     page under a master": the live README verbatim as `v01`, the live org
     fields as `[org]`, each `[profile]` key equal to its live path, and every
     file already under `profile/` listed.
   - Make the repo's check treat `org-profile/` as a material folder, and
     add `org-profile/** -text` to `.gitattributes`.
   - Register every new file with the repo's own register tooling.
   - Draft the copy, and have the owner review it, in the materials repo or
     their working tool. Never iterate in `.github`, whose history is public.
     Review it against the claims rule from step 2, with the banner's own text.

4. **Add the publish step.** Copy the two reference files into the materials
   repo, for example into `scripts/`, and edit only the block marked "ADAPT
   WHEN COPYING":
   - `SOURCE_REPO`, `DOTGITHUB_REPO`, the settings glob and the archive
     folder name;
   - the register's path, and `read_register()` if its format differs;
   - the never-publish list's path, `read_never_list()` for its format, and
     `on_never_list()` to match the way the site publish step matches. If the
     site step keeps no such list, add one and have both steps read it.

   In the test file, adapt `register_bytes()` and `never_bytes()` to match
   the two readers; the rest takes its names from the script. Run the tests
   in the repo's CI (Python 3.11 or later), and run them locally before the
   pull request.

   Then try it without publishing: tag the branch with a local-only scratch
   tag, run `publish <.github checkout> --tag <scratch> --dry-run` and
   `org --tag <scratch>`, and delete the tag. For an adopted page, expect no
   org drift and only the changes the owner chose in step 2.

5. **Publish only when the owner asks, one step at a time.**
   - Push the branch and open the materials pull request.
   - After it merges, the owner tags a release.
   - Run `publish` from that tag against an up-to-date `.github` checkout. It
     commits on a local `profile/<tag>` branch; push it and open the `.github`
     pull request only when asked.
   - Run `org --apply` only when asked, and only for the fields that drift.
   - After the `.github` merge, look at the live page.

## Report

What exists now, with links: the materials pull request, the scratch-tag dry
run's output, and the `.github` pull request if there is one. Then what the
owner still has to decide, from step 2. Name anything left out on purpose,
such as `SECURITY.md` waiting on counsel.
