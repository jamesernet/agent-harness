# agent-harness

Portable, versioned rules, skills and checks for Claude Code and Codex.

Keep shared agent behavior in one place, install it into provider accounts, and
inspect drift with deterministic commands. Projects retain their own
instructions and policy; private machine configuration stays with its owner.

Use it when you want consistent instructions across repositories, reusable task
procedures, or a repeatable way to install and check agent configuration.

[Adopt the harness](docs/adoption.md) · [Browse the skills](skills/README.md) ·
[Understand the principles](docs/agentic-operating-principles.md) ·
[Runner integration outputs](docs/runner-adapters.md) ·
[Contribute](CONTRIBUTING.md)

## What this solves

The aim is consistent behavior, small task context, and changes a person can
inspect and review. The [principles](docs/agentic-operating-principles.md)
state those goals, and the [status page](docs/operating-rules-status.md) says
what is currently enforced.

```mermaid
flowchart LR
    accTitle: Who owns the context for agent work
    accDescr: The harness supplies portable defaults, a project supplies repository context, and private workstation configuration supplies identity and machine bindings to agent work.
    H["Harness"] -->|"Defaults"| A["Agent work"]
    P["Project"] -->|"Context"| A
    W["Private workstation"] -->|"Bindings"| A
```

*Ownership model, as designed; for review, 29 Dec 2026. Baseline: `57d2663`,
[project instructions](AGENTS.md) and [work contexts](docs/operations.md#work-contexts);
re-checked after #711 and #713 moved publication destinations and hook-refresh
targets into private Git configuration, which the bindings arrow already shows,
and it still holds. Re-checked again at `57d2663`: `AGENTS.md` and the work
contexts guidance are unchanged since `7d094db`.
Arrows describe inputs, not an authentication or isolation guarantee.*

| Owner | Keeps |
|---|---|
| Harness | portable rules, deliverable standards, reusable skills and adapters |
| Project | repository instructions, policy and task-specific requirements |
| Private workstation configuration | account routing, identities, credentials and machine bindings |

## Quick start

macOS and Linux are supported. Install Git, Bash, jq, and either `shasum` or
`sha256sum` first. Keep the checkout at a stable path: some installed adapters
refer back to its source files. `doctor` queries Codex hook trust through
`codex app-server`, which can initialize Codex-owned state in account homes.

```sh
git clone https://github.com/jamesernet/agent-harness.git
cd agent-harness
git tag --list 'v*' --sort=-version:refname
```

Choose a tested release tag from the list. Follow that tag’s README if its
interface differs; the commands below show the current interface:

```sh
printf 'Release tag to install: '
read -r HARNESS_RELEASE
git checkout --detach "refs/tags/$HARNESS_RELEASE" &&
  ./install.sh &&
  bin/agent-harness version &&
  bin/agent-harness doctor
```

Installation changes managed agent configuration, including the Codex hooks,
and this checkout's Git hooks.
It preserves unmanaged settings and unselected unmarked skill directories;
selected skill directories can be adopted after the installer's content check.
Review the [adoption guide](docs/adoption.md) for scope, account selection,
conflicts and
what to check before using it in another repository. Codex users review and
trust the managed hook in `/hooks`; `doctor` reports its state.

## What this gives you

| Part | What it contributes | Start here |
|---|---|---|
| Rules | shared behavior, communication and handoffs | [How context reaches an account](docs/knowledge/install/data-flow.md) |
| Standards | on-demand guidance for diagrams, findings, reports, accessibility and security | [Standards](standards/README.md) |
| Guardrails | tool hooks and Git checks for covered actions | [Coverage and limits](#capabilities-and-limits) |
| Skills | procedures for design, research, audits and implementation | [Skill catalogue](skills/README.md) |
| Agents and templates | Managed subagent definitions, the [subagent model rule](docs/knowledge/agents/subagent-models.md), and copyable prompts and teams | [Agents](agents/README.md) and [templates](templates/agents/README.md) |
| Diagnostics | installation, repository and environment checks | [Daily commands](#daily-commands) |

The session core contains three shared rules. Other rules are linked at the
operation that needs them. The [standards index](standards/README.md) maps output
types to applicable standards; findings and written deliverables also name task
entry sections, keeping ordinary reading separate from research and calibration.
The [skill catalogue](skills/README.md) keeps additional procedures discoverable
alongside a small installed bundle.

## Capabilities and limits

This table describes the implementation at the documentation baseline, not a
promise that every agent tool enforces the same rules.

| Capability | Claude Code | Codex |
|---|---|---|
| Shared rules and standards | generated adapter; standards read on demand | generated Codex adapter; standards read on demand |
| Managed skill copies | default and registered accounts | default and registered Codex accounts |
| Managed subagent definitions | installed per account | reviewer and scout rendered as native Codex agents |
| Account routing and session notices | managed account/environment checks and notices | trusted environment startup notice and explicit CLI preflight; routing remains machine-owned |
| Covered destructive actions and protected pushes | policy-controlled Claude gates | trusted managed hook for irreversible checks and protected-push refusal; [R8 limits](docs/operating-rules-status.md#rules) apply |
| Outward-write authorization | outward gate and branch grants | shared authorization rules; no general outward gate |
| Git pre-commit backstop | applies to commits in a repository where installed | the same Git hook, independent of the agent |

Grok has [rendered instructions](docs/runner-adapters.md#render-instructions-without-installing),
an [opt-in native discovery check](docs/runner-adapters.md#observe-grok-discovery-in-a-disposable-repository),
and no managed Grok account or hook installation. Gemini CLI has rendered
`GEMINI.md` instructions and inspectable hook settings; both require manual
wiring and native verification, with no managed account installation.
The same reference covers
local-inference configuration for Codex and the separate live qualification
needed before relying on these paths. A model endpoint does not establish an
authorization boundary.

`doctor` checks the installation and registered accounts; `repo diff` checks
one repository. Environment checks test declared bindings, not IAM permissions
or authentication isolation. See the [known limits](docs/knowledge/guardrails/not-checked.md)
and [publication boundary](docs/publication-boundary.md).

## Daily commands

| Task | Command |
|---|---|
| Identify the checked-out release | `bin/agent-harness version --json` |
| Check the managed installation | `bin/agent-harness doctor` |
| Inspect one project's policy and conventions | `bin/agent-harness repo diff /path/to/repo` |
| Check a project's declared environment | `bin/agent-harness env check /path/to/repo` |
| Run session preflight from Codex or a shell | `bin/agent-harness env session /path/to/repo` |
| Inspect declared runner controls without starting a model | `bin/agent-harness runner describe grok` |
| Inspect Gemini hook settings without installing them | `bin/agent-harness runner hooks gemini` |
| Observe native Grok instruction discovery in a disposable repository | `bin/agent-harness runner discover grok --repo /tmp/trial --expect AGENTS.md` |
| Message another Claude Code or Codex session | `bin/agent-harness msg <session> <type>` |
| Hand one slice to the other agent, sandboxed in its own worktree | `bin/agent-harness delegate <claude\|codex> <worktree> <brief-file> --model <model>` |

[The full command reference](docs/operations.md#daily-commands) includes account
registration, bundle selection, context application and explicit publication.

## References and prompt starters

Use the [reference map](docs/references.md) for public guides, formats and
upstream sources, including Git and connectivity stubs. Copy a
[prompt starter](templates/prompts/README.md) for research, discussion or coding.
The [knowledge library](docs/knowledge/index.md) explains the vocabulary and
relationships; code and operating references remain the authority.

## Provider accounts

Register additional Claude or Codex account directories without copying
credentials. Installation covers the default accounts and every registered
account. [Account registration, routing and diagnostics](docs/operations.md#provider-accounts)
explain the provider differences and the limits of those checks.

## Data flow

Installation generates adapters, merges declared Claude settings, and installs
managed skill and hook copies. Rules and standards can be referenced by path;
not every source file is copied. Brand publication is a separate operation.
[The complete mapping](docs/operations.md#data-flow) names each destination.

## Environments

A project declares required tools, target kinds and secret names in
`.llmctx.json`; private configuration binds them on the machine.
[Environment configuration](docs/operations.md#environments) explains resolution,
read-only checks and the boundaries they do not verify.

## Repository policy

A project can declare a `personal` or `client` profile, protected branches and
hook ownership in `.llmctx.json`. Inspect the resolved result before changing it:

```sh
bin/agent-harness repo diff /path/to/repo
bin/agent-harness explain branchPolicy /path/to/repo
```

[The policy reference](docs/repository-policy.md) defines the schema,
precedence, statuses and adoption workflow.

### Other tenants on the same ladder

Branch, irreversible-action, outward-action and merge policies have different
readers and effects. [The policy overview](docs/operations.md#other-tenants-on-the-same-ladder)
explains them; a skill's merge policy does not authorize a push or deployment.

### Why the configuration is still called `llmctx`

The command is `bin/agent-harness`; `bin/llmctx` is a compatibility alias.
Configuration keys such as `llmctx.branchPolicy` and `.llmctx.json` keep their
protocol names. The frozen skill marker remains `jamesernet/llm-context`.
[The naming reference](docs/operations.md#why-the-configuration-is-still-called-llmctx)
explains the compatibility boundary and links the decisions.

## Skills and provenance

A fresh install starts with `repo-knowledge`, `diagnose-bugs` and `tdd`.
Choose broader bundles independently for each Claude or Codex account; see
[persistent selection and one-shot overrides](docs/operations.md#skill-bundles).
Installers update managed copies; unselected unmanaged directories are preserved.
[The catalogue](skills/README.md) describes bundles and upstream attribution;
[the operating reference](docs/operations.md#skills-and-provenance) covers
ownership markers and vendor updates.

## Safe multi-agent work

Use one feature branch and worktree per concurrent session. Keep briefs and
handoffs on the issue tracker. [The contribution flow](CONTRIBUTING.md#contribution-flow)
shows the intended review path; the [Git workflow](rules/git-workflow.md)
defines branch, merge-proof and cleanup requirements.
[Worktree commands](docs/operations.md#safe-multi-agent-work) cover status and cleanup.

## Publishing

Installation and public-content publication are separate. Publication is
explicit and targets known, already-cloned consumers.
[Publishing details](docs/operations.md#publishing) cover check mode, roots and
release references. Private material belongs outside published sources.

## Work contexts

A work context records an identity and security boundary; a repository profile
records project policy; a provider account selects a login directory.
[Work contexts](docs/operations.md#work-contexts) explains the reusable template
and the machine-owned instances.

## Teams

Copy-out teams have their own runtime and organization-owned configuration.
The [opinion-gallery starter](templates/teams/opinion-gallery/README.md) drafts
for a person to review and never publishes. [Team notes](docs/operations.md#teams)
describe the boundary between the starter and a real organization.

## Org profiles

[Organization-profile templates](templates/org-profile/) provide a settings
shape, README skeletons and a reference publish script. The real
organization's master and publication remain in its materials repository; see
[the operating reference](docs/operations.md#org-profiles). The
[`setup-org-profile`](skills/setup-org-profile/SKILL.md) skill walks through it.

## Layout

Start with `rules/`, `standards/`, `skills/`, `agents/` and `templates/` for
portable content; `bin/` and `tests/` implement and verify the behavior.
`docs/` contains adoption and operating references. `brand/` is reserved public
profile and brand material. [Installation ownership](docs/knowledge/install/ownership.md)
and [licensing](LICENSING.md) explain reuse boundaries. The
[full source map](docs/operations.md#layout) names the remaining directories.

## Development and releases

Run `just check` (requires just and uv). It runs skill lint, vendor verification,
the test suite and all-file pre-commit checks. [Contributing](CONTRIBUTING.md)
covers PR requirements and platform coverage. [Release operations](docs/operations.md#release)
cover signed tags, verification and updates; releases are not created by installation.

## Maintainer

Maintained by [jamesernet](https://github.com/jamesernet) of
[Emergent Labs](https://emergentlabs.xyz).

## License

Original code, skills and documentation are Apache-2.0. Personal content under
`brand/` is reserved; third-party content retains its upstream terms.
See [LICENSING.md](LICENSING.md).
