# Operations

Detailed installation and configuration reference. Commands and source paths
are relative to the agent-harness checkout unless a target repository is named.
For a first installation, start with the [adoption guide](adoption.md).

## Install and verify

Run `./install.sh` from a checked-out release, then `bin/agent-harness doctor`. Installation owns the generated Claude/Codex adapters, the portable keys declared by `claude/settings.json`, the hook scripts it ships into each account's `hooks/` directory, the Codex hooks' entries in each Codex account's `hooks.json`, marked skill copies, and this repository's installed Git-hook components. Personal permission keys, other unmanaged settings, the owner's own Codex hooks, and unselected unmarked skill directories are preserved. Selected skill directories can be adopted after the installer's content check; see [skill ownership](#skills-and-provenance).

This checkout's own Git hooks are the branch backstop, `pre-commit.local` (skill lint, vendor check, adapter drift check and the `pre-commit` hooks, on every commit) and `pre-push`, which runs the full test suite once per push from the worktree that has the branch checked out (#500). `doctor` checks each one as `self-git-hook`, `self-local-checks` and `self-push-checks`. The suite takes about ten minutes, longer than GitHub keeps an idle SSH connection open, so install also sets this checkout's `core.sshCommand` to `ssh -o ServerAliveInterval=30`. It leaves an SSH command you have already set alone and says what to add to it (#517).

`doctor --json` is the stable machine-readable health interface. `doctor --quiet` emits nothing and communicates health only through its exit code.

Installation covers every registered Claude account, not only `~/.claude`. Register one with `bin/agent-harness account add <name> <dir>` before installing; `~/.claude` is always covered as `default`. In `doctor --json`, the default account keeps the `claude-skills` check id and each additional account appears as `claude-skills[<name>]`, so existing consumers are unaffected and a lagging second account cannot hide behind an aggregate result.

The `claude-model` check, named per account the same way, reports what each account's `settings.json` declares, and names that file: `model`, `effortLevel`, any `availableModels`/`maxEffortLevel` ceiling, and the default subagent model, read from the file's own `env.CLAUDE_CODE_SUBAGENT_MODEL` and never from the shell that runs `doctor`, and `env.CLAUDE_CODE_SUBAGENT_MODEL_FORCE` and `env.CLAUDE_CODE_SUBAGENT_EFFORT` the same way. Set to `1`, the force variable made that default replace `prose-reviewer`'s pinned `sonnet` and the merge-gating `reviewer`'s `inherit`, measured on Claude Code 2.1.352 (#568). The subagent effort is reported as declared; whether it reaches a subagent could not be observed. It always passes: those keys are machine-local and this repository does not manage them, and a session it cannot observe is not a warning. A missing file, a key the file does not set (shown as `unset`), and a file that could not be read are each reported differently.

Each `claude-model` line ends `what a session runs is not verified`, except one for a file that could not be read, because `doctor` reads that one file and nothing else. The model and effort a session actually uses can still be changed by the environment it was launched with (`ANTHROPIC_MODEL` or `CLAUDE_CODE_SUBAGENT_MODEL` exported in the shell, for example), by a project's `.claude/settings.json` or `.claude/settings.local.json`, by a `--model` flag or an agent's own `model`, and by `/model` or an effort change inside the session. So `unset` means the file sets nothing, not that a session runs the default. To see what a session runs, ask it: `/status` names its model.

With more than one account, `claude-model-agreement` compares what the files declare, not where they are, so the same settings in two account directories agree. It lists the accounts when they differ; if any account's file could not be read it says so and compares nothing (#647).

With multiple accounts in scope, `claude-logins` fails when readable recorded logins share an `organizationUuid`, naming the organisation and the matching accounts. It reads `oauthAccount` in `~/.claude.json` for `default` and `<account-directory>/.claude.json` for other accounts. Missing or unreadable metadata is omitted; fewer than two recorded logins are reported as not compared. `--account` skips the comparison. This is the last recorded login, not live authentication: run the printed `claude auth status` command to inspect it, and `claude auth logout` / `claude auth login` behind the same prefix to correct it. The default account's command is `env -u CLAUDE_CONFIG_DIR claude auth status`: Claude keeps the default login under the entry it reads with the variable unset, and naming `~/.claude` explicitly reported logged out on macOS (#374). Each command goes through `env`, which runs the binary and never a shell function, so a shell-function wrapper that picks the account from the folder cannot reroute it.

The `claude-imports` check, named per account the same way, reads the `@import` lines out of each account's generated `CLAUDE.md` and fails on a target that is not on disk. Claude Code reports nothing for an unresolved import — the session runs without those rules — so without this the loss is invisible. It checks **direct** imports only, which the PASS line says in as many words; a target that imports further files is not followed. `build-adapters.sh --check` runs the same scan and reports it separately from drift, because an unresolvable target is the case where the installed file matches what would be generated and is still wrong. References an adapter links without importing — the Git workflow, the subagent models, session messages and materials flow rules, and the deliverable standards under `standards/` — are not imports and are outside this check; the build and `build-adapters.sh --check` refuse one that is missing, empty or unreadable.

## Daily commands

### Benchmark hook overhead

For an opt-in local measurement of managed hook process overhead, run:

```sh
python3 bin/benchmark-hooks.py --samples 25 --output /tmp/hook-benchmark.json
```

The benchmark feeds the same synthetic `Bash` / `git status --short` payload to
each hook in a subprocess; the command is only parsed by the hooks and is never
run. It invokes the resolved Bash executable explicitly and records its path
and version. Results include per-invocation elapsed time, median and mean, the
baseline revision, platform, sample count and whether the source tree was
dirty (`null` when Git status is unavailable). It resolves relative PATH entries
before changing directories and verifies jq before collecting samples. Each
subprocess, including setup and metadata commands, has a ten-second timeout;
a timeout fails the run. Any hook stderr also fails this quiet workload, even
when the hook exits successfully; verify hook dependencies on PATH before retrying.
This measures process and
hook work only; it does not include model or token latency. Results are local
measurements, not timing thresholds or a claim about end-to-end session speed.
The benchmark is independent of the parser work in [#484](https://github.com/jamesernet/agent-harness/issues/484), which remains owned by its existing contributors.

### Command reference

```sh
bin/agent-harness version [--json]
bin/agent-harness install [--account <name>]
bin/agent-harness doctor [--json|--quiet] [--account <name>]
bin/agent-harness repo diff [repo] [--json]
bin/agent-harness env check [repo]
bin/agent-harness env explain [repo]
bin/agent-harness env session [directory]
bin/agent-harness explain <profile|branchPolicy|irreversiblePolicy|outwardPolicy|mergePolicy|protectedBranches> [repo]
bin/agent-harness account list [--provider claude|codex] [--json]
bin/agent-harness account add [--provider claude|codex] <name> <dir>
bin/agent-harness account remove [--provider claude|codex] <name>
bin/agent-harness skills install [--dev] [--bundle <name>[,<name>...]] [--account <name>]
bin/agent-harness agents install [--dev] [--provider claude|codex] [--account <name>]
bin/agent-harness context apply <work-context.toml> [--binding <binding.toml>] [--check]
bin/agent-harness runner render <claude|codex|grok|gemini>
bin/agent-harness runner describe <claude|codex|grok|gemini>
bin/agent-harness runner hooks gemini
bin/agent-harness runner local-config <ollama|lmstudio>
bin/agent-harness runner discover grok --repo <disposable-repo> --expect <relative-path> [--executable <path>] [--timeout <seconds>]
bin/agent-harness queue overlap
bin/agent-harness vendor check
bin/agent-harness publish sync [--check] [--consumer <name> [--root <path>]] [--ref <git-ref>]
bin/agent-harness msg <session> <type> [args] [--from <name>]
bin/agent-harness msg --print-from
bin/agent-harness delegate <claude|codex> <worktree> <brief-file> --model <model> [--budget <usd>] [--timeout <seconds>] [--local <ollama|lmstudio>]
bin/agent-harness models check <model> [--session <model>] [--repo <dir>]
bin/agent-harness models list
bin/agent-harness session-title <name>
```

Use `doctor` for the managed installation and registered provider accounts: adapters, settings, skills, routing checks and this checkout's own hooks. Its JSON declares `scope: "installation-and-accounts"` and `estateChecked: false`; a healthy result does not certify the repository estate. It judges the checkout it runs from, names it as `checkout` beside `installedRuntime` (the tree the accounts import their rules from), and says so in its result line when the two differ: from a worktree, run the installed runtime's `bin/llmctx doctor` for the machine's health (`bin/llmctx`, because that runtime may predate the rename to `agent-harness`). Use `repo diff` for one project, or WorkStation's `scripts/agent-harness-audit.sh` to aggregate discovered repositories and scan-coverage gaps. These checks change nothing they check and return non-zero when required attention is found. One side effect: to ask Codex whether its hook is trusted, `doctor` starts `codex app-server` in each Codex account, and Codex creates its own state there (an installation id, its databases) if it is not there yet, as opening Codex would. JSON output is intended for workstation automation.

Projects can declare hook ownership as `managed` (default), `repo-owned`, or
`unmanaged` in `.llmctx.json`. The installer respects that choice, and the audit
keeps an explicit decline distinct from a stale managed installation. See
[repository policy](repository-policy.md#declining-managed-hooks) for the
ownership checks and their enforcement limits.

The [runner reference](runner-adapters.md) explains rendered integration output,
local inference and role qualification. `runner render`, `runner describe` and
`runner local-config` print instructions or configuration without starting a
model or installing a runner.

### Skill bundles

`skills install` uses managed copies by default. `--dev` is an explicit development mode that links directly to this checkout so skill edits take effect immediately.

`--bundle` selects a named group for the selected Claude and Codex accounts from
[`skills/bundles.conf`](../skills/bundles.conf): `core`, `website`, `webapp`,
`platform`, `fintech`, or several comma-separated. With no selection configured,
installs use `default`: `repo-knowledge`, `diagnose-bugs` and `tdd`. `all` selects
the non-metered set and must stand alone. To opt into procedures that can bill a
third-party API, combine a named bundle with `metered`, such as `webapp,metered`.

`--bundle` overrides configuration for that invocation; it does not save the
selection. To make a choice persist across installation and diagnostics, set
Git configuration first:

```sh
git config --global llmctx.skillBundle core
bin/agent-harness skills install
bin/agent-harness doctor
```

Project-local skill directories are additive: they cannot hide a globally
installed skill. Selecting a smaller managed bundle reduces the harness's
global set; other skill sources remain independent. `doctor` reports the
configured selection for each account and flags managed skills outside it.
After a one-shot override, diagnostics resolve saved keys or the implicit default.

Selection applies to Claude and Codex accounts. Precedence is `--bundle`, `llmctx.skillBundle.<provider>.<account>.value`, legacy `llmctx.skillBundle.<account>` (Claude only), global `llmctx.skillBundle`, then `default`. The fixed `.value` key lets numeric account names work with Git configuration. Provider-qualified keys use `claude` or `codex`, so the same account name can select different bundles for each runner. The legacy key remains a Claude alias; it never affects Codex. Registered Codex accounts use their own qualified key, the global selection, or `default`.

Invalid bundle names, explicit empty selections and failed configuration reads
stop skill installation before copies or pruning. Installation and diagnostics
use the same resolver.

## Provider accounts

Claude Code keys its credential store by `CLAUDE_CONFIG_DIR`, so a second config directory is a second, fully independent login rather than a swapped token — which is how one machine works across two organizations while connectors and Remote Control keep working in both.

Register each extra directory once; `install` and `doctor` then cover all of them:

```sh
bin/agent-harness account add acme ~/.claude-acme
bin/agent-harness install
bin/agent-harness doctor
```

Codex accounts use the same registry shape with an explicit provider:

```sh
bin/agent-harness account add --provider codex acme ~/.codex-acme
```

This makes installation and drift checks cover that account without copying its
credentials or authenticated session. `CODEX_HOME` selects the account at
launch; authentication isolation must still be proven with independent real
logins on the adopting machine before relying on it as a security boundary.

`~/.claude` and `~/.codex` are always installed into as `default` for their provider and cannot be unregistered. Registration is purely additive, because a list that could omit the primary would reintroduce exactly the failure this exists to prevent: an install that skips an account and still reports success. `--account <name>` remains a Claude-only narrowing flag for compatibility; a normal run checks every registered account.

Each account gets its own `hooks/`, so no account depends on another's directory surviving. An account created by copying another arrives holding the original's hook paths; `install` re-points them rather than leaving both wired.

That directory is **installed into and never pruned**, on purpose: a hook you wrote by hand must survive a reinstall, and the settings merge keeps a `PreToolUse` entry naming a script this repository does not ship. The one file an install removes is one it can prove it wrote: the shim v0.10.0 left for one release at each old hook name in `bin/claude-hooks/retired.conf`, which carries a marker. A hook left behind can stay registered and run on every `Edit`, `Write` and `Bash` call beside its managed successor, so `doctor` reports an unmanaged hook per account — any filename, since a registered hook called `foo` with no extension is the same problem as one called `foo.sh` — and it reads the account's settings from the other side too, so a registration pointing into that directory is caught even when the file is missing. It says which state each is in, because a second enforcer, clutter, and a registration whose file is gone need different answers. It deletes nothing. Keep one deliberately, for every account or for one:

```sh
git config --global --add llmctx.accountHook my-own-guard.sh
git config --global --add llmctx.accountHook.acme client-only-guard.sh
```

`account remove` unregisters a directory. It never deletes one — dropping a credential store as a side effect of a config change is not a trade this tool makes for you.

**An account is not a repository profile or a work context.** A *repository profile* (`personal` / `client`) describes repository policy. A *work context* describes a work identity and security boundary. An *account* describes which provider login a session runs on. Different axes, deliberately different words.

**Routing a repository to an account** is direnv's job, not this tool's, since it is the shell that has to carry `CLAUDE_CONFIG_DIR` into `claude`. Put the `.envrc` one level ABOVE the repositories so it covers all of them:

```sh
# ~/repos/github.com/<org>/.envrc
export CLAUDE_CONFIG_DIR="$HOME/.claude-acme"
```

A repository with its own `.envrc` needs `source_up_if_exists` as its first line, or it shadows the parent entirely — silently, with no error — and the routing does not apply there. Confirm with `/status` in a live session; it names the account and org.

**The gate behind that routing** is `<account>/hooks/account-gate.sh`, installed into every account like the branch gate. Declare which tree belongs to which account, once, in global git config:

```sh
git config --global --add llmctx.accountRoute acme=~/repos/github.com/acme
```

A read or a write under a routed path from any other account is refused at the first tool call, with the fix in the message. It judges Edit, Write, NotebookEdit and MultiEdit by the file they name; Read by its file, and Grep and Glob by their `path`, or the session's directory without one; a Glob pattern that carries a directory of its own, absolute or climbing out with `..`, by that directory, and it asks when a pattern can leave that directory after a glob character, as `*/../x/**` or `{../x,y}/**` can; and Bash by the directory a statement-initial `cd` or a `git -C` lands in, else the session's directory. So these reads still pass: a Bash read by absolute path from outside the routed tree, such as `cat <routed>/file` from a personal directory; a Grep or Glob whose search starts in an unrouted directory above a routed tree, such as a Grep with no path from `~/repos`, or a Glob whose first wildcard comes before the routed directory, such as `~/repos/*/app/**`, since the gate judges where a search starts and not every directory it descends into; and any tool the gate does not match, such as WebFetch and MCP tools. A call is judged by the path it names and then, where that differs, by the place it reaches: through a symlink in the last component, or a `..` after a directory that does not exist. Routes-only and symmetric: an unrouted path is nobody's business, so the client account can still edit a personal repo. It fails fast rather than early — quota is consumed by model calls and a `PreToolUse` hook runs after the first one. `<account>/hooks/account-notice.sh` is the early word from the other side: it runs at session start, before the first prompt, reads the same routes through the same library, and when the session's directory is routed to another account it tells the person and the agent at once, with the same fix. A `SessionStart` hook cannot refuse anything, so the gate is still what refuses; neither is a billing boundary, since the session was already opened on the wrong login. Suspend both deliberately with `touch <account>/.allow-cross-account`. `agent-harness doctor` reports the routes, refuses one that names an unregistered account, and names every repository `.envrc` under a routed tree that never runs `source_up_if_exists`, because that file shadows the routing silently.

The AWS half uses the machine-local `llmctx.contextProfile` binding described
under Environments. `<account>/hooks/environment-notice.sh` compares `AWS_PROFILE` and
`AWS_DEFAULT_PROFILE` with the work context's declared read-only AWS profile, and
notices ambient credentials or alternate configuration sources that can override
it. In any directory, bound or not, it also names variables whose names look
like a production credential (`LIVE`, `PROD` or `PRODUCTION` as a whole part,
such as `STRIPE_LIVE_KEY`). Only variable names are reported. A work context
with no AWS role accepts an
unset AWS profile or `workstation`'s explicit unbound sentinel. An invalid bound
work-context file also produces a notice; an unbound directory cannot be judged.

`agent-harness env session [directory]` runs the same checks from Codex or a shell and
returns nonzero on an AWS finding; a production-shaped name is printed without
changing the status. Claude's SessionStart notice reaches both person
and agent but cannot block execution. These checks never call AWS, resolve a
secret or change the environment. They do not verify IAM permissions or replace
`workstation`'s credential isolation.

Both also name, in one line, a guard that Git config has lowered: `branchPolicy`
or `irreversiblePolicy` set below what the committed `.llmctx.json` and the
profile default give, such as `branchPolicy is off, down from deny (git-local)`.
That is a notice only; it does not change `env session`'s exit status, and
`agent-harness repo diff` reports the same as `LOWERED`. A value that matches or
raises the baseline is not named.

## Data flow

| Source | Installed as |
|---|---|
| `rules/` | `<claude-account>/CLAUDE.md` and `<codex-account>/AGENTS.md` |
| `standards/` | a link by path in both adapters; read on demand, nothing copied |
| `claude/settings.json` | `<claude-account>/settings.json` (portable keys merged) |
| `bin/claude-hooks/` | `<claude-account>/hooks/` |
| `bin/codex-hooks/` and shared hook helpers | `<codex-account>/hooks/` and command-gate/startup-notice entries in `<codex-account>/hooks.json` |
| `skills/` and `vendor/` | `<claude-account>/skills/` and `<codex-account>/skills/` |
| `agents/` | `<claude-account>/agents/` and TOML rendered into `<codex-account>/agents/` |
| `brand/` | existing publication repositories, only when published explicitly |

The Codex startup notice reuses `bin/claude-hooks/environment-notice.sh` and
shared libraries under `bin/lib/`. Its `SessionStart` registration is separate
from the command gate's `PreToolUse` registration; each requires native trust.

The default accounts and every registered account are covered by a normal install.

`AGENTS.md` is the canonical project instruction file. A project's `CLAUDE.md` should import it with `@AGENTS.md`, avoiding two drifting project rule sets.

Generated global adapters and portable managed settings are never edited as their source. Change files here, rebuild with `agent-harness install`, and verify with `agent-harness doctor`. Settings that identify private tools or grant personal permissions belong in a private machine configuration; the merge preserves keys this repository does not declare.

The essential branch/worktree rules remain always loaded. Detailed Git
procedures live in [rules/git-workflow.md](../rules/git-workflow.md); each adapter
names its path in the same source/release tree and requires reading it before
Git state changes or cleanup. The reference is not imported or concatenated
into every session. Adapter installation and drift checks refuse a missing,
empty, or unreadable reference. It is source content, with no additional file
installed over a user-owned destination.

Deliverable standards under [standards/](../standards/README.md) reach an agent
the same way. Each adapter names the file by path and says when to read it:
the visualization standard before producing a chart or a diagram, the findings
and evidence standard before recording a finding or a severity, the written
deliverables standard before writing a report or a proposal, accessibility
before building output a person uses or reads, and the security standard before
changing code, configuration, CI or dependencies that cross a trust boundary or
handle secrets or personal data, or before making a page or message that asks a
person to consent, pay or cancel, or that speaks for an organization.
Findings and written deliverables also name the sections needed for the task and
keep background reading separate.
The adapter then tells the agent to read the project's own differences in
`docs/standards/`, if there are any. Nothing is imported or concatenated, and installation and drift checks
refuse a missing, empty, or unreadable standard.

Three other rules are linked for reading at their named triggers:

- [Subagent models](../rules/subagent-models.md): read before delegating work.
  It owns model selection and approval requirements, including merge reviewers.
- [Session messages](../rules/session-messages.md): read before sending or
  answering a message, or when unsure what `<session>` to sign with. The shared
  handoff rule keeps the doorbell/record distinction and the `Agent:` signature.
- [Materials flow](../rules/materials-flow.md): read when the project's own docs
  adopt the pattern or the owner asks. The project's docs come first, and
  nothing is set up without the owner's request.

Installation and drift checks refuse a missing, empty or unreadable reference.

Each adapter also names the agent-harness command by absolute path. Rules and
skills are read in every repository, where `bin/agent-harness` does not
resolve, so they say to run a subcommand "with the agent-harness command named
in your tool adapter". Installation and drift checks refuse a command that is
missing or not executable.

Those `@import` lines are paths, not content, and Claude Code says nothing when one does not resolve — the session simply runs without those rules. `agent-harness doctor` checks that every direct import exists and names the one that does not.

## Environments

A project declares what it needs to run and deploy, by name, in the same
`.llmctx.json` it already commits:

```json
"environment": {
  "target": "cloudflare-pages",
  "cloud": { "awsProfile": "acme-readonly", "awsRegion": "us-west-2" },
  "secrets": ["CLOUDFLARE_API_TOKEN"]
}
```

`targets/<name>.conf` describes a *kind* of destination; adding one is adding a
file. The declaration names identifiers and environment variable NAMES and
nothing else, and the validator enforces that on **every** field rather than on
`secrets` alone: cloud keys and values must be plain identifiers, tools and MCP
servers plain names, and any string anywhere in the block that carries a scheme
(`://`), an `@` or a known credential shape is rejected. A vault path or an SSO start URL
here would be a client identity map in a repository that client can read.

```sh
bin/agent-harness env check [repo]      does what this repo declares resolve here?
bin/agent-harness env explain [repo]    the declaration, and what is still manual
```

`check` is read-only: no network, no credentials, and it never sources
`.envrc`, because sourcing would run arbitrary repository code during a check.
It verifies resolution, not validity — whether an AWS profile still has working
credentials only using it can tell you, and finding that out is a deploy.

A declared secret counts as bound when the gitignored `.envrc.local` assigns
it. A machine that binds names somewhere else can say so through one command,
set in global Git config only, so a repository cannot choose what runs:

```sh
git config --global llmctx.secretBoundCommand /absolute/path/to/secret-bound
```

Outside CI, for each name `.envrc.local` does not bind, `check` runs
`<command> <repository root> <NAME>`. `<repository root>` is the directory the
check ran on, as a logical path that may pass through a symlink, so a command
that keys on paths should resolve it first. Exit 0 reports OK, bound by the
machine layer; exit 1 reports MISSING; any other exit, including a command that
is not found, reports MISSING and says the command failed. Its stdin is
`/dev/null` and its output discarded, so a value can never reach the report.
The command must not read values or use the network. A repository-local setting
of the key is ignored, and with no command configured nothing changes. The
value must be an absolute path (`~/` is expanded): a relative path or a bare
name would resolve against the cwd or `PATH`, where the checked repository can
place its own file, so either reports every name MISSING without running
anything, as does a global config git cannot read. A conditional include can
supply the key per work context: `includeIf` conditions are evaluated against
the checked directory, and `gitdir:` is the condition to use.

AWS and MCP declarations also need a private work-context file, bound on the
machine rather than committed to the project:

```sh
git config --local llmctx.contextProfile /absolute/path/to/private-context.toml
```

A conditional Git include can supply the same key for a whole work context. The
checker reads TOML with Python 3.11+ and never sources it. Canonical work
contexts use `[cloud] aws_profile` for the read-only ambient AWS profile,
`aws_write_profile` for human step-up, and `[ai] allow_code_egress` /
`agents_allowed`. Legacy `[aws] default_profile` / `write_profile` remain
supported. Contradictory fields, a missing work-context file, a non-ambient
repository AWS profile, or MCP entries under a no-egress/no-agent work context
produce findings. A missing work-context file is also a finding in CI; only
machine-specific AWS configuration and secret bindings are exempt.

These are checks against the owner's declaration. They do not prove IAM
permissions, remove ambient credentials, constrain MCP execution, or authorize
a deployment. Machine isolation and work-context binding remain
`workstation`'s job.

Where a value comes from is layered, lowest to highest: the target file, the
repository's declaration, then the machine's binding in `workstation`. Claude
account routing is orthogonal and the environment layer never sets it.

There is no writer here, deliberately, for the same reason there is no
repository-init command: `project-scaffold` writes, this reports.

## Repository policy

Projects may commit `.llmctx.json`:

```json
{
  "schemaVersion": 1,
  "profile": "client",
  "protectedBranches": ["main", "stage"]
}
```

Resolution order is repository-local Git config, committed policy, global Git config, then built-in defaults. A `client` repository profile defaults to `deny`; `personal` defaults to `remind`. Local overrides stay local:

```sh
git config llmctx.branchPolicy off
bin/agent-harness explain branchPolicy
```

### Other tenants on the same ladder

`mergePolicy` (`hold` by default, or `review-and-merge`, `queue`) says what a
session may do with a pull request it has finished. It is read by skills rather
than hooks — it governs what a session chooses, not what it is stopped from
doing — and it does not change the rule that nothing pushes or opens a pull
request without being asked.

```sh
bin/agent-harness explain mergePolicy
git config llmctx.mergePolicy review-and-merge
```

`irreversiblePolicy` takes the same four values through the same four tiers, and
judges the **action** rather than the branch it happens on: force push, hard
reset, history rewrite, force branch deletion, remote branch deletion, and a
recursive delete whose target resolves outside the repository. The hook is
`<account>/hooks/irreversible-gate.sh`.

```sh
bin/agent-harness explain irreversiblePolicy
git config llmctx.irreversiblePolicy deny
```

The default is `ask`
**everywhere** rather than derived from the repository profile, because branch
strictness genuinely is a dial a client engagement turns up, while "stop and
confirm before destroying something" is the same answer in every repository —
and a default derived from the repository profile would have made the personal
case `remind`, which for a destructive command means warning once and allowing
every one after it. For the same reason `remind` is treated as `ask` here.

An invalid effective value also makes covered actions ask, naming the bad value
and its source, while independently valid branch protection stays active.
[Repository policy](repository-policy.md#schema) describes the precedence
and diagnostic behavior.

What it does not check matters as much. Database drops and migrations against a
non-local environment are named in the guidelines and are not recognisable from
a command string without guessing which connection string points where.
`git rebase` and `commit --amend` are the ordinary way to tidy a branch before
review. A guard that is wrong on ordinary work gets switched off, and then it
protects nothing.

Codex gets a command hook, `<codex-account>/hooks/codex-gate.sh`, registered in
that account's `hooks.json` beside any hooks of your own. This harness hook cannot
request approval: a hook's "ask" is not supported. Native Codex sandbox and
approval prompts still apply; `approval_policy = "never"` refuses prompts.
The hook therefore refuses where the Claude Code gate would ask. It runs the irreversible gate on the command, under
the same `irreversiblePolicy`, and it also refuses a `git push` to a protected
branch, which no policy or grant lets through. It does not judge outward
writes; that was decided in
[#239](https://github.com/jamesernet/agent-harness/issues/239). Codex runs a
hook only once you have trusted it in `/hooks`, and asks again when its
`hooks.json` entry changes. `bin/agent-harness doctor` reports whether it is
trusted.

Codex also receives the shared `environment-notice.sh` on `SessionStart`, with
the same context and credential-name checks as Claude Code. It must be trusted
separately, cannot enforce isolation and does not replace explicit `env session`
when a startup hook is unavailable. Doctor queries both hooks in one native
hook-list request per account and reports their trust independently.

`outwardPolicy` is the third key a hook reads, with the same values, the same
tiers and the same `ask` default. It governs what leaves the machine: `git
push`, `gh pr create|comment|edit|review|ready|close|merge|reopen|lock|unlock|update-branch|revert`,
`gh issue create|comment|edit|close|reopen|lock|unlock|pin|unpin|delete|transfer|develop`, and a `gh api` call that writes.
Other `gh` writes, such as `gh release create` and `gh repo delete`, are not
judged. The outward gate applies the policy only where no grant covers the
action. A grant is the owner's yes for one branch, held in that branch's local
git config:

```sh
git config --add branch.<branch>.llmctxGrant push
bin/agent-harness explain outwardPolicy
```

The values are `push`, `pr:new`, `pr:N`, `issue:N` and `merge:N`. Merging is
its own value, so approving a pull request never approves its merge. Writing a
grant asks under every policy but `off`, because that prompt is the approval,
and `git branch -d` removes the grants with the branch.

A merge grant does not cover merging past a merge hold. Before a `gh pr merge`
the gate reads the pull request's comments, and a hold that stands there makes
the merge ask whatever is granted, with each hold line, its `Agent:` line and
its comment's address in the prompt. Where the read fails or takes longer than
about five seconds, the merge asks and the prompt says the pull request was not
checked. Under `off` the gate makes no read. The hold rules are those of
[`review-merge-queue`](../skills/review-merge-queue/SKILL.md) step 1.

`agent-harness queue overlap` reports shared files among open PRs in the current
repository (or `GH_REPO`), using `gh` and `jq`. It makes one paginated listing
invocation and at most one paginated files invocation per PR. Output is sorted
by PR number and path; quoted paths escape whitespace and control characters.
Renames include both old and new paths. Declared same-repository direct and
transitive stacks are marked separately. Empty/disjoint queues are explicit;
failed, malformed or incomplete reads exit nonzero, including GitHub's 3,000-file
cap. The report identifies file intersections, not whether changes conflict.
Before a plan's parent closes, a fresh integration reviewer judges its complete
child set, including merged children, against the parent criteria. Its verdict
gates that closure and never replaces the per-PR merge checks. See the
[role and launch contract](../agents/integration-reviewer.md).


No grant counts on a protected branch. A protected branch is never deleted, so
a grant written there would never go, and every action the gate covers gets the
policy there whatever the branch holds: it asks under `ask` and is refused
under `deny`. The list is `protectedBranches`, the one the branch gate reads.

This gate fails the other way from the others: on a command it covers, what it
cannot read counts as no grant. The hook is `<account>/hooks/outward-gate.sh`,
and its header lists what it does not claim to catch.
[Repository policy](repository-policy.md) says what each value covers.

There is intentionally no repository-init command. `agent-harness repo diff` reports missing conventions and exact remediation without modifying an external repository. See [repository policy](repository-policy.md) for the schema, precedence, statuses, and adoption workflow.

## Skills and provenance

Owned skills live in `skills/`; third-party skills live in `vendor/`. The catalogue — what each skill focuses on, what it adds over asking the model cold, how to use one without installing the rest, and which ones lean on tools outside this repository — is [`skills/README.md`](../skills/README.md). Every installed copy contains `.llmctx-managed.json` with its source path, release or revision, and content hash. The installer updates or prunes marked copies and known development links. Selected unmanaged directories use the adoption comparison below.

A selected unmanaged real directory can be adopted after a separate filesystem
comparison with the source skill. Both trees must contain only real directories
and regular files, with identical entry names, types and POSIX permission bits,
and identical regular-file bytes. Hidden files and empty directories count.
Any symlink (including a broken one), special entry or entry named
`.llmctx-managed.json` anywhere in either tree prevents adoption, even when it
matches the source. On case-insensitive filesystems, names that resolve to that
marker pathname are also reserved. A difference or an incomplete comparison is
a conflict that leaves that destination unchanged. The persistent content-hash
format is unchanged; hash equality is not used for adoption. Copy mode does not
support regular-file names containing newlines and can fail before this
comparison. Development mode is not subject to that copy-hash limitation.

Copy mode replaces a matching directory with a marked managed copy; `--dev`
replaces it with a source link. Timestamps, ownership, ACLs, extended attributes
and hard-link identity are not compared or guaranteed to be preserved by that
replacement. An adopted skill is managed and can be updated or pruned later.
Unmarked directories outside the selection are left alone. A conflict does not
roll back changes to other selected skills.

`vendor.lock.json` records the full upstream commit, selected skills, and deterministic content digest. Vendor updates require an explicit tag or commit:

```sh
bin/update-vendor.sh <tag-or-commit>
bin/agent-harness vendor check
```

Floating `main`, `master`, and `HEAD` are rejected.

Managed subagent definitions live in `agents/`. Registered Claude accounts receive
canonical Markdown; registered Codex accounts receive native TOML for `reviewer`
and `scout`, rendered from the same instruction bodies. The ownership contract
uses a sidecar `.llmctx-managed.json` because an agent is one file rather than a
directory. Claude frontmatter supplies model, effort and turn defaults. A role
may pin a Codex model and effort with `codex-model:` and `codex-effort:`; one
that leaves either out takes Codex's configured subagent default for it, not
the parent's setting. `reviewer` and `scout` pin a model, and `reviewer` also
pins `high` effort (#386). Permissions come from
the parent; a read-only prompt does not create a separate sandbox. See [`agents/README.md`](../agents/README.md)
for the role set and provider differences.

A normal `agents install` covers both providers. `--provider codex --account <name>`
selects one Codex home; the existing `--account <name>` without a provider stays
Claude-only. Unmanaged role files are preserved as conflicts.

## Safe multi-agent work

Never build directly on `main` or `master`. A single session may use a feature branch in its checkout. Concurrent sessions should use one worktree per branch:

```sh
bin/worktree.sh new feature/example
bin/worktree.sh ls
bin/worktree.sh status          # what is in flight: dirty, unlanded, PR, merge proof
bin/worktree.sh reclaim         # finished worktrees and idle build folders, with sizes; --apply acts
bin/worktree.sh sweep           # origin's branches with an action and a reason; prints the delete line for each one a merged PR left behind
bin/worktree.sh rm feature/example
bin/worktree.sh session-name    # name for this branch's agent session; --unit pr309 <branch> for a review
bin/worktree.sh sessions        # this repo's live sessions: ticket, worktree, planning/active/parked/done
```

For a new branch with no explicit start point, `new` checks whether the current
branch is protected by the resolved repository policy and has a configured
upstream. If so, it fetches only that upstream branch and starts at its fetched
commit. The local protected branch does not move. When using the fetched commit,
the new feature branch does not automatically track that upstream. Unrelated
remote branches and tags are not fetched or pruned.

If the fetch fails, `new` prints one warning that the start point was not checked
against the remote and uses local `HEAD`. If local commits are absent from the
fetched upstream, including diverged histories, it keeps local `HEAD` and says
why. These `HEAD` fallbacks retain Git’s existing tracking preferences.
An explicit start point, an existing branch, a non-protected current branch
or a checkout without an upstream keeps the previous behavior and makes no
fetch. Pass a start point as the third argument when intentionally choosing a
base: `bin/worktree.sh new feature/example origin/main`.

With no start point from a current branch that is not protected, or from a
detached `HEAD`, `new` still starts at `HEAD`, and prints one line on stderr
naming that branch (or `detached HEAD`) and its commit, with the trunk to pass
instead: the first protected branch's upstream that resolves, else a
remote-tracking ref of a protected branch's name, else the first protected
branch's name. It prints nothing about the base when a start point is given,
the branch already exists, or `HEAD` has no commit yet.

`session-name` prints `<scope>-<unit>-<slug>` for a branch, lowercase, so a session can be named after the work it holds and found by it: `feature/305-grab-claims-first` gives `ah-305-grab-claims-first` where the scope is `ah`. Past 32 characters, words come off the end of the slug, but the scope, the unit and the slug's first word stay. The scope is the repository's local `git config llmctx.sessionCode`, else the main checkout's directory name with everything but letters and digits removed. `--unit` names a session that is not one ticket: a review (`--unit pr309 feature/305-grab-claims-first` gives `ah-pr309-grab-claims-first`), a batch (`b300`) or a wave (`--unit b300w2 backlog-wave` gives `ah-b300w2-backlog-wave`); the text need not be a branch. A session is named when it starts, with `claude -n "<name>"`, or `claude --bg -n "<name>"` when an orchestrator launches it, or afterwards by its owner with `/rename`, which takes effect in a terminal session but not in the VS Code extension (#319). In Codex, the owner names a thread with Codex's rename-thread command. `grab` puts the name in its claim comment and, under Claude Code, runs `agent-harness session-title <name>`; it asks the owner for the rename only where that refuses (#333).

A Claude Code session renames itself through `<account>/hooks/session-title.sh`, a `UserPromptSubmit` hook, because an agent cannot run `/rename`. `agent-harness session-title <name>` leaves a request for the session it runs in, keyed by `$CLAUDE_CODE_SESSION_ID` under `${XDG_STATE_HOME:-~/.local/state}/agent-harness/session-titles/`, and the hook answers the owner's next prompt with it as the session's title, the same as `/rename`. The request is used once, because a hook's title replaces the owner's: answered on every prompt, it would undo the owner's own `/rename`. With no request, a session with no name yet that works in a `feature/` or `fix/` worktree takes its branch's `session-name` on its first prompt, so `claude` started in a worktree needs no `-n`. A `SessionStart` hook cannot do either: its title is stored but never reaches `claude agents --json`, which `msg`, `sessions` and `claude attach` read (spike on #333). The command refuses outside a Claude Code session, and where the account's `settings.json` does not run the hook, so `grab` knows to ask instead. The hook fails open, and whether its title takes in the VS Code extension, where `/rename` does not, is unchecked.

A named session can be messaged by another Claude Code or Codex session on the machine:

```sh
bin/agent-harness msg ah-305-grab-claims-first ping
bin/agent-harness msg ah-305-grab-claims-first doorbell 316 33f3d2b
bin/agent-harness msg ah-7-queue hold 316 "release notes not written yet"
```

The set is fixed: `ping`, `status`, `doorbell`, `hold`, `release`, `handoff-offer`, `handoff-accept` and `handoff-decline`. Anything else is refused before a message is sent, and so is a malformed number, SHA or text (one line, at most 200 characters). A message is a doorbell, not the record. The verdict, merge hold or handoff it points at is a comment on the PR or ticket, which carries an `Agent: claude-code|codex <session>` line, because both agents usually post as one GitHub account. `review-merge-queue` tells a PR's author after each verdict, with `hold` after a `DO-NOT-MERGE` and `doorbell` otherwise. Neither it nor `grab` merges a PR under a `Merge hold:` comment or an open `DO-NOT-MERGE` without the owner's yes given after seeing it. The rules a receiver follows are in `rules/session-messages.md`.

`bin/agent-harness msg --print-from` prints the name a send would sign with when not given `--from`, and sends nothing. It is the `<session>` of an `Agent:` line. It is refused, printing nothing, in two cases, and both say what to sign with: the session's name if known, else `unnamed`. One is under Claude Code, with a Claude session id and `claude` on `PATH`, where `claude agents --json` fails or gives no list (exit 1): the listed name is then not known, whatever a send would go on to do. The other is where a send would be refused for want of a name, as on a protected branch with no session to look up (exit 2, with the send's reason). The listing is checked first. It prints the name the session has now: a `session-title` rename shows only once the owner's next prompt has applied it. It takes no session, type or `--from`, and is the print form only as the first word after `msg`.

Claude Code has no command that delivers into a running session, and `claude --bg --resume` would start a second copy of one. So a message to a Claude session, which `claude agents --json` lists, goes through a one-shot `claude -p` relay on haiku. `--tools` gives it only `ToolSearch` and `SendMessage`, so no other tool exists in it whatever the message says, and it has no MCP servers and a $0.25 cap. It runs under the account's own hooks and settings and takes a few seconds. It counts as delivered only when its `stream-json` output shows one `SendMessage` call, to that name, with that exact text, and that call's own result reports success; the relay model's account of it is not consulted. Message text may not contain `<<<` or `>>>`, which fence it in the relay's prompt. If `claude agents --json` fails, the message is not sent. A name Claude does not list goes to `codex queue --thread <name> --resume`. Codex finds a thread by name only while it is loaded on its local daemon, so when it refuses the name, the helper looks it up in Codex's newest `state_*.sqlite` (under `CODEX_HOME`, default `~/.codex`) and queues by the thread's id, which `--resume` loads; two threads with the name are refused. Only a thread a user can be messaged in counts: unarchived, and not one Codex started for a subagent or a guardian review, which it marks in `thread_source` (#394). Only Codex's refusal of the name is retried by id; any other failure is reported as it is, since a send that failed late may already have been delivered. Both agents' CLIs need the machine's sign-ins and sockets, so run the helper outside a sandbox: inside Codex's, neither CLI can see the other's sessions. The helper names the sandbox when Codex reports "Operation not permitted"; a Claude listing that fails there is reported only as a failed listing. A thread open in a Codex client with its own app-server, such as the VS Code extension, is not on the daemon, so it is reached only through the id. `--resume` then does not run it a second time: Codex refuses the resume because that client is already the thread's writer, and the message stays queued for the client, which delivers it (checked with the VS Code extension, 16 Dec 2026, #347). The receiver sees the relay's name as the sender, so the `from=` field in the message is the address to answer. It is `--from` where given, else the sending session's own name: under Claude Code the one `claude agents --json` lists for `$CLAUDE_CODE_SESSION_ID`, when it is a valid session name (letters, digits, `.`, `_` and `-`); under Codex, where there is no `$CLAUDE_CODE_SESSION_ID` (a child inherits its parent's, so a Claude session id is taken as Claude's), the thread's name in the newest `state_*.sqlite`, read by the id in `$CODEX_THREAD_ID`, which a Codex shell carries, when it is a valid session name that no other such thread has, else the id itself, which `codex queue --thread` takes, so a thread with no name can still be answered (#384); else the branch's `session-name`. On a protected branch, or with no branch, every session would share the branch's name, so there a sender that cannot look itself up is refused until it passes `--from` (#346). A Codex sender is never refused there, since its thread id is unique. A shell in the Codex VS Code extension carries it too: a thread opened there, with no stored name, printed its id, which the thread store holds with source `vscode` (checked 18 Dec 2026). Without the variable, the branch rules apply.

An orchestrator can hand one slice of a ticket to the other agent, in a worktree of its own:

```sh
bin/worktree.sh new feature/317-schema-check
bin/agent-harness delegate codex ../agent-harness-worktrees/feature-317-schema-check brief.md --model gpt-6.1-sol
```

`delegate` runs the child once and prints its report (a summary, the files changed, each check with its exit status, open questions) as JSON on stdout. It writes the child's changes as a patch to `<worktree>.patch`, and lists the files the patch changes on stderr. The patch leaves out files git ignores. It is built with every configured clean filter switched off, so a `.gitattributes` the child wrote cannot put a filter's output, such as a git-lfs pointer, in place of a file. A run that fails, or is refused once the worktree is known to be a linked worktree, removes any earlier patch at that path; a refusal before that (a missing or invalid argument, a delegated child, an unknown agent, a set `CODEX_EXEC_SERVER_URL` for a Codex child, a `--local` endpoint, a missing CLI or `jq`, or a path that is not a linked worktree) leaves it. It refuses, before any child runs, when:
- the session is itself a delegated child (`AGENT_HARNESS_DELEGATION_DEPTH` is set, even empty);
- no `--model` names the child's model, or the name could be read as an option (#379); the child gets it as `codex exec -m` or `claude --model`, never its account's default;
- the worktree is not a clean linked worktree on an unprotected branch (as the repository policy resolves `protectedBranches`), or is the caller's own checkout;
- the repository has submodules: a child could point a submodule's `.git` file at a directory it controls, and the next `git status` would run a filter planted there;
- the brief is empty;
- the child is Codex and `CODEX_EXEC_SERVER_URL` is set, even empty: a remote executor would run its commands outside the sandbox described below (#771);
- the child is Codex and the worktree is under `/tmp`, `/private/tmp` or `$TMPDIR`, compared after resolving links: the sandbox below excludes them, and on the #752 trial a worktree under `/private/tmp` gave a child that could write nothing and a run that exited 0 with an empty patch (#787). `$TMPDIR` is refused on the same reading, not measured. Make the worktree with `worktree.sh new`, which puts it beside the repository. `AGENT_HARNESS_DELEGATE_TMP_ROOTS`, a colon-separated list, replaces the two `/tmp` paths; it exists for the test, and setting it only skips the check;
- `--local` is given for a Claude child or names a provider other than `ollama` or `lmstudio`; or, with `--local`, `CODEX_OSS_BASE_URL` points anywhere but `localhost`, `127.0.0.1` or `[::1]`, or `CODEX_OSS_PORT` is not a port number;
- with `--local`, `models check` refuses the model: the work context turns code egress off and this machine does not declare the model local, or the file `llmctx.modelTiers` names cannot be read (#751);
- with `--local ollama`, the endpoint Codex will use returns no Ollama model list, or does not list the model under the name given, tag included: Ollama would download a missing model from its registry (#788).

It runs the child in one of two ways:
- **Codex:** `codex exec --sandbox workspace-write` with the network and web search off. It also runs without the account's `config.toml` (its MCP servers) or execpolicy rules, and with the features whose tools act outside the sandbox turned off: ChatGPT apps, plugins, browser and computer use, automations, memories and image generation. Its writable roots are the worktree and a private temporary directory; `/tmp` and `$TMPDIR` are excluded. A linked worktree's git metadata lives in the main `.git`, outside those roots.
- **Claude:** `claude -p --permission-mode acceptEdits` with Claude Code's Bash sandbox on, no unsandboxed retries and no fallback when the sandbox is unavailable, no MCP servers, and the account's own hooks. The sandbox and the edit tools are both denied the repository's `.git` and the worktree's `.git` pointer. `--budget` caps its spend (default 5 USD).

Each child runs in a process group of its own. After `--timeout` seconds (default 3600), the group is asked to stop, and it is killed 5 seconds later. The group is also killed when the child returns, and a watcher inside the group kills it if the helper itself is killed.

Measured on #317 with these exact flags, neither child could do any of the following:
- stage, commit, move a ref or change the git config;
- write the `.git` pointer, `/tmp`, `$HOME` or the parent's checkout;
- reach the network, call `gh`, or push.

The Codex child had no MCP or connector tools, and the Claude child had none either.

Afterwards the helper checks what the child left behind:
- it fails a child that changed the `.git` pointer or the git config, before running any git command there, because those could make git run the child's code;
- it fails a child that created a git repository of its own in the worktree, searching the filesystem rather than asking git;
- it fails a child that staged, committed or switched branch;
- it warns when other branches moved, or when the report's file list and the patch differ.

The caller reads the patch, applies it with `git apply --index` in a worktree of its own, and verifies, commits and publishes there (the `delegate-to-other-agent` skill). It runs nothing in the child's worktree, only removes it. Files git ignores, and anything else the child left there, never run with the caller's access, nor does a process that slipped out of the child's group.

**A local model.** `--local ollama` or `--local lmstudio` runs a Codex child on a model served on this machine (#752). It keeps every flag of a hosted Codex run, including `--ignore-user-config`, and adds Codex's `--oss --local-provider <provider>` and `model_provider`. No profile file is read, because `delegate` passes no `--profile` and ignores the user config. Codex picks the endpoint: its default port (11434 for Ollama, 1234 for LM Studio), `CODEX_OSS_PORT`, or `CODEX_OSS_BASE_URL`. `delegate` checks only those two variables, refuses `CODEX_EXEC_SERVER_URL` as for any Codex child, and runs the child without the `HTTP_PROXY`, `HTTPS_PROXY` and `ALL_PROXY` variables (either case), since a proxy could carry a loopback request elsewhere. It does not inspect system or managed Codex configuration, which could still set a provider. `--model` names a model installed on that server. On the #752 trial, recorded on #788, Ollama pulled a missing model from its registry when Codex asked for it (about 600 MB in 15 seconds) and the run went ahead. Only loopback was contacted, so no code or prompt left the machine, but the run depended on the network and used disk without notice. So with `--local ollama`, `delegate` first asks the same endpoint for its models (`GET /api/tags`, with no proxy). It refuses, before any child runs, when no model list comes back, when the answer is not Ollama's model list, or when the model is not listed. The name must be the one the server lists, tag included (`llama3.2:latest`, not `llama3.2`): Codex is not known to read a name without a tag as its latest, so it could still ask for a pull. Pull the model first with `ollama pull <model>`. LM Studio was not tried, so its handling of a missing model is unobserved and `delegate` does not check it. On the same trial, a server that was down failed the run at Codex's setup, and the child opened no network connection (sampled every 50 ms), so there was no fallback to a hosted provider. `delegate` does not retry a failed run. A local model is outside Claude and Codex, so `delegate` also runs `models check` on it ([Model tiers](#model-tiers)) and refuses what that refuses: where the work context turns code egress off, a model this machine does not declare local.

From inside Codex's sandbox, `claude` cannot reach its sign-in, so run `delegate` outside it.

`sessions` joins `claude agents --json`, `status --json` and each unit's ticket into one row per live session in this repository, taken by working directory or by a name that starts with the scope. Its state is derived, never stored in the name: `planning` (a name with no unit), `active` (its ticket open), `parked` (its ticket open, the session idle, and the latest claim-or-handoff comment one that starts `Handed off:`, as the handoff skill writes it), `done` (the ticket closed or the pull request merged), `unmatched` (a session here whose name does not follow the convention) or `unknown` (a lookup failed). A missing or failing `claude` or `gh`, or a failed worktree read, is reported as unknown, never as an empty list. `--json` gives close-out the same report. It reads only.

`status` is read-only and exists because finished work was invisible: it reports, per worktree and per branch with commits not yet on a protected branch, the dirty state, the commits, the upstream, the pull request for the branch and — when that PR has merged — whether this tip is what merged (`merged-exact`, `merged-ancestor`) or has moved past it (`diverged`). The line that matters is `STRANDED`: commits and no pull request. `--json` gives a skill the same report. It deletes nothing and suggests nothing.

`sweep` lists every branch on `origin` with an action and a reason, and deletes nothing: it has no `--apply`. For each branch it marks `DELETE` it prints one line, `git push --force-with-lease=<branch>:<sha> origin :<branch>`. Running a line is the owner's decision: the irreversible gate asks before it runs unless `irreversiblePolicy` is `off`, and a plain terminal does not ask. A branch is `DELETE` only when it is neither protected nor `origin`'s default branch, the repository policy resolved, the newest pull request with that head is merged and the remote tip equals its `headRefOid`, the branch it merged into is still on `origin`, no open pull request has it as its head or its base, no local branch of that name exists in this repository, and one `gh pr list` answered in full. A pull request closed unmerged, a tip that moved after the merge, a merge into a branch no longer on `origin`, a policy that does not resolve, a failed, missing or truncated `gh` listing, and a name that would need shell quoting are each `KEEP` with the reason, and no line. The lease is the tip the checks saw, so a push that lands before the line runs makes the delete fail instead of removing it. There is no waiting period: a local branch for the same pull request on another machine loses the remote ref `git branch -d` needs, and then needs `-D` ([`rules/git-workflow.md`](../rules/git-workflow.md) says why the local branch goes first). Deleting a remote branch still needs the owner's explicit request.

`reclaim` acts on that proof and nothing weaker. It lists for removal each worktree whose tip `status` proves merged, that has been idle (14 days by default, `--idle-days N`) and that holds no other worktree or repository, and for idle worktrees that stay it lists ignored `node_modules`, `.next`, `.open-next`, `.turbo` and `.venv` folders to delete, unless one holds a git repository. Each row has its size, and a removal names any other ignored file it would take with the worktree, such as a `.env.local`. It changes nothing without `--apply`. It skips a worktree with any uncommitted or untracked file, or one a process has its working directory in, and says why; it sees only this user's processes, and when it cannot read them it skips everything. The idle period covers an agent thread between turns, such as a Codex task, which has no process to see. After a removal, the folder the worktree sat in is removed if it is now empty, unless it is `<repo>-worktrees`; otherwise the row says what is left. A locked worktree is unlocked to be removed. It never uses `--force` or `-D`: a branch `git branch -d` refuses is kept and reported. `--registered` runs it in every `llmctx.repo` entry that is an absolute path to the top of a work tree.

Briefs and handoffs live on the issue tracker, which is the source of truth: the brief is the issue, and a mid-flight handoff is a comment on it. A repository that wants a committed mirror keeps `docs/briefs/README.md`, which is what the policy checker expects by default; one that does not declares `"briefs": "tracker"` in `.llmctx.json`, as this repository does. Commits should be logically scoped, with a one-line subject that follows the repository's observed convention (see `rules/behavioral-guidelines.md`), and omit `Co-authored-by` trailers. Nothing pushes or opens a PR without an explicit request.

Once a local branch is proven merged into `main` or `stage`, an agent may remove its clean worktree and delete the merged local branch with the safe Git checks documented in the global guidelines. It never force-deletes or removes a remote branch as part of that cleanup.

## Publishing

Local installation never touches website repositories. Publication is explicit:

```sh
bin/agent-harness publish sync
bin/agent-harness publish sync --check
```

Normal sync skips consumer repositories that are not cloned and never creates repository roots. Check mode treats missing repositories and marker-block drift as failures. Content intended to remain private does not belong in `rules/`, `brand/`, or anything else that is published.

Publication has no built-in destinations. Supply repeated entries in global Git
configuration, directly or through a private included file:

```sh
git config --global --add llmctx.publish 'rules/communication-style.md|~/sites/docs.example|lib/communication.md'
```

Each entry is `source|consumer-root|target`. Source and target paths are relative
to the harness and consumer roots; the consumer root is absolute or starts with
`~/`. Paths may contain spaces, but no pipe, newline or carriage return. Relative
paths cannot contain empty, `.` or `..` components. Sources must be tracked
regular files. Paths below either root cannot traverse symlinks or Git metadata.
The complete map is validated before consumer writes; conflicting selected
destinations are rejected, including ancestor/descendant targets and conflicts
introduced by `--root`. Collision comparisons ignore ASCII case on every
platform; a portable map cannot depend on case-distinct names. Existing targets
must be regular files. Invalid
configuration exits 2. Repository-local Git configuration supplies no entries.

With no entries, sync and check report that nothing is configured, exit 0 and
publish nothing. Register existing destinations privately before adopting this
change; no old site list is imported automatically.

By default a sync writes every configured consumer from this working tree.
`--consumer <name>` limits it to one consumer, named by its root directory
(`docs.example` in this example). `--root <path>` points that consumer at another checkout, such as a worktree, and needs `--consumer`. `--ref <git-ref>` reads the sources from a commit or tag of this repository. The flags combine with each other and with `--check`. To update a site worktree from a release:

```sh
bin/agent-harness publish sync --consumer docs.example \
  --root ~/sites/docs-worktree --ref v0.18.0
```

## Work contexts

`templates/work-context.example.toml` documents the policy view this harness
reads. A workstation may generate that view or bind an existing private file
with `llmctx.contextProfile`; without a workstation, write the file by hand.
The workstation or personal configuration owns the full work-context schema,
including identities, paths and provider bindings.

**Environment checks** read one file named by `llmctx.contextProfile` through
`bin/lib/context-policy.sh`. They use `[context] id`, `[cloud] aws_profile` /
`aws_write_profile`, and `[ai] agents_allowed` / `allow_code_egress`. The legacy
`[aws] default_profile` / `write_profile` keys remain accepted; conflicting
values are an error. The checker does not combine a definition and a binding.
See [Environments](#environments) for what the checks establish and their limits.

**Applying model limits.** `bin/agent-harness context apply <work-context.toml>
[--check]` reads `[providers.claude] account`, `models`, `max_effort` and `policy`.
It renders model limits into the registered Claude account's `settings.json` as
`availableModels`, `enforceAvailableModels` and `maxEffortLevel`, preserving
other settings. `--check` reports drift without writing. `policy = "disabled"`
prevents applying limits. Omitting `models` removes the model restriction;
omitting `max_effort` removes the effort ceiling. At least one limit is needed.

For a split definition and binding, add `--binding <binding.toml>`. The
binding's `[binding] context` must match the definition's `[context] id`.
`models`, `max_effort` and `policy` belong in the definition; `account` belongs
in the binding and defaults to the context ID when omitted. The command refuses
`shared_with` bindings and `mode` in either split file. Combined-file legacy
`mode` remains accepted, including refusal of `mode = "disabled"`.
`client apply` remains a compatibility alias, and the older `[ai]` model-policy
input remains accepted. Retiring its example does not retire that behavior.

## Model tiers

The subagent-model rule ranks Claude and Codex models in public. Any other
model, such as Grok, Gemini or a local model, has a tier only where the owner
of this machine declares one (#741, decisions 3 to 5; #751). The declaration is
a private TOML file named by the machine-local Git key `llmctx.modelTiers`:

```sh
git config --global llmctx.modelTiers /absolute/path/to/model-tiers.toml
```

`templates/model-tiers.example.toml` shows the format. Each `[[model]]` has
exactly `family`, `name`, `hosting` (`hosted` or `local`) and `tier`, the Claude
tier it is treated as (`fable`, `opus`, `sonnet` or `haiku`). The file holds no
endpoint, may not name a Claude or Codex model, and declares each model once.
A file that breaks any of these is refused whole, and its contents are never
printed.

**`agent-harness models check <model> [--session <model>] [--repo <dir>]`**
prints a verdict on its first line, `run`, `ask` or `refuse`, then the
declaration and one reason per line. A refusal outranks an ask, and an ask
outranks a run. It applies two rules:

- **The data rule,** from the repository's work context
  (`llmctx.contextProfile`). A model declared local may run where code egress
  is off, but only through an endpoint on this machine that fails closed. Any
  other model needs `[ai] allow_code_egress = true`: `false` refuses it, and
  no value asks. A repository with no work context skips this rule. A work
  context that cannot be read refuses, as does a binding git cannot read, such
  as a path it cannot expand, and `--repo` must name a directory.
- **The tier rule,** with `--session`. A declared model in a lower tier than
  the session's model runs without asking. A declared model in the same tier
  or above asks, and so does an undeclared one, or a session model the rule
  does not rank. Without `--session` the tier is not compared.

```mermaid
flowchart TD
    accTitle: How agent-harness models check reaches its verdict, as designed
    accDescr: The check first reads the declaration file. If llmctx.modelTiers is set but the file cannot be read or is invalid, the verdict is refuse. Next it reads the repository's work context. A work context that cannot be read refuses. With no work context it goes straight to the tier rule. With one, a model declared local goes to the tier rule; any other model is refused where allow_code_egress is false, asks where it is not set, and goes to the tier rule where it is true. In the tier rule, without --session the verdict is run, covering the data rule only. With --session, a model declared in a lower tier than the session's runs; otherwise it asks.
    start(["models check &lt;model&gt;"]) --> file{"Is llmctx.modelTiers<br/>set and readable?"}
    file -- "Set, but unreadable or invalid" --> refuse(["refuse"])
    file -- "Unset, or readable" --> context{"Work context?"}
    context -- "Cannot be read" --> refuse
    context -- "None" --> session{"--session given?"}
    context -- "Read" --> local{"Declared local?"}
    local -- "Yes" --> session
    local -- "No, or not declared" --> egress{"allow_code_egress?"}
    egress -- "false" --> refuse
    egress -- "Not set" --> ask(["ask"])
    egress -- "true" --> session
    session -- "No" --> dataonly(["run, data rule only"])
    session -- "Yes" --> tier{"Declared, in a lower<br/>tier than the session's?"}
    tier -- "Yes" --> run(["run"])
    tier -- "No, not declared, or<br/>session tier unknown" --> ask
```

*The check as built in `bin/models.sh`; draft, for review, 30 Dec 2026.
Baseline: `841fec1`, `bin/models.sh` and `rules/subagent-models.md`. First
read against the code at `4718b86`, since #794 created `bin/models.sh`: every
node and edge was read against `cmd_check`, and each holds. Re-checked at
`f92f645`: #819 added to the rule a force check before a gating launch, and
#807 a bullet on merge-gating runs of the other coding agent. This check takes
part in neither, and `bin/models.sh` is unchanged, so no node changes.
Re-checked at `841fec1`: #840 added to the rule that on Claude Code a pin holds
while `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset. The check reads no launch
setting, and `bin/models.sh` is unchanged, so no node changes.*

**Who reads it.** The rule tells a session to run the check, with `--session`,
before launching a model outside Claude and Codex. get-second-opinion runs it
before asking Grok, after reading the work context itself, since the Grok CLI
always sends to xAI: egress off stops, and a context that does not allow it
asks, whatever the check says. `delegate codex --local` runs it
without `--session`, since the session's own check comes first, and runs the
child only on `run` or `ask`: it cannot ask, so anything else refuses.
`agent-harness models list` prints each declared model as name, family, hosting
and tier, and `doctor` reports that list as its `model-tiers` check, failing on
a file it cannot read. Both read the key from outside any repository, so a key
in system config counts.

**What it does not do.** A declaration is enough for delegated slices and
advisory opinions, whose results a Claude or Codex gating review still checks.
It does not let another family give a gating review: that would need a
recorded probe pass at that tier for that model version (#741, decision 5),
and no family has one. The check does not see which endpoint a CLI will call;
for a local model, `delegate --local` is what keeps the endpoint on this
machine. The Claude and Codex tiers in `bin/models.sh` are a copy of the
rule's. `models pairing` prints the pairing from the tiers the check applies,
and `tests/models-test.sh` fails when it differs from the rule's prose; the
test also checks the tier of each Claude and Codex name form through the check.

## Opinion gallery

The opinion gallery, in which AI personas read a news feed on an org's behalf
and hand drafts to a person, is its own repository:
[opinion-gallery](https://github.com/jamesernet/opinion-gallery). An org
installs it as a package from a release tag. [ADR-007](https://github.com/jamesernet/agent-harness/issues/803) records the move.

## Org profiles

`templates/org-profile/` is the master shape for a GitHub organization's public
page. It has a settings file and two README skeletons, one for a profile in
stealth mode and one for an org whose product is live, plus a reference publish
script, `publish_org_profile.py`, with its tests, which an org copies into its
materials repo and adapts. `tests/org-profile-publish-test.sh` runs those tests
here. The settings file holds the org settings, maps each file published to
`.github` to a registered file, and can carry the brief the copy is reviewed
against. A real one lives in the org's materials repo, which publishes it to
`.github` from a release tag. See "The org profile is a public subset" in
`rules/materials-flow.md`. `/setup-org-profile` walks an org through it, from
the survey to the pull requests.

## Layout

```text
install.sh        entry point; runs bin/agent-harness install
.llmctx.json      the repository policy this repository declares for itself
vendor.lock.json  the pin for vendor/
.github/          the CI workflow
rules/            portable behavioral, communication, and handoff rules
standards/        deliverable standards, read on demand: how a kind of deliverable is made
claude/           portable Claude safety settings
targets/          hosting-target descriptions for environment declarations
skills/           owned skills
agents/           managed subagent definitions (model, effort, turn budget)
vendor/           pinned third-party skills
templates/        copyable starters: prompts, agents, work contexts, teams
brand/            intentionally public profile and brand text
bin/              stable CLI, installers, checks, hooks, and libraries
tests/            deterministic shell tests and portable runner
docs/             detailed operating references, and the knowledge tree
```

## Why the configuration is still called `llmctx`

This repository was named `llm-context` until [ADR-001](https://github.com/jamesernet/agent-harness/issues/21). The name under-described
what it holds, so it was renamed. The command followed in [ADR-005](https://github.com/jamesernet/agent-harness/issues/232):
it is `bin/agent-harness`. `bin/llmctx` still works and forwards to it, because
scripts and runtime pins on other machines call it by that path.

Everything else kept the acronym on purpose. `llmctx` is a protocol identifier,
not a label. It appears in Git config keys, `.llmctx.json`,
`.llmctx-managed.json`, the `llmctx:begin`/`llmctx:end` mirror markers, the
`llmctx-hook` marker in installed Git hooks, and consumers' `.llmctx-version`
pins. Tooling already installed in other repositories and on other machines
compares those strings for equality. Renaming them would not be a rename. It
would be a migration, with a window in which every consumer reads as unmanaged.
So `agent-harness explain branchPolicy` answers for the key you set with
`git config llmctx.branchPolicy`. The two names differ on purpose.

The same reasoning keeps `LLMCTX_SKILL_MANAGED_BY` at `jamesernet/llm-context`;
`bin/lib/skills.sh` says so at the line itself.

Architecture decisions are recorded as issues titled `ADR-NNN`, not as files
here — see [ADR-001](https://github.com/jamesernet/agent-harness/issues/21) and [ADR-002](https://github.com/jamesernet/agent-harness/issues/22). `AGENTS.md` says why.

## Update

Fetch tags, deliberately check out the desired release, run `install.sh`, then run `doctor`. Register intended refresh targets in private global Git configuration, then run `bin/install-git-hooks.sh` with no arguments on each machine: `install.sh` refreshes the Git hook and its policy library in this checkout only and `doctor` checks only those, so every other repository's copy stays at the old release until this runs (Release step 8 says what it prints). Do not automate `git pull` against `main`. The workstation repository should choose the release; this repository should remain unaware of machine inventory and Git identities.

## Develop skills

Run `bin/agent-harness skills install --dev` to replace managed copies with links into the current checkout. Return to release-like behavior with `bin/agent-harness skills install`. Both modes use the [adoption and conflict checks](#skills-and-provenance). `bin/agent-harness agents install --dev` links single canonical files for Claude accounts. Codex roles remain rendered TOML copies in either mode. An agent file the installer did not write is preserved, and a source name colliding with one is a conflict.

## Publish

See [Publishing](#publishing) for explicit consumer selection, check mode and
release-based sync examples. Publication is separate from installation.

## Release

A release is its signed tag and nothing else. The repository's GitHub Releases
page is empty on purpose (#730): do not create a GitHub Release. Go by the
tags, newest first with `git tag --list 'v*' --sort=-version:refname`, as the
README's quick start does.

**What a release may not break.** From v1.0.0, a release within a major
version keeps the compatibility surface working: the installer, the
`agent-harness` and `bin/worktree.sh` subcommands with their flags, the
`.llmctx.json` keys, the `llmctx.*` Git configuration keys, the work-context
file keys, and the listed fields of `--json` output. The list is in
[`tests/compatibility-surface-test.sh`](../tests/compatibility-surface-test.sh)
and nowhere else. Until v1.0.0, a minor release may still change the surface,
and its tag subject says so.

Within a major version, a release does not remove or rename anything on the
surface, or change what it means. Such a change goes through a deprecation
that lasts at least one minor release, with a warning when the old form is
used, or waits for the next major version. Adding is allowed: a subcommand, a
flag, a key or a JSON field. A JSON field joins the list when a consumer
outside this repository starts reading it. The harness's own skills ship in
the same release as the commands they read, so they need no promise.

`schemaVersion` is the version of the `.llmctx.json` format, not of the
release. An optional key added under the rule leaves it at `1`. A release
within a major version reads every `schemaVersion` the release before it read.
A format an older reader would misread needs a new `schemaVersion`, and
dropping the old one waits for the next major version.

Everything else is internal and may change in any release: the files under
`rules/`, `skills/`, `standards/` and `templates/`, every other script under
`bin/`, and any output that is not a listed JSON field. The work-context keys
stay on the surface, though the example file that shows them is under
`templates/`.

The test fails when a listed name is gone, so a deliberate break edits the
list in the same change, where review sees it. It runs the read-only commands
for the JSON fields and the policy keys `explain` resolves, reads each
work-context key `bin/lib/context-policy.sh` loads back from a file that holds
only that key, and checks the rest in the code. A comment, a double-quoted
message with a space in it or, outside the work-context check, a heredoc that
names a key does not count as reading it, though a single-quoted or unquoted
message still does. A jq filter in double quotes with a space in it, such as
`".key // empty"`, reads as such a message and does not count either: write
the filter in single quotes. Two other gaps remain. A name that is still there
but now means something else passes, and a flag that two `bin/worktree.sh`
subcommands share is checked once for the whole file. A review of a change to
the surface checks both.

1. Run `bin/diagram-sources.sh` on the commit to be released. It lists each
   diagram whose caption cites a path that changed after the caption's
   `Baseline:` commit, with the commits that changed it. It exits 0 whatever
   it lists, and 1 only when it cannot read a page.
   - A link to a Markdown heading, such as `operations.md#release`, cites
     only that section: its heading and every line up to the next heading of
     its level or above. An edit elsewhere in the file does not list the
     diagram. A missing heading is reported as a diagram that cannot be
     checked.
   - A caption is text in its page, so moving its baseline edits any section
     that holds it. A diagram that cites a section holding its own caption, or
     another diagram's, is listed again after every re-check of that caption.
     Cite a section that holds no caption.
   - A path the caption names anywhere else, in a link without an anchor or
     in a code span, is compared whole. So a caption's re-check history names
     in plain words a file it cites only by section, not in a code span.

   Re-check each listed diagram against its sources, node by node. Then fix
   it, or move its baseline to the commit checked and say in the caption that
   it still holds. Land those changes before step 2, so the tagged commit
   carries the re-check.
2. Run `bin/lint-skills.sh`, `bin/vendor-check.sh`, and `tests/run.sh`.
3. Run `pre-commit run --all-files`.
4. Merge the reviewed change to `main`.
5. Create a signed `vMAJOR.MINOR.PATCH` tag on that exact tested commit.
   - Before creating it, fetch tags and run `git tag --contains <commit>`. With
     several sessions at work another may already have released that commit,
     and a second tag would release nothing new.
   - Check that commit's own `main` CI run, and its two macOS jobs in
     particular, because pull requests run Linux only. If a job ended with
     "The hosted runner lost communication with the server", it has no result
     and no log. Rerun it with `gh run rerun <run-id> --failed`, and tag only
     after it passes. A later commit's pass does not stand in for it (#748).
   - Write the subject as `Agent Harness vX.Y.Z: <what changed, as a claim>`.
     Nothing parses it, which is how one tag went out with a placeholder for a
     subject and another with only its version.
     Where the release deprecates or breaks anything on the compatibility
     surface, the subject says so.
   - So far a new capability has been a minor version, and a fix or a
     documentation change a patch.
   - A pushed tag is never replaced. A machine that already fetched it refuses
     the new object, so a wrong subject stays as it is.
   - Create it only once `main` is on the remote, just before step 6's tag
     push, and not while that push waits for the owner. Until the tag is
     pushed, any push from any worktree of this repository can publish it,
     the releaser's own push of `main` included (see `push.followTags` below).
6. Push `main` first, then the explicit tag ref, and verify both remote refs.
   Push `main` before the tag exists. A `main` push after it, even one that
   is already up to date, carries the tag where `push.followTags` is set, so
   the tag goes out under the approval for `main`. In a Claude Code session
   both pushes get the policy whatever is granted (they ask, or are refused
   under `deny`): `main` is protected, and `push` never covers a tag. For the
   tag, `git ls-remote origin refs/tags/vX.Y.Z` must print the object
   `git rev-parse refs/tags/vX.Y.Z` prints. `Everything up-to-date` from the
   tag push means something else already published it, so check that it is
   this object.
7. Let tag CI verify the tag and portable suite before workstation automation adopts it.
   If one of its macOS jobs is lost the same way, rerun it before anything
   adopts the tag. Tag CI also follows the README quick start from a clean
   clone and fails on any `doctor` finding not on the list in its "Follow the
   README quick start" step (#778). A release that adds a `doctor` check a
   runner cannot pass needs a line on that list first. A manual run of `ci` on
   the commit runs the same step before the tag exists. If it fails on a
   pushed tag, nothing adopts that tag: fix it and release a patch.
8. Refresh the estate's git hooks from the released checkout: `bin/install-git-hooks.sh`
   with no arguments walks only global `llmctx.repo` registrations, including
   private Git includes, and prints `current`, `refreshed` or `installed` per repository
   with a summary. The hook and its policy library live in `.git/`, which is
   never cloned, so a release that changes either leaves every repository's
   guard behind until this runs; a `refreshed` line is one that had.

If `fetch.pruneTags=true` is configured, do not fetch between creating and
pushing a new tag: Git may prune the local-only tag because it does not exist on
the remote yet. Publish the signed tag first, then resume normal fetching.

If `push.followTags=true` is configured, any push also sends each annotated
tag the remote lacks that points at a commit reachable from the pushed branch
or from a ref the remote already has. Once the release commit is on `main`,
that is the new release tag, whatever the pushed branch is based on. Every
worktree of a repository shares its tags, so the push need not be the
releaser's: another session's push of a source branch publishes the tag before
step 6's tag push, and the owner's answer to that push changes nothing. That is how v0.37.0 was
published (#625). The outward gate does not read this configuration; its limits
list configuration that makes a push carry more than the branch.

While a release tag exists only locally, a session pushing a branch from a
shared checkout passes `--no-follow-tags`. The outward gate's `push` grant does
not cover that flag, so in a Claude Code session the push asks the owner, and
under `deny` it is refused. Do not drop the flag to get past the gate. Where the
push is refused, hold branch pushes until the tag is published. The
configuration itself belongs to the machine and stays as it is.

Tags and branches are not created or pushed by repository scripts. Those
external Git actions remain explicit.

## Recovery

Re-running `install.sh` is idempotent and repairs stale managed files. If `doctor` reports a conflict, inspect it before removal: conflicts indicate content that is not marked as owned by agent-harness. For repositories using Husky, Lefthook, or another `core.hooksPath`, integrate the branch check through that framework rather than overwriting it.
