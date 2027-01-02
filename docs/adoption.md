# Adopting agent-harness

Use agent-harness to share rules and task procedures across your own agent
accounts and repositories. This guide is for an engineer evaluating the public
repository or installing a deliberate release. These diagrams describe the
inspected source baseline; features can differ by release. Use your selected
tag’s README for instructions specific to that release.

## Decide which parts you need

You can read or copy reusable procedures before installing anything. Respect
the [licence boundaries](../LICENSING.md); reserved brand material is separate
from the Apache-2.0 code, skills and documentation.

| Starting point | Next step |
|---|---|
| Try a prompt or procedure | browse [prompt starters](../templates/prompts/README.md) or the [skill catalogue](../skills/README.md) |
| Manage shared rules and selected skills across accounts | install a tested release, then choose a bundle |
| Check a project's conventions | run `repo diff` and review its findings before making changes |
| Use the same project on another laptop | [check the active account on the second machine](#check-a-second-machine) |
| Bind identities, credentials or cloud access | keep those values in your private machine configuration; read [work contexts](operations.md#work-contexts) |

## Understand the design goals

The [operating principles](agentic-operating-principles.md) are the authority
for the philosophy and its directions. Three goals explain the adoption choices:

```mermaid
flowchart LR
    accTitle: Design goals and the mechanisms intended to support them
    accDescr: Consistency is supported by shared rules, small context by on-demand references, and reviewable changes by isolated work and review. These are design goals, not measured outcomes.
    G1["Consistent behavior"] -->|"Uses"| M1["Shared rules"]
    G2["Small task context"] -->|"Uses"| M2["On-demand references"]
    G3["Reviewable changes"] -->|"Uses"| M3["Isolated work and review"]
```

*Design intent, for review, 27 Dec 2026. Baseline: `841fec1`,
[operating principles, Part I](agentic-operating-principles.md#part-i--principles) and the
[Git workflow](../rules/git-workflow.md) for isolated work.
Re-checked at `5af801f` after #786 rewrote Part I as nine principles: 04, 06 and 09
still name shared standards, loading only what a task needs, and review separate
from authorship, so no node changes. Re-checked at `841fec1` after #849 reworded
09: the author never judges its own change, a fresh reviewer does, and the merge
waits for the owner's yes. Review is still separate from authorship, and 04 and
06 are unchanged, so no node changes.
This maps goals to mechanisms, not measured productivity or complete enforcement.*

Rules supply defaults; project instructions supply specifics. Standards are
read when a task needs them. Checks make some mistakes visible or refuse
covered actions. The [R3–R11 status descriptions](operating-rules-status.md#rules)
separate enforcement, hooks and declared practice.

## Install from a stable checkout

The [README quick start](../README.md#quick-start) lists prerequisites and
release-selection commands. Confirm the chosen tag’s CI succeeded, then keep its checkout at a
stable path. Avoid installing from a disposable linked worktree: some adapter
references would disappear with it.

```mermaid
stateDiagram-v2
    accTitle: Choose a release, install, then verify
    accDescr: The adopter chooses a tested release, runs installation from that checkout, then separately runs doctor to inspect the managed installation.
    direction TB
    state "Release selected" as Tagged
    state "Components installed" as Installed
    state "Diagnostics checked" as Checked
    Tagged --> Installed: Run install.sh
    Installed --> Checked: Run doctor
```

*Successful adoption path as designed, for review, 30 Dec 2026. Baseline: `ad0392d`,
[installation entry point](../install.sh), [installation and diagnostic implementations](../bin/)
and [verification guidance](operations.md#install-and-verify).
The directory citation includes component installers and shared helpers in release re-checks.
Re-checked at `2a42d84`. Changes since `57d2663` to delegation and release
checks leave the install and verification steps unchanged. Re-checked at `5af801f`:
#793 changed how `bin/lib/skills.sh` hashes a skill directory, not its result or
any install or doctor step, so no node changes. Re-checked at `4718b86`: #794 added
a `model-tiers` check to `bin/doctor.sh`, added `bin/models.sh`, changed the `bin/agent-harness` dispatch
and the delegation and work-context helpers under `bin/`, and changed other sections of
`docs/operations.md`; #795 changed only release steps and #808 only the Teams
section. `install.sh` and the verification section are unchanged, and `doctor`
is still run separately after install, so no node changes. Re-checked at
`46e344a`: #802 changed the Release section and #809 the Ollama check in
`bin/agent-delegate.sh` and the Safe multi-agent work section, so no node
changes. Re-checked at `b8ab8c7`: #806 changed the account gate and the Provider
accounts section, not the install or verify steps, so no node changes.
Re-checked at `f92f645`: #800 added fields to doctor's `claude-model` line and
described them in the install and verify section, #797 changed the Release
section, #814 a Model tiers caption, and #820 the account gate under
`bin/` and its Provider accounts paragraph. `install.sh` is unchanged and
`doctor` is still run separately after install, so no node changes.
Re-checked at `d643613`: #830 made the account gate under `bin/` judge a
MultiEdit and changed its Provider accounts paragraph, #831 added a remedy to
doctor's Codex subagent-defaults finding without changing its status, and #823
changed a Model tiers caption. `install.sh` is unchanged and `doctor` is still
run separately after install, so no node changes. Re-checked at `ad0392d`:
#829 changed how `bin/lib/context-policy.sh` reads an `:(optional)` work-context
binding. Neither installation nor `doctor` calls it; installation still copies
it into the hooks as before, so no node changes.
Verification is a separate command run by the adopter. Codex hook trust is a
separate per-account step, described below.*

From the selected checkout, installation creates the managed components for
both default provider accounts and any registered accounts. It does not log
in to providers for you. Account registration and routing are explained in
[provider accounts](operations.md#provider-accounts).

### Know what installation changes

| Installed or updated | Boundary |
|---|---|
| Global Claude/Codex adapters | generated from canonical source; some references remain paths into the checkout |
| Claude settings and shipped hooks | declared portable keys and managed entries; personal settings survive |
| Codex shipped hooks and managed `hooks.json` entries | account-specific command gate and startup notice; owner hooks survive, and Codex requires trust for each |
| Selected skills and native Claude/Codex agent definitions | managed copies or explicit development links; unselected unmarked directories are preserved; selected skill directories can be adopted after the installer's content check |
| This checkout's Git hooks | branch backstop, local checks on each commit, the full test suite on each push, and an SSH keepalive in this checkout's Git config unless an SSH command is already set; other projects need separate hook adoption |

The [file-level data flow](operations.md#data-flow) and
[ownership reference](knowledge/install/ownership.md) explain the exact seams.
Independent installation steps can succeed even when another step fails;
inspect the installer summary and resolve conflicts before treating the
installation as complete.

The Codex `reviewer` and `scout` roles ship with the owner's model pins
(`codex-model:` in `agents/reviewer.md` and `agents/scout.md`). Edit them
before installing if your Codex account does not offer those models, and set
`reviewer` to your own Codex session model, because the merge-gating reviewer
keeps the session model. See
[Codex installation](../agents/README.md#codex-installation).

### Review Codex hook trust

When using Codex, open each intended Codex account and use `/hooks` to review
and trust its managed `hooks/codex-gate.sh` and `hooks/environment-notice.sh`.
Codex asks for trust again when a hook's `hooks.json` entry changes. Installation registers the hooks;
trust is the owner's separate decision.

`doctor` reports per-account trust details. If the Codex CLI is unavailable or
cannot answer, trust is reported as not checked. A trusted but disabled hook
refuses nothing. Read those individual results when deciding whether the
controls you intend to use are active.

Doctor also inspects the Codex home-level `AGENTS.override.md` and reports when
a nonempty file shadows `AGENTS.md`. This is a file-level observation: it does
not resolve project guidance for a launch directory, parse configured
instruction byte limits, or prove what an existing session loaded. It reports
the documented `$HOME/.agents/skills` location alongside the legacy
`$CODEX_HOME/skills` location used by this installer; it does not move skills.
When the Codex CLI is missing, these effective-guidance checks remain
`NOT_VERIFIED`.

To query trust, `doctor` starts `codex app-server` in each Codex account. Codex
can create its own installation id and databases there, as opening Codex would.
This check does not grant trust for you.

The managed Codex hook covers irreversible actions and protected-branch pushes;
ordinary outward writes remain governed by shared prose. Errors can leave actions
unchecked. Read the current [R8 coverage and limits](operating-rules-status.md#rules)
before relying on it as a guardrail.

### Choose a skill bundle

The default bundle is a small set of foundational skills. Pick a group that
fits your work rather than assuming a project's local skill directory hides
global skills. For example:

```sh
git config --global llmctx.skillBundle core
bin/agent-harness skills install
bin/agent-harness doctor
```

The Git setting persists across installation and diagnostics. `--bundle core`
is a one-shot override and does not save that choice. Claude and Codex accounts
can have independent individual overrides.
See [bundle selection](operations.md#skill-bundles) and the
[bundle catalogue](../skills/README.md#bundles).

## Configure private consumer destinations

Installation supplies portable mechanisms. Your private global Git configuration,
including private included files, supplies repository and publication targets.
There are no built-in website destinations or Git-hook refresh targets.

For a made-up consumer with repositories already cloned at these paths:

```sh
git config --global --add llmctx.repo ~/repos/acme/app
git config --global --add llmctx.publish 'rules/communication-style.md|~/sites/docs.example|lib/communication.md'
```

`llmctx.repo` registers a repository for a later no-argument Git-hook refresh.
Explicit arguments to `bin/install-git-hooks.sh` select exactly those repositories.
Bootstrap installs this harness checkout's own hook explicitly, even with no
registrations. Registering a repository does not install its hook.

`llmctx.publish` maps a public harness source to a file in an existing consumer
repository. See the [publication interface](operations.md#publishing) for path
rules, selection and release refs. Review drift with
`bin/agent-harness publish sync --check`; an initial missing mirror or later
content drift is reported as a finding. Run `publish sync` explicitly when the
map and content are ready. Installation never publishes.

Before adopting a release that removes the old built-in lists:

1. Record the old publication map and intended hook-refresh repositories in
   private configuration. Preserve each source, consumer root and target.
2. Add the corresponding `llmctx.publish` and `llmctx.repo` entries directly to
   global Git configuration or its private overlay includes. Do not put live
   destinations in this public repository. No automatic migration runs.
3. After installation, inspect the registrations and run the explicit checks
   above. A publisher with no map succeeds while publishing nothing; a hook
   refresh with no registrations reports zero targets. Missing registration
   leaves an existing repository's hook installed but no longer refreshed by
   the registry-wide command.

Private configuration changes, hook refreshes and publication are separate
operations performed by the consumer.

### Prepare setup through an interview

Explicitly invoke `setup-harness` to prepare accounts, routing proposals, saved
bundles and repository-profile proposals in your existing private configuration
repository. It writes only the reviewed native Git fragment and setup note;
activation, installation and sign-in are separate. It does not own work contexts.

Before choosing a bundle, open a session at your stable harness checkout and ask:

> Use the setup-harness skill at `skills/setup-harness/SKILL.md` to prepare my
> private harness setup. Start by locating the existing private configuration owner.

This explicit file-load entry works without installing the skill or changing the
small default bundle. With `core` installed, invoke `/setup-harness` in Claude
Code or `$setup-harness` in Codex. Neither runner selects it implicitly. See the
[complete invented walkthrough](../skills/setup-harness/EXAMPLE.md) for all five
choices, output files, isolated checks and later activation steps.

The interview preserves existing values, asks only unanswered questions, and
accepts skipping or cancelling. Live answers stay out of this public checkout and
tracker. Account registration and routing do not prove authentication isolation.
[ADR-006](https://github.com/jamesernet/agent-harness/issues/418) records ownership;
workstation tooling remains responsible for identities and work contexts.

## Adopt one repository

Start by inspecting the repository from the harness checkout:

```sh
bin/agent-harness repo diff /path/to/repo
```

Review the findings with the repository owner. The command reports policy,
conventions, managed-hook state and exact shared-rule restatements; it does
not edit the target. A `RESTATED` notice is report-only. A clean result is
limited to the checks that ran, not a certification of the project.

Keep project instructions in `AGENTS.md`. A project's `CLAUDE.md` can import it
with `@AGENTS.md`; a project can explicitly decline that convention. Choose a
repository profile and hook owner using the [policy adoption guide](repository-policy.md#adoption).
Install project Git hooks only after deciding who owns that seam. Existing hook
frameworks and explicit unmanaged choices have their own adoption paths.

An account is a provider login directory, a repository profile is a policy
choice, and a work context is an identity/security boundary. Registering an
account does not prove authentication isolation; environment resolution does
not prove IAM permissions or authorize deployment.

## Check a second machine

You clone the same project on a travel laptop. In the harness checkout,
`version` shows the same release as on your desktop. The last `doctor`
report says the installation is healthy. Can you deploy?

1. **Check what came with the project.** The [ownership diagram](../README.md#what-this-solves)
   shows where each input comes from. The harness supplies shared rules.
   The clone brings `AGENTS.md` and the project's `.llmctx.json`. A clean
   `repo diff` covers the conventions it checked. Your account bindings
   live in private machine configuration.
2. **Check the runner.** In each Codex account, inspect `/hooks` for
   [trust and enablement](#review-codex-hook-trust). A trusted but disabled
   hook can pass `doctor`. The [gate sequence](knowledge/guardrails/gates.md)
   depicts Claude Code in this repository. Its account gate checks path
   routing to a Claude account. It cannot identify your cloud session.
3. **Check the shell you will use.** Open a shell in the project and
   let its environment load. Substitute the absolute path to your harness
   checkout below. Reading a work-context file requires Python 3.11 or later.

   ```sh
   /path/to/agent-harness/bin/agent-harness env check
   /path/to/agent-harness/bin/agent-harness env session .
   ```

   In this fictional project, `env check` finds the declared AWS profile
   `birch-read`. It matches the project's private binding. But `env session`
   reports a mismatch because the shell has `AWS_PROFILE=cedar-read`.
   The directory selects the policy. The shell supplies the values to check.
   Without a binding, `env session` skips the AWS comparison.
4. **Verify the live identity.** Neither check contacts AWS. A read-only
   identity check with the provider in that same shell confirms the active
   account is Cedar. The project owner expects Birch.

**Stop before any external write.** Verify the active identity, target
account and resource, and effective permissions independently in the provider's
CLI or console. Confirm the owner authorized this action on that target.
If anything differs or remains unknown, keep the session read-only.

## Verify and maintain

| Question | Check |
|---|---|
| Which source/release is this checkout? | `bin/agent-harness version --json` |
| Are managed accounts and this installation current? | `bin/agent-harness doctor --json` |
| Does one project match its declared conventions? | `bin/agent-harness repo diff /path/to/repo --json` |
| Do declared environment names resolve here? | `bin/agent-harness env check /path/to/repo` |
| Does a bound session have an environment finding? | `bin/agent-harness env session /path/to/repo` |

When diagnosing from another checkout, distinguish that source tree from the
installed runtime: `doctor` names both. See [diagnostic scope](operations.md#daily-commands).
For updates, choose another deliberate tested release, rerun installation,
inspect the summary and run diagnostics. Refresh other repositories' Git hooks
as a separate step; see [update operations](operations.md#update).

Publication to website consumers and changes to your workstation's private
configuration remain separate operations. For contributions, follow the
[review flow](../CONTRIBUTING.md#contribution-flow) and keep task briefs on the
repository's issue tracker.
