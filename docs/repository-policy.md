# Repository policy

`.llmctx.json` is a small committed declaration of repository intent. It does not contain machine paths, identities, credentials, or client secrets.

## Schema

```json
{
  "schemaVersion": 1,
  "profile": "personal",
  "branchPolicy": "remind",
  "irreversiblePolicy": "ask",
  "outwardPolicy": "ask",
  "protectedBranches": ["main", "master"],
  "briefs": "tree",
  "claudeImport": true,
  "strandedExempt": ["backup/"],
  "mergePolicy": "hold"
}
```

All fields except `schemaVersion` are optional. Repository profiles are `personal` or `client`. Branch policies are `off`, `remind`, `ask`, or `deny`. `protectedBranches` must be a non-empty array of non-empty strings. A list of only spaces, such as `[" "]` or a space in Git config, is rejected as an empty one is.

`mergePolicy` resolves through the same four tiers as `branchPolicy`, and `agent-harness explain mergePolicy` reports which one answered. Its value is shape-validated, unlike `briefs` and `claudeImport`, because a misspelling should be heard from `repo diff` rather than silently ignored by the skill meant to obey it.

`hooks` is `managed` (default), `repo-owned`, or `unmanaged`. It is not in the example above because the default needs no saying and an explicit `managed` is a checked claim, not a no-op (see `core.hooksPath` below). It is read only from `.llmctx.json`, by `repo diff` and the hook installer; it has no git-config tier and `agent-harness explain` does not know it. Ownership metadata does not change `branchPolicy` or disable an existing guard.

`irreversiblePolicy` takes the same four values and governs actions that cannot be undone rather than the branch they happen on: force push, hard reset, history rewrite, force branch deletion, remote branch deletion, and a recursive delete whose target resolves outside the repository. One of those Git actions run by a command the gate does not know, as in `xargs git branch -D` or `mise exec -- git reset --hard`, asks as well, because the gate cannot tell what runs; an unquoted `echo git reset --hard` asks for the same reason, and the same text quoted as one string with spaces in it does not. A quoted word with no space in it counts as unquoted, so `echo "git" reset --hard` asks. Under `deny` that rule refuses, as every ask does there, an unquoted mention such as `echo git reset --hard` included; the outward gate does the same under its own `deny`, and quoting the text avoids it. The Codex gate does not take that rule. Its built-in default is `ask` for **both** repository profiles, because "stop and confirm before destroying something" is the same answer in a personal repository and a client engagement, where branch strictness genuinely is a dial. And `remind` is treated as `ask`, because reminding once that a destructive command is destructive and then allowing every one that follows protects nothing. An invalid effective value also makes a covered action ask, naming the bad value and its configuration source; it does not disable the gate or independently valid branch protection. Explicit invalid committed values, including `false` and an empty string, do not fall through to a lower-priority policy; `null` remains unset. Unexpected execution errors still fail open.

What it does not check is as deliberate: database drops, migrations against a non-local environment, `git rebase` and `git commit --amend`. The first two are not recognisable from a command string without guessing which connection string points where; the other two are the ordinary way to tidy a branch before review.

`outwardPolicy` takes the same four values and governs actions that leave the machine: `git push`, `gh pr create|comment|edit|review|ready|close|merge|reopen|lock|unlock|update-branch|revert`, `gh issue create|comment|edit|close|reopen|lock|unlock|pin|unpin|delete|transfer|develop`, and a `gh api` call that writes. Like `irreversiblePolicy`, its built-in default is `ask` for both repository profiles and `remind` is treated as `ask`. It applies to an action only where no grant covers it, and no grant covers anything on a protected branch.

A grant is the owner's yes for one branch. It lives in that branch's local git config as `branch.<branch>.llmctxGrant`, which is multi-valued:

| value | what it covers |
|---|---|
| `push` | pushing this branch to its own ref, never forced |
| `pr:new` | opening a pull request from this branch |
| `pr:N` | commenting on, editing, reviewing, marking ready, closing, reopening, locking, unlocking or updating the branch of pull request N |
| `issue:N` | commenting on, editing, labelling, closing, reopening, locking, unlocking, pinning or unpinning issue N |
| `merge:N` | merging pull request N |

```sh
git config --add branch.<branch>.llmctxGrant push
```

- Merging is its own value, so `pr:N` never covers a merge.
- A `gh pr` command that names no number acts on the branch's own pull request. `pr:new` or any `pr:N` on the branch covers it, and for a merge only a `merge:N`.
- **A merge under a merge hold asks whatever is granted.** Before a `gh pr merge` the gate reads the pull request's comments with `gh pr view`, run where the merge runs, and applies the merge-hold rules of [`review-merge-queue`](../skills/review-merge-queue/SKILL.md) step 1. A hold that stands makes the merge ask, under `deny` too where `merge:N` is held, and the prompt quotes each hold line with its `Agent:` line and its comment's address. A read that fails, takes longer than about five seconds or cannot be parsed asks, and the prompt says the pull request was not checked; so does a merge whose pull request the gate cannot tell. Under `off` no read is made. The gate parses no verdict prose: a `DO-NOT-MERGE` reaches it only through the `Merge hold:` line its comment carries.
- The outward gate reads `--local` config only. A grant in global or included config is ignored.
- `git branch -d` removes the grants with the branch.
- **No grant counts on a protected branch.** A grant goes only when its branch is deleted, and a protected branch never is, so a grant written there would cover every later session in that clone. On a branch named in `protectedBranches`, every action `outwardPolicy` governs gets the policy whatever the branch holds: it asks under `ask` and `remind`, and under `deny` each of them is refused there. The prompt says why and names no grant to write. Writing a grant for a protected branch still asks, and that prompt says the grant will not count. A detached HEAD is no branch and asks as before.
- **Writing a grant always asks**, under every policy but `off`, `deny` included. An agent can run `git config`, so that prompt is what makes a grant the owner's decision. It is raised only where the hook runs: a tool without it, such as Codex, writes a grant unprompted, and the gate honours that grant in a later Claude Code session. An Edit or Write to a repository's `.git/config` asks for the same reason, and so does `git branch -m` or `-c` where the repository holds a grant, because a branch's grants go with its name. Removing a grant is allowed.
- **Changing `outwardPolicy` with `git config` asks** in the same way, since the key decides whether the gate asks at all. So does changing `protectedBranches` with `git config`: the list decides where a grant counts, and a grant already on a branch counts again once the branch leaves the list. An Edit to `.llmctx.json` or to the global git config file is not caught, for either key.
- **Lowering `branchPolicy` or `irreversiblePolicy` with `git config` asks.** Either key can switch another gate off for the repository, so a write asks when it lowers the value in effect, on `off < remind < ask < deny` (`remind` counts as `ask` for `irreversiblePolicy`, as that gate treats it). The value in effect is whatever the resolver gives, from any tier, not only the repo-local key. A write that keeps or raises it is silent. What the gate cannot read counts as lowering: an unset, a value held in a variable or not one of the four, a flag it does not know such as `--worktree` or `--type`, or a value in effect that does not resolve. A write sent outside the repository (`--global`, `--system`, `--file`, a clone's `-c`) asks whatever its value, as a write to `outwardPolicy` does, since the gate has nothing to compare it with. Under `outwardPolicy off` a lowering does not ask here, as a grant write does not; under `deny` it asks. The prompt names the guard and says from what to what. `llmctx.profile` is judged the same way, because it sets the built-in `branchPolicy` (`client` is `deny`, `personal` is `remind`): a write or unset of it asks when the `branchPolicy` it leads to is lower than the one in effect, and the prompt says it lowers `branchPolicy` from X to Y through the profile. A `branchPolicy` set at any tier wins over the profile, so then the write is silent; a profile value the gate cannot read asks. A read stays a read with `--includes`, `--no-includes`, `--default <value>` and `--file <path>`, for every key the gate watches, and a key that only begins with one of these names is another key. This is Claude Code only, like the other prompts: the Codex gate is unchanged, and a session without the hook lowers either key unprompted. A Bash append to `.git/config` and an edit to `config.worktree` are not caught.
- No grant covers `gh issue create` or a `gh api` write, because neither names a number. They get the policy. No grant covers `gh pr revert` or `gh issue delete|transfer|develop` either: they create a new pull request or remote branch, delete an issue, or change its repository and number. Known literal `gh issue develop N --list` forms (also `-l`), including a repository selector or issue URL, only read linked branches and are allowed. Unknown flags, unquoted argument expansion or an additional write option still get the policy.
- A `gh` command that names its repository with `-R`, `--repo`, `GH_REPO`, `GH_HOST` or `GIT_DIR` gets the policy: a grant is for the branch's own repository.
- Some forms of a covered command get the policy whatever is granted. `gh pr merge N --delete-branch` and `gh pr merge N --admin` do with `merge:N` held, and `gh pr close N --delete-branch` with `pr:N`, because each does more than merge or close pull request N. So does a write that names a pull request or an issue by its URL, because the gate reads a number only. So does a push of anything but the branch's own ref: `git push origin v1.0.0` pushes a tag, which `push` does not cover.

This gate fails the other way from the other three. On a command it covers, anything it cannot read counts as no grant: an argument held in a variable, a flag it does not know, a directory it cannot resolve, a covered command behind a wrapper such as `op run --` or `xargs` (behind `xargs`, a `git config` that names a grant or policy key with no value written counts as a write, because xargs appends the value from its input, and so does one with no key written at all, unless it is plainly a read, because the key may come the same way), a covered command that follows a `git checkout`, `git switch`, `git symbolic-ref HEAD <ref>`, `gh pr checkout` or `gh co` in the same command, even a checkout that only restores a file (the gate reads the branch before the command runs), a config file git cannot parse, a grant value outside the table, a branch whose own name begins `heads/` or `refs/` (it is treated as no branch). A `protectedBranches` list that does not resolve protects every branch: the list is resolved with the rest of the policy, so an empty list, a list with no name in it or a `.llmctx.json` with an invalid value in any validated key means no grant counts in that repository until it is mended, and the prompt names the error. The same goes for a command that runs inside the repository's `.git` directory, where the committed file cannot be read, and there an `off` that does not come from repo-local config asks. An invalid `outwardPolicy` makes this gate ask. It does not switch this gate off, and it leaves the branch gate and the pre-commit backstop as they were: `agent-harness explain outwardPolicy` and `agent-harness repo diff` report the bad value. The hook is `<account>/hooks/outward-gate.sh`, and its header lists what it does not claim to catch, which includes every `gh` command not named above and a command handed to another shell.

## Declarable conventions

Two checks are positions a repository may reasonably take the other side of. Both default to the stricter value, so a repository that says nothing is checked exactly as before; declaring the choice turns a `MISSING` into an `OVERRIDE`.

`briefs` is `tree` (default) or `tracker`. `tree` expects `docs/briefs/README.md`. `tracker` says the narrative lives on the issue tracker and there is deliberately no mirror in the repository — *a brief that restates its ticket is worse than no brief, because it is a second copy to drift.*

`environment` is optional. It declares the hosting target, cloud identifiers,
secret NAMES, tools and MCP server names a project needs — never a value and
never a vault reference. The validator constrains every field, not only
`secrets`: cloud keys and values must be plain identifiers, tools and MCP names
plain slugs, and any string carrying a scheme (`://`), an `@` or a known credential shape is
rejected wherever it appears in the block. `target` must
name a file in `targets/`. `agent-harness env check` reports whether the declaration
resolves on this machine; `agent-harness env explain` prints it with the steps that
remain manual.

`claudeImport` is `true` (default) or `false`. `true` expects a `CLAUDE.md` whose body is `@AGENTS.md`. `false` says the repository is deliberately tool-neutral and keeps `AGENTS.md` alone.

`mergePolicy` is `hold` (default), `review-and-merge`, or `queue`. It says what a session may do with a pull request it has finished, and it is the first key on this ladder that **no hook reads**: it governs what a session chooses, not what it is stopped from doing, so its readers are skills. It does not change the rule that nothing pushes or opens a pull request without being asked — it decides what happens once that has been asked for.

| value | what a session does with a green pull request it authored |
|---|---|
| `hold` | records the review on it, says it is ready, stops |
| `review-and-merge` | dispatches a **fresh** reviewer, never its own authoring context, with the PR body's claims as the brief; merges only on a clean verdict, after CI, then cleans up by the §5 rules; a finding goes back through fix and re-review |
| `queue` | a named owner or a merge queue merges; the session says it is ready and moves on |

`hold` is the default for both repository profiles. A merge is the one step in the flow where a person in the loop costs least and protects most, so the cautious answer is what a repository gets for saying nothing; the other two are a committed decision with a diff rather than a sentence in a chat log. Note that `review-and-merge` needs a per-project permission rule allowing `gh pr merge` as well: the policy says what should happen, and the rule is what lets it.

`strandedExempt` is a list of branch-name prefixes, empty by default. `bin/worktree.sh status` reports a branch with commits past a protected branch and no pull request as `STRANDED`; a prefix listed here (for example `backup/`, for branches kept on purpose and never meant to merge) suppresses that headline for branches that start with it. The row is still reported, so nothing is hidden; only the judgement is withheld. It is read by `worktree.sh` alone and is not shape-validated, like the two keys above.

These exist because both were being reported against repositories that had chosen otherwise on purpose, and a checker a mature repository must learn to ignore is a checker nobody reads.

## Resolution

Values resolve in this order:

1. repository-local `git config llmctx.*` values;
2. committed `.llmctx.json` values;
3. global `git config --global llmctx.*` values where supported;
4. built-in defaults.

For the policy keys above (`profile`, `branchPolicy`, `protectedBranches`, `irreversiblePolicy`, `outwardPolicy` and `mergePolicy`), the repository-local tier is `.git/config` alone. A value in a file it pulls in with `include` or `includeIf`, or in a worktree's `config.worktree`, is not read. The same rule already applied to grants. It is deliberate: the outward gate asks before a `git config` write to `outwardPolicy` or `protectedBranches`, and before an Edit or Write of `.git/config`. A value read from an included file that a session can edit freely would get round both. `llmctx.contextProfile` is the deliberate exception: it is read from every Git config scope, includes and `config.worktree` among them, so that a whole tree can share one context profile through a conditional include. A repository that wants a setting to differ between machines or worktrees puts it in `.git/config` or global config. One that wants it the same everywhere commits it to `.llmctx.json`.

The built-in repository profile is `personal`. Its branch policy is `remind`. A committed `client` repository profile changes that default to `deny`. Protected branches default to `main master`.

Inspect the effective value and its source with:

```sh
bin/agent-harness explain profile
bin/agent-harness explain branchPolicy
bin/agent-harness explain protectedBranches
```

The branch gate and the pre-commit backstop decide from four keys: `schemaVersion`, `profile`, `branchPolicy` and `protectedBranches`. An invalid value in any other key, such as a misspelt `mergePolicy` or an `environment` block that does not validate, leaves their answer unchanged. A value the resolver rejects in one of the four (an unsupported `schemaVersion`, an unknown `profile`, a misspelt `branchPolicy`, a `protectedBranches` that is empty or holds only spaces), or a file that is not valid JSON, makes both allow: the gate says nothing, and the backstop prints a warning that the branch check was skipped. Either way `agent-harness explain` and `agent-harness repo diff` go on reporting the invalid value.

Other readers take the protected list through the same resolver. `worktree.sh new`, `status`, `reclaim` and `sweep`, `agent-harness msg`, the Codex gate and `agent-harness delegate` read it from the branch keys alone, so a bad value in another key does not change their answer. Where the four do not resolve, `delegate` refuses, `sweep` lists nothing for deletion, and the rest still read the list, from its sources in the resolver's order, passing over a value of only spaces, then `main` and `master`; `new` and `status` say so. The outward gate reads it with the rest of the file and protects every branch when the file does not resolve. [Policy resolution](knowledge/guardrails/policy-resolution.md) walks through each reader.

## Where a repository may live

`sync-location` reports `CONFLICT` when either the working tree or the shared Git directory
resolves beneath a file-sync root: iCloud Drive, `~/Library/CloudStorage`, Dropbox, OneDrive or
Google Drive, including the renamed folders a second linked account produces. `~/Documents` and
`~/Desktop` count only when iCloud's Desktop & Documents option is on.

Both paths are tested because a linked worktree keeps its refs in the shared Git directory, and
those refs are what corrupt. A sync client created collision-duplicate files named `<name> 2`
inside `.git/refs`, `git fetch` then failed with `fatal: bad object refs/heads/... 2`, and the
checkout reported a stale `origin/main` for days with no visible error.

Moving the repository is the fix. `"syncLocation": false` in `.llmctx.json` declares that the
owner accepts the risk, and reports `OVERRIDE` instead, on the same reasoning as `claudeImport`
and `briefs`: a checker a mature repository must learn to ignore is a checker nobody reads.

## Adoption

Run `bin/agent-harness repo diff /path/to/repo`. It checks policy resolution, canonical `AGENTS.md`, the Claude import, the briefs convention, Git-hook state, and whether the repository sits under a file-sync root. It does not create or edit anything.

The `rule-restatement` check compares project `AGENTS.md` and `CLAUDE.md`
with this installation's `rules/*.md`. It reports runs of at least 25
consecutive whitespace-separated words, preserving case and punctuation. Each
notice names the project file and starting line, the matching rule file and a
preview of the first words. Standalone Markdown imports (`@...md`) remain
references; words are not joined across imports or files. This is a verbatim
check, not a paraphrase detector.

Statuses are:

- `OK`: matches the resolved policy and conventions;
- `OVERRIDE`: an intentional repository-local Git override, or a convention the repository declared in `.llmctx.json`;
- `LOWERED`: a repo-local or global Git config sets `branchPolicy` or `irreversiblePolicy` weaker than the committed `.llmctx.json` and the profile default would give, on `off < remind < ask < deny` (`remind` counts as `ask` for `irreversiblePolicy`). It is its own row, `branch-policy-lowered` or `irreversible-policy-lowered`, whose `actual` reads `<key> is <now>, down from <before>`; a repo-local `profile` switch that drops the default (client to personal) counts, and its remediation names `llmctx.profile`. A value that matches or raises the baseline is not reported as lowered: for `branchPolicy` it is `OVERRIDE` on the `branch-policy` row, and for `irreversiblePolicy` it produces no row at all. An off-ladder committed `irreversiblePolicy` is read as `ask`, as the gate reads it. An `irreversiblePolicy` row is reported even when `.llmctx.json` does not parse, and an off-ladder value in effect is shown as written, for example `stirct (read as ask)`. A `branchPolicy` row is not: the branch rule does not resolve then, so nothing is compared. Like `OVERRIDE` it is reported and does not make the command non-compliant. The same line is named at session start by the Claude Code notice and by `agent-harness env session`;
- `MISSING`: a required convention is absent;
- `CONFLICT`: policy is invalid, a declaration disagrees with the repository's state, or the repository's location is unsafe for Git;
- `STALE`: an installed managed component differs from this release;
- `RESTATED`: a project instruction file repeats shared-rule text; this notice does not change the command's exit status;
- `UNKNOWN`: another hook framework or foreign component owns the seam and the repository has not declared it (see `core.hooksPath` below). The restatement check also uses `UNKNOWN` when it cannot complete its inspection. A `project-scaffold` placeholder hook (`scaffold-hook-shim`) is not foreign — it exists to be replaced by `bin/install-git-hooks.sh` — so it is reported `MISSING`, with that command as the remediation. Nor is the shim pre-commit.com generates (`# File generated by pre-commit`, from `pre-commit install` or a global `init.templateDir`), which is also `MISSING`: the installer chains it after the backstop as `pre-commit.local`, so its checks keep running, including from a config added later. Where that slot is taken, the installer replaces only a shim that runs nothing anywhere: it skips a missing config, has no `pre-commit.legacy`, and its config is in no work tree and on no ref, since one hook serves them all. Any other shim is refused like a foreign hook, and `repo diff` then names a manual fix rather than the installer. Recognition is stricter than pre-commit's own, which claims any file holding its ID hash: here only the `INSTALL_PYTHON` and `ARGS` lines may differ from pre-commit's template, and only as pre-commit writes them (an interpreter path as shlex quotes it, and exactly `hook-impl --config=<path> --hook-type=pre-commit --skip-on-missing-config` with the path made only of `[A-Za-z0-9_@%+=:,./-]`), so an edited shim is never read as running nothing and pre-commit runs exactly the config the check reads. A config path that is absolute or contains `.`, `..` or an empty segment counts as one that could run somewhere, so its shim is never replaced. A pre-commit config that checks branches itself, such as `no-commit-to-branch`, leaves the agent-harness backstop `MISSING`, unlike a `core.hooksPath` framework, which is `UNKNOWN` with its branch checks reported under `policy-enforcement`.

`MISSING`, `CONFLICT`, and `STALE` make the command non-compliant. `OVERRIDE`, `LOWERED` and `UNKNOWN` are reported without pretending the tool owns an external framework.

## Declining managed hooks

`"hooks": "unmanaged"` deliberately declines the managed backstop. `repo diff`
reports `git-hook` and `git-policy-library` as `OVERRIDE`, without requiring an
alternative framework. It also reports `policy-enforcement` as `OVERRIDE`,
"not checked", so a declined repository with no branch check at all is still
visibly one whose enforcement nobody certified. Missing hooks remain `MISSING`
when this choice has not been declared.

A marked managed backstop still present at Git's configured hook path, as
`pre-commit` or in a chained slot (`pre-commit.local`, `pre-commit.legacy`), is
an ownership `CONFLICT`; the ordinary checks retain its actual freshness findings.
An unreadable hook path is also a conflict rather than a verified opt-out.
Review the installation and ownership choice; nothing is uninstalled automatically.

The installer skips `unmanaged` and `repo-owned` declarations, including during
the registry-wide release refresh and when given an explicit repository path.
A fresh repo-owned clone therefore cannot be silently adopted while its
`core.hooksPath` configuration is missing. Invalid or unreadable ownership is
reported and skipped, and the installer then exits 1 after processing every
repository, so bootstrap reports the backstop as not refreshed; reading a policy
file requires `jq`. Existing hooks and policy libraries are left untouched in
each of these cases.

Ownership is read from the `.llmctx.json` of the checkout the installer is
given, while linked worktrees share one hooks directory. Installing from a
worktree whose branch declares `managed` therefore writes the hooks a main
checkout declaring `unmanaged` declined; `repo diff` on that main checkout then
reports the `hooks-owner` `CONFLICT`. Keep the registry pointed at main checkouts.

## `core.hooksPath`

Unless unmanaged ownership is declared, when a repository sets `core.hooksPath`, a hook framework owns that seam and `git-hook` is reported `UNKNOWN`. It previously stopped there, and skipped the policy-library check entirely — so a repository with `core.hooksPath` set and no branch enforcement at all printed `Result: compliant`, which is the one output nobody re-reads.

A separate `policy-enforcement` finding now answers the question that actually matters — *is the branch policy enforced anywhere?* — with three outcomes:

- `OK`: hooks in that directory resolve llmctx policy;
- `UNKNOWN`: they check a branch by other means, so the repository is guarded but `.llmctx.json` and `git config llmctx.branchPolicy` are **inert** there;
- `MISSING`: no branch check was found, or the directory does not exist.

The middle case is the common one, and it is the reason the check exists: guarded and unconfigurable looks identical to configured until someone changes `branchPolicy` and nothing happens.

A repository whose own committed hook is the guard, and deliberately stricter than llmctx policy would be, can say so: `"hooks": "repo-owned"` in `.llmctx.json` (`managed`, the default, means this release installs and refreshes the backstop). `repo-owned` names a hook framework the repository tracks and points `core.hooksPath` at; a hook copied into `.git/hooks` is not that, so the key requires `core.hooksPath`, and a global or system `core.hooksPath`, an untracked or ignored directory, or `.git/hooks` itself is not that either. The test is the repository's own index applied to the hook files themselves: the directory has to be in a work tree of this repository and hold a tracked hook that checks a branch or resolves llmctx policy. A linked worktree pointing at the main checkout's tracked hooks passes; a tracked README beside an untracked hook does not; otherwise the declaration is a `hooks-owner` `CONFLICT`. With it declared, and `core.hooksPath` holding such a hook:

- `git-hook` is `OVERRIDE`: that directory owns the hook framework, and its hooks are refreshed by the repository rather than by the release walk, so it sits outside that signal on purpose. The row claims ownership and nothing else; whether a branch check exists, and whether it consults llmctx policy, is the next row's to say;
- `policy-enforcement` is `OVERRIDE` **only if the evidence grep still finds a branch check there**, and `OK` as before if those hooks resolve llmctx policy. No tracked branch check is a `CONFLICT` on the declaration and still `MISSING` on enforcement; a directory that does not exist, names a file, or cannot be read is `MISSING` with that reason. A repo-owned declaration can say who owns the hook; it cannot hide that nothing enforces.

What the key does not do: it does not make llmctx policy apply inside that hook framework, so unless those hooks resolve it themselves, `branchPolicy` in `.llmctx.json` and `git config llmctx.branchPolicy` stay inert there. When `core.hooksPath` is unset in a clone that declares it, `repo diff` reports a `hooks-owner` `CONFLICT`: the declaration says the repository's hooks are the guard, and git is running the managed ones instead, which is the one state the declaration must not paper over. The mirror contradiction is reported the same way: an explicit `managed` in a clone whose `core.hooksPath` is set, since git is running that framework and not the managed backstop. Saying nothing is still `UNKNOWN`, exactly as before; only an explicit claim is checked against the clone. `null` reads as unset, as it does for the other declarable keys; a `core.hooksPath` git cannot expand is reported as a directory that does not exist, which is what git itself will say; one that names a file is reported as not a directory. Every `hooks-owner` row names the scope the value came from, since `core.hooksPath` is often global, and its remediation unsets it at that scope; a value injected with `-c` or `GIT_CONFIG_PARAMETERS` is named as that override. With `repo-owned` declared and `core.hooksPath` unset, the managed rows below the `CONFLICT` carry no remediation of their own: the one fix is on the `CONFLICT`. The scope read needs git 2.26; an older git gets the plain read, with the scope reported as unknown.

The value is validated by `repo diff` itself, as a `hooks-owner` `CONFLICT`, and deliberately not by the shared resolver in `bin/lib/policy.sh`. The installer skips an invalid value without changing hooks. A misspelling has to be heard, because the key exists to end a permanent `UNKNOWN` and a dropped typo would recreate one. But it must not fail the resolve: ownership metadata must never be able to switch the guard off, and when this was decided the managed hooks skipped their branch check whenever policy did not resolve. They now skip it only for the keys that decide the branch rule (see [Resolution](#resolution)).
