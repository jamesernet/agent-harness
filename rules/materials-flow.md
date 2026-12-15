# Materials Flow

Where a project's approved materials live, and how a file gets from a draft to the master. Materials means brand files (logos, guides, fonts and colors, icons), collateral (one-pagers, checklists, decks, handouts), document templates, and reference copies. It doesn't mean code or business records.

**Where a project says otherwise, the project wins.** A project that follows this flow records its own repo names, folders and decisions in its own docs; this file says only the shape.

**This is a pattern, not an instruction to set one up.** Opening a PR, tagging, releasing, publishing and copying to the archive happen only when the owner asks, as everywhere else.

## One master per kind of thing

Each kind of asset has exactly one master, and everything else is a copy of it.

| Kind | Master | Not here |
|---|---|---|
| Work in progress: designs, drafts, copy being written | The tool it's made in: a design tool, a docs editor | Never in the materials repo |
| Approved materials | A private **materials repo**: approved files only, large files in Git LFS, a register, a CI check, release tags | Drafts, business records, credentials |
| Public subset: logos, guides, press and event downloads | Generated from a materials release into the place the public sees, usually the project's site | Never edited by hand |
| Business records: plans, financials, investor material, signed agreements, client records | A restricted shared drive, or an archive with access control | Never in a repo, never handed to an agent |
| Archive and backup of all of the above | The owner's archive store, such as a NAS | Not where collaboration happens |

"What's correct for this iteration?" is then always answerable. For approved materials, it's the latest release tag of the materials repo. For anything else, it's whatever the project's index of masters points to.

## Standard kit

A project that adopts this pattern can copy this list into its asset index,
adding or dropping rows to fit its needs. Where a project says otherwise, the
project wins. Each retained item is `current` with its registered files, or
`missing` with a note. This remains a pattern, not an instruction to create
assets or set up a materials repo.

| Item | Notes |
|---|---|
| Brand guidelines and logo sheet | PDF, generated from the project's guidelines source where possible rather than maintained as a second copy. |
| Logo files | Mark, wordmark, horizontal and stacked lockups, and compact icon. Primary colorway, mono dark and mono light; SVG, PNG at 1×/2×/4×, and PDF. Prefer designer exports; a composition records which exports it uses. |
| Palette sheet | Generated from the project's tokens. |
| Fonts | Desktop fonts and, where self-hosted, web subsets, with each license alongside. |
| Icons | Screen and print sets, with each set's license recorded. Permission to use icons in documents may differ from permission to redistribute their files. |
| Motifs | Recurring brand graphics as standalone files. |
| Favicon set and OG image | Usually generated in the site. Register them as copies of the mark, or record why not. |
| Social set | Profile image, banners, a post template and the registered static OG image. |
| Email kit | HTML and plain-text signature, header and footer. |
| Video-call backgrounds | Dark and light, 1920×1080, with the logo inside the 4:3 crop. |
| Intro video or animation | A loading or intro screen, or a short brand reel. Register only the approved final export; iterations stay in the working tool. Record the tool or model, prompt, date and provider's license terms in `origin`. Composite the registered mark file into any frame that shows it; do not use a generative rendering of the mark. For loading screens, weigh video's load time against a CSS or SVG animation of the real mark. |
| Letterhead and memo templates | Formats the project uses, such as `.dotx`/`.docx` or HTML for its renderer. |
| Deck template | `.key` and `.pptx`. |

## The flow

1. **Draft** in the working tool. Reviews and revisions happen there, in comments or on a review page, never in the materials repo.
2. **Approve.** The owner signs off.
3. **Register.** Export the approved file and name it by the project's naming rule; a common one is `<brand>-<asset>-<variant>-<colorway>-<size>-v<NN>.<ext>`. Add an entry for it to the register: path, origin, notes, size, SHA-256. Then open a PR. The CI check confirms that every file is registered and that hashes, names and required items are right. A superseded file moves to an archive folder in the same PR; nothing is deleted.
4. **Release.** After the merge, tag the repo, for example `<repo>-vYYYY.MM.N`. Attach a zip of the real files to the release, because a forge's source archives can contain LFS pointers rather than the files; that's GitHub's default.
5. **Publish.** A script copies the public subset, listed in a data file, from the release into the site. It checks every file against the register, refuses LFS pointers, and removes files that are no longer listed. The result goes to the site by PR.
6. **Archive.** Copy the release to the archive store and verify every hash there. Run the check in its content-required mode, so a copy holding only LFS pointers fails.

## Rules that catch the usual mistakes

- **Approved files only in the materials repo.** The check fails on a drafts folder.
- **A register entry for every file**, with its SHA-256. The register is the answer to "which file is the real one".
- **Licenses decide what can be public.** A license that allows using an asset inside your own documents may forbid redistributing the asset file itself; stock icon sets commonly do. Check before a file enters the public subset, and record the license in the register.
- **Byte-exact storage.** Disable line-ending conversion for materials folders, or registered hashes will stop matching.
- **Watch global ignore rules.** A common global pattern for macOS folder icons, `Icon?`, also matches a folder named `icons` on a case-insensitive filesystem. Re-include it in the repo's `.gitignore`.
- **Merge PDFs with a tool that keeps the text layer.** Some image-based merges turn the pages into pictures, so the text can't be searched or copied.
- **Agents never move business records or credentials** into a materials repo, a public subset, or a review page.

## The org profile is a public subset

A GitHub organization's page is `profile/README.md` in its public `.github` repo. Treat it as one more public subset: its master is an `org-profile/` folder in the materials repo, and `.github` gets a published copy. `templates/org-profile/` has a starting settings file and a README skeleton.

- **There is no pointer option.** GitHub renders only a real file at that path. An include, a submodule or a cross-repo symlink shows nothing, so `.github` always holds a copy.
- **Every published Markdown file says where it came from.** The publish step adds an HTML comment naming the source and release, such as `<!-- generated from <org>/materials@<tag>/org-profile; edit there -->`. The registered source never carries it, because the tag doesn't exist yet when the file is registered. It goes on the first line. Issue and pull request templates are the exception and carry no marker: their body pre-fills every new issue or pull request, where the comment would show in the editor. GitHub doesn't render the comment on a page.
- **A settings file maps each published file to a registered one.** `[profile]` keys are paths under `profile/` in the `.github` repo. `[root]` keys are paths from that repo's root, so `SECURITY.md` and `.github/ISSUE_TEMPLATE/bug.md` both fit. A key is relative: never `..`, never a leading `/`, never under `.git/`, and a `[root]` key never starts with `profile/`. Each value is a path in the register, so a published file is byte-exact with a registered one, apart from the generated-from line. One registered file can feed both the site and the org page. Files in `org-profile/` follow the project's naming rule, like any material.
- **Publish from a release tag.** The publish step reads files at the tag, never from the working tree, and checks each one like the site publish step: it must be registered, current, the registered size and SHA-256, and real content rather than an LFS pointer. It removes files from `profile/` that are no longer listed. It never removes files outside `profile/`, because the repo holds other files too. It commits on a local branch, and the owner decides when to push.
- **Images must be public.** A private materials repo can't serve them. Publish them into `profile/` in the `.github` repo with the README, or serve them from the site.
- **Org settings come from the same file.** The org's description, website and email are another copy of the profile, and they drift first. Keep them in the settings file and give the publish step a drift check, with an apply mode that changes only the fields that drift, for example with `gh api -X PATCH orgs/<org>`. A field the file leaves out is left alone; a field set to an empty string is cleared. GitHub reports an unset field as `null`, so the drift check treats `null` and an empty string as equal.
- **The copy follows the project's claims rule.** A public page is held to the same rule as the site. Until the product is live, state beliefs as what you're building and why, not as facts about the product.
- **`.github` history is public.** Every draft commit, and its author, is readable. Write and review copy in the working tool, then publish once per release. Don't iterate in `.github`.
- **Test the publish step in the repo.** It writes to a public repo and to the org's settings, so put its checks in the repo's CI, run against scratch copies. Don't let them rest on a one-time manual run.
- **A members-only page lives in `.github-private`.** Its `profile/README.md` is shown only to org members. Use it as the internal map: where each master lives, how to start work, and which repos matter. Every member sees it, so keep secrets and business records out of it.
- **`.github` also holds org-wide defaults.** Community health files, such as `SECURITY.md` and issue and pull request templates, apply to every repo in the org that lacks its own. Workflow templates in `workflow-templates/` are offered as starters when someone creates a workflow; they aren't applied. A LICENSE, CODEOWNERS or Dependabot config is not inherited. Inside the `.github` repo, GitHub reads a file in the repo's own `.github/` folder before the same file at the root, so a stray `.github/SECURITY.md` overrides the published root one. A security policy that offers researchers legal protection is a legal promise, so its wording needs counsel.
- **One master per org.** Don't share a master across organizations that are separate accounts or clients. Share the pattern; let each org keep its own instance.
