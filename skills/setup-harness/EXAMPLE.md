# Invented consumer walkthrough

All names and paths below are made up. The adopter has an existing private
configuration repository, chooses both tools, and approves two new files there:
`agent-harness/setup.gitconfig` and `agent-harness/setup.md`. The interview follows
that repository's worktree rules. Nothing in this example signs in, installs or
activates configuration. Existing unrelated Git settings and includes survive.

## Answers and native Git fragment

In command examples, `HARNESS` denotes the absolute agent-harness command named
in the adopter's tool adapter; resolve it there rather than assuming a bare
command is on PATH. `repo` denotes the approved target repository path. The
interview does not execute the later activation commands.

The adopter wants an extra account named `acme` for each provider, using separate
homes. They choose `core` globally, `website` for Claude/acme and `platform` for
Codex/acme. These names are absent from the existing configuration; otherwise the
interview resolves the existing origin/conflict instead of appending duplicates.
The following is the complete proposed `setup.gitconfig`:

```gitconfig
[llmctx]
    claudeAccount = "acme=~/Agent Homes/Acme's claude"
    codexAccount = "acme=~/Agent Homes/Acme's codex"
    skillBundle = core
[llmctx "skillBundle.claude.acme"]
    value = website
[llmctx "skillBundle.codex.acme"]
    value = platform
```

Prepare values with the existing Git config writer in an isolated draft file;
these examples show quoting, not commands to run against live configuration:

```sh
git config --file "$draft" --add llmctx.claudeAccount "acme=$HOME/Agent Homes/Acme's claude"
git config --file "$draft" --add llmctx.codexAccount "acme=$HOME/Agent Homes/Acme's codex"
git config --file "$draft" llmctx.skillBundle core
git config --file "$draft" llmctx.skillBundle.claude.acme.value website
git config --file "$draft" llmctx.skillBundle.codex.acme.value platform
```

`$draft` is a private temporary file, never the live global configuration. The
illustrated quoted values are literal data; for arbitrary answers, pass argument
arrays or proper shell quoting, never interpolate them into a new shell program.
Use a temporary HOME and Git/XDG configuration for validation. Point the fixture's
global config at existing fixture includes plus the draft, and verify:

- `"$HARNESS" account list --provider claude --json`: `default` and `acme`,
  the latter resolving to the isolated HOME's `Agent Homes/Acme's claude`.
- The Codex equivalent resolves `acme` to its separate `Acme's codex` directory.
- The existing bundle resolver selects `website` for Claude/acme, `platform` for
  Codex/acme and `core` for the implicit default accounts. A one-shot `--bundle`
  can override a run without replacing those saved choices.
- Existing unrelated entries and include order match the initial fixture.
  Loading the same private files on a repeat run changes no bytes or entry count.

These checks establish configuration resolution, not authentication isolation.

## Proposed setup note

The companion `setup.md` records the following, without a transcript:

**Tools.** Use Claude Code and Codex. Provider sign-in and Codex hook trust are
manual steps after activation. Normal installation still covers both providers'
implicit default homes; this preference does not turn either default off.

**Accounts and bundles.** The adjacent Git fragment holds two extra accounts and
the saved bundle choices above. No tokens, identities or login files are copied.
`metered` was not selected. Later skill installation may prune managed skills
outside the saved selection; unmarked conflicts require separate resolution.

**Routing.** The adopter has no existing workstation-owned route and proposes a
parent `.envrc` above the invented project tree, containing:

```sh
export CLAUDE_CONFIG_DIR="$HOME/Agent Homes/Acme's claude"
export CODEX_HOME="$HOME/Agent Homes/Acme's codex"
```

The interview stores this snippet only in the private note. A child project's
existing `.envrc` needs `source_up_if_exists` first for inheritance. Review existing
routing before any later change. If workstation tooling already owns routing,
record its owner and example instead of this competing snippet. Work contexts,
Git identity, credentials and cloud access belong to that tooling.

**Repository profile.** Propose `client` for an invented application repository.
That profile defaults branch protection to `deny` unless an explicit policy wins;
`personal` defaults to `remind`. Later adoption uses `"$HARNESS" repo diff
"$repo"` and `"$HARNESS" explain profile "$repo"` before deciding whether to set
`llmctx.profile` locally or propose committed `.llmctx.json`. This interview changes
neither. Inspect all resolved policies, not just the profile name.

**Activation remains pending.** Confirm the chosen runtime supports these keys.
Review the effective includes and their origins; if the fragment is already
included, do not add it again. Preserve the existing order and owner conventions.
For this invented consumer only, the later, separately authorized include command
would be:

```sh
fragment="$HOME/private-config/agent-harness/setup.gitconfig"
git config --global --add include.path "$fragment"
```

That path is illustrative; use the approved fragment's actual absolute path.
Do not run both `account add` and the equivalent fragment registration: that
would duplicate the account. After deliberate activation, use the account list
commands to verify resolution. Installation and `"$HARNESS" doctor --json`,
provider logins, per-account Codex `/hooks` trust and live `/status` checks are
separate, explicitly chosen operations. Doctor can create provider runtime state
while querying trust; it is not this interview's isolated validation command.
No command here authorizes hook adoption, publication or a release.

**Retention and result.** Only the two approved private files were prepared.
The adopter keeps them until deletion. Live settings, provider homes, routing,
project policy and hooks were not changed. Authentication isolation, live
installation and hook trust remain unverified. Temporary draft fixtures are
removed after checks; the client retains its conversation under its own policy.
