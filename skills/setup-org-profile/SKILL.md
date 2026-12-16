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
     file in it, nested ones included:
     `gh api 'repos/<org>/.github/git/trees/HEAD?recursive=1' --jq '.tree[] | select(.type=="blob") | .path'`.
     A `profile/README.md` without a generated-from line on line 1 was
     published by hand, so step 3 adopts it rather than starting fresh. Note a
     `.github/SECURITY.md`, which overrides a root one.
   - **Org fields:** `gh api orgs/<org>`, for the description, website
     (`blog`) and email.
   - **Materials repo:** is there one? Look in the org (`gh repo list <org>`)
     and ask if it isn't there; it can sit elsewhere. If there is one, record
     its register format, its naming rule, the check's list of material
     folders, `.gitattributes`, its CI, how releases are tagged, and the site
     publish step with its never-publish list, if any.
   - **Account route:** which provider account the org's local tree is routed
     to (`doctor`, run with the agent-harness command, lists the routes). If
     this session runs under a different account, stop and say so. A client
     org's master is the client's, worked on under the client's account.

2. **Ask the owner the decisions the pattern leaves open.** One question at a
   time, each with a recommended answer and the evidence from step 1 (the
   [interview-me](../interview-me/) pattern). Don't guess any of them.
   - **No materials repo:** whether to create one. Recommend the minimal repo
     the rule describes. If the owner declines, stop: the rule keeps the
     master nowhere lighter. If they agree, the owner creates a **private**
     repo, or tells you to. Use the reference script's formats for the
     register (`file-register.json`, `{"files": [...]}`) and the
     never-publish list (`{"never": [...]}`), so its readers need no change,
     and write a minimal check and CI for them in step 3.
   - **No `.github` repo:** the owner creates it, public, before step 5.
   - **Stealth stance:** in stealth, `README.skeleton.md`; with a live
     product, `README.live.skeleton.md`.
   - **Public email:** a value; `""`, which clears the live email; or leave
     the field out, which leaves it alone. The template ships `""`, so change
     it if the owner wants the live email kept.
   - **Security-report channel:** where reports go, and whether counsel words
     any safe-harbor statement. Until both are settled, leave `SECURITY.md`
     out of `[root]`.
   - **Claims rule:** which of the project's documents the copy is held to.
   - **For a hand-published page,** each live image that isn't a registered
     file: register an export of it, or switch to a registered master.

3. **Create the master.**
   - **Draft first, outside both repos.** Draft the README from the skeleton
     in the owner's working tool, and have them review it there against the
     claims rule from step 2. Read the banner's text as copy too; the README
     shouldn't repeat it. Drafts never go in the materials repo, and never in
     `.github`, whose history is public. A hand-published page skips this: its
     live README is already approved.
   - **Once approved,** on a branch in the materials repo (following its
     branch and worktree conventions), write the README and the settings file
     under `org-profile/`, named by the repo's naming rule, at `v01`. For a
     hand-published page, follow the rule's "Bringing a hand-published page
     under a master".
   - Make the repo's check treat `org-profile/` as a material folder, and add
     `org-profile/** -text` to `.gitattributes`.
   - Register every new file with the repo's own register tooling.

4. **Add the publish step.** Copy the two reference files into the materials
   repo, for example into `scripts/`, and edit only the block marked "ADAPT
   WHEN COPYING":
   - `ROOT`, if the script doesn't sit one folder below the repo root;
   - `SOURCE_REPO`, `DOTGITHUB_REPO`, the settings glob and the archive
     folder name;
   - the register's path, and `read_register()` if its format differs;
   - the never-publish list's path, `read_never_list()` for its format, and
     `on_never_list()` to match the way the site publish step matches. If
     there is no such list, the rule says what to do.

   In the test file, adapt `register_bytes()` and `never_bytes()` to match
   the two readers; the rest takes its names from the script. Run the tests
   in the repo's CI (Python 3.11 or later), and run them locally before the
   pull request.

   Then try it without publishing: tag the branch with a local-only scratch
   tag, run `publish <.github checkout> --tag <scratch> --dry-run` and
   `org --tag <scratch>`, and delete the tag. Without a `.github` repo yet,
   dry-run against a local `git init` repo with one commit and `origin` set
   to `<org>/.github`'s URL. For an adopted page, expect no org drift, and
   only the changes the owner chose in step 2 plus the README's
   generated-from line.

5. **Publish only when the owner asks, one step at a time.**
   - Push the branch and open the materials pull request.
   - After it merges, the owner tags a release. Fetch it (`git fetch --tags`).
   - Run `publish` from that tag against an up-to-date `.github` checkout. It
     commits on a local `profile/<tag>` branch; push it and open the `.github`
     pull request only when asked.
   - Run `org --apply` only when asked.
   - After the `.github` merge, look at the live page.

## Report

What exists now, with links: the materials pull request, the scratch-tag dry
run's output, and the `.github` pull request if there is one. Then what the
owner still has to decide, from step 2. Name anything left out on purpose,
such as `SECURITY.md` waiting on counsel.
