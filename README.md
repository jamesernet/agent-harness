# agent-harness

Use agent-harness to version the rules, skills and checks you share across
projects. It manages account configuration for Claude Code and Codex and
renders instructions for Grok and Gemini CLI.

“Run `make test-parser` before submitting a parser change.” Put that rule in
your project's `AGENTS.md` and it travels with the code. A teammate cloning the
repository gets the same instruction. Claude Code can read it too if the
project's `CLAUDE.md` imports `@AGENTS.md`.
If skipping this test matters, require it in the project's CI.

## Quick start

On macOS or Linux, install Git, Bash, jq and either `shasum` or `sha256sum`.
Python 3.11 or later is optional. With it, `doctor` verifies two Codex checks
that it otherwise reports as NOT_VERIFIED.
Clone to a stable path. Some installed instructions refer back to files here.

```sh
git clone https://github.com/jamesernet/agent-harness.git &&
  cd agent-harness &&
  git tag --list 'v*' --sort=-version:refname
```

Stop and resolve any clone or checkout failure before installing. Choose a
trusted release tag whose CI passed. Check out that tag and read its README. Follow
the tag's instructions if they differ.

```sh
printf 'Release tag to install: '
read -r HARNESS_RELEASE &&
  git checkout --detach "refs/tags/$HARNESS_RELEASE"
```

The installer writes instructions, selected skills, agent definitions and hooks
to the default and registered Claude Code and Codex accounts. It merges managed
Claude settings and Codex hook entries, installs Git hooks in this checkout and
may set a local SSH keepalive. Other projects need separate hook setup.

The installer preserves unmanaged settings, personal Codex hooks and unselected,
unmarked skill directories. It can adopt a selected unmarked directory only
after checking that its contents match. Later installs can update or remove
adopted skills. Review [account selection and conflicts](docs/adoption.md)
before installing.

Use the same shell. If no tag prints, repeat checkout and review.

```sh
git tag --points-at HEAD | grep -Fx -- "${HARNESS_RELEASE:-}" &&
  ./install.sh &&
  bin/agent-harness version
```

Read the installer summary. If any step failed, stop and resolve it before
using the setup. Other steps may already have succeeded.

In each local Codex account, open `/hooks` and inspect `codex-gate.sh` and
`environment-notice.sh`. Grant trust only after you understand and approve
each hook. Confirm both are enabled.

**Stop if the cloud account differs from the one you expect, even if `doctor`
passes.** Before acting, independently verify the target, active identity and
permissions in your cloud provider's CLI or console. Repeat these checks and
the local hook review on every machine.

`doctor` checks the installation and registered accounts. It queries hook trust
through `codex app-server`, which can create state in each Codex home. Read the
per-account results. If trust is unchecked, verify it in `/hooks`. A passing
check cannot confirm which cloud account is active or authorize a deployment.

```sh
bin/agent-harness doctor
```

## What this solves

The harness supplies shared defaults. Each project decides its own test
commands, branch policy and other requirements. Your private workstation
configuration supplies account routing, identities and credentials.

```mermaid
flowchart LR
    accTitle: Who owns the context for agent work
    accDescr: The harness supplies portable defaults, a project supplies repository context, and private workstation configuration supplies identity and machine bindings to agent work.
    H["Harness"] -->|"Defaults"| A["Agent work"]
    P["Project"] -->|"Context"| A
    W["Private workstation"] -->|"Bindings"| A
```

*Ownership model as designed, for review, 30 Dec 2026. Baseline: `d643613`.
Sources: [Work contexts](docs/operations.md#work-contexts) and [project instructions](AGENTS.md).
The arrows show inputs. They offer no guarantee of authentication or account isolation.*

<details>
<summary>Diagram review history</summary>

The [Work contexts](docs/operations.md#work-contexts) section is unchanged since
the original baseline `57d2663`. Re-checked at `4718b86`: #794 and #795 changed other
sections of `docs/operations.md`, and #808 changed only the Verification section
of the [project instructions](AGENTS.md), which no longer names `uv`, so no node
changes. Re-checked at `46e344a`: #802 and #809 changed
only the Release and Safe multi-agent work sections of `docs/operations.md`, so
no node changes. Re-checked at `b8ab8c7`: #806 changed only its Provider accounts
section, so no node changes. Re-checked at `f92f645`: #800 changed the Install and
verify section, #797 the Release section, #814 a Model tiers caption and the
account gate change #820 the Provider accounts section, so no node
changes. Re-checked at `d643613`: #830 changed the Provider accounts section and
#823 a Model tiers caption, so no node changes.

</details>

## What an agent reads

- **Every session.** The managed adapters supply shared rules for behavior,
  communication, briefs and handoffs. Claude Code imports them and Codex
  includes them inline.
- **Installed skills.** The default bundle puts `repo-knowledge`, `diagnose-bugs`
  and `tdd` on disk. Choose a different [bundle](docs/operations.md#skill-bundles)
  per account or find an individual procedure in the [skill catalogue](skills/README.md).
- **For a task.** An agent reads the relevant skill, linked rules and
  [standards](standards/README.md) when needed. For example, it reads the
  visualization standard before drawing a diagram.

## Capabilities and limits

Claude Code has policy hooks for covered destructive actions, protected pushes
and some GitHub writes. Codex's trusted command hook checks covered destructive
actions and protected pushes. For other external writes, Codex relies on shared
instructions. A Codex hook error or timeout can let a command through. The
harness hooks cannot check writes through connectors such as MCP tools.

Grok has rendered `AGENTS.md` instructions and an optional discovery check in a
disposable repository. Gemini CLI has rendered `GEMINI.md` instructions and hook
settings you must wire up and verify manually. Neither has managed account or
hook installation.
The [runner guide](docs/runner-adapters.md) covers native verification and
local inference with Codex. A model endpoint grants no permission to act.

Read the [operating principles](docs/agentic-operating-principles.md),
[enforcement status](docs/operating-rules-status.md) and
[known limits](docs/knowledge/guardrails/not-checked.md) before relying on a check.

## Check a project

From the harness checkout, inspect one project's [policy](docs/repository-policy.md)
and check whether its [environment](docs/operations.md#environments) resolves
on this machine. These checks cannot verify cloud access or authorize deployment.

```sh
bin/agent-harness repo diff /path/to/repo
bin/agent-harness env check /path/to/repo
```

The project can name the right AWS profile while your shell selects another.
Open a shell in the project, let its environment load, then run the
harness command by its absolute path. Without a work-context binding,
the AWS comparison is skipped.

```sh
/path/to/agent-harness/bin/agent-harness env session .
```

See [Check a second machine](docs/adoption.md#check-a-second-machine)
for a mismatch that a healthy installation can miss.

For more detail, see the [command reference](docs/operations.md#daily-commands),
[account routing](docs/operations.md#provider-accounts) and
[installation paths](docs/operations.md#data-flow).

## Contribute and maintain

Read [Contributing](CONTRIBUTING.md) and run `just check` with just.
[Report vulnerabilities privately](SECURITY.md#reporting-a-vulnerability).

The [operations guide](docs/operations.md) covers [concurrent work](docs/operations.md#safe-multi-agent-work),
[skill ownership](docs/operations.md#skills-and-provenance),
[publishing](docs/operations.md#publishing), [releases](docs/operations.md#release)
and [updates](docs/operations.md#update). Installation never publishes content.

Forks must keep the [skill ownership marker](docs/operations.md#why-the-configuration-is-still-called-llmctx)
`jamesernet/llm-context` to recognize existing managed copies.

Maintained by [jamesernet](https://github.com/jamesernet) of
[Emergent Labs](https://emergentlabs.xyz).

## License

Original code, skills and documentation are Apache-2.0. All rights to `brand/`
are reserved. Third-party content retains its [upstream terms](LICENSING.md).
