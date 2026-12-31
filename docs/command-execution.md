# Command execution

An interactive shell is a personal interface. A repository's task commands,
script interpreters and runtime requirements are shared interfaces for people,
agents, editors and CI.

## Interpreter and argument boundaries

Prefer the repository's documented task command, such as `just check`, over
rebuilding its checks as a shell string. This repository's just recipes select
Bash explicitly without interactive startup files. The underlying scripts
remain the authority and retain their existing Bash 3.2 compatibility.

A command string is parsed by the shell a tool actually starts. Zsh keeps an
unquoted scalar containing spaces as one argument by default, rejects unmatched
globs, and has special variables that Bash treats as ordinary names. Bash also
has version-specific syntax: Apple's Bash 3.2 cannot run every command accepted
by modern Bash. Choose the declared interpreter and verify its version; changing
the login shell is not a reliable way to configure every agent tool.

Keep arguments as arguments: quote expansions and use arrays with `"${args[@]}"`
when assembling an argument list. Pass data through tool fields, files, stdin
or subprocess argument arrays instead of interpolating it into command strings.
Use a real JSON/TOML parser for structured configuration. Do not enable global
word splitting to make zsh approximate Bash.

## Agent surfaces

Where a Codex command-execution tool exposes `shell` and `login`, supply the
validated absolute Bash path and `login: false` for Bash commands. This is a
per-tool capability, not a documented global `config.toml` shell setting. Other
clients must be verified independently. Codex's login-shell and environment
controls are described in its [configuration reference](https://learn.chatgpt.com/docs/config-file/config-reference).

Claude Code documents `CLAUDE_CODE_SHELL` for selecting a Bash or zsh executable.
A workstation may manage this one key across its enabled accounts without
copying arbitrary environment settings, permissions or authenticated sessions.
Account, project and organization settings can differ: check `BASH_VERSION` in
the session that fails. See [Claude environment variables](https://code.claude.com/docs/en/env-vars).

Account selection must also work outside interactive shell functions. Use the
workstation's context-aware launcher (`wscontext claude` or `wscontext codex`
where provided) from the intended repository. A directory change inside a
running agent does not establish a different authenticated provider session.
Start another appropriately routed session when changing work contexts.

## Runtimes and named tasks

Interactive mise and direnv hooks do not establish a fresh environment before
every agent command. An agent can inherit the runtime from its launch directory.
For commands requiring a project's declared runtime, use:

```sh
mise exec -- just check
```

This selects the configuration of the command's working directory. Explicit
execution in a directory without project pins still uses mise's fallback
configuration; it does not make the environment reproducible by itself.
Validated shims are another option for editors, with different environment
propagation limits. See [mise's agent guidance](https://mise.jdx.dev/agents.html).
Runtime activation does not authorize a cloud role or select a provider account.

For this repository, `just check` needs just, Bash, Git, jq, Node, Python and
pre-commit. It runs the existing lint, vendor, complete test and quality commands.
The knowledge tests also validate the knowledge library when uv, or Python with
the pinned validation dependencies, is present, and say they skipped it
otherwise. CI installs uv, so the validation always runs there.
Run `actionlint .github/workflows/ci.yml` when changing CI and
`bin/agent-harness repo diff .` when changing repository-policy conventions, as
AGENTS.md requires.
Pre-commit can format files; inspect and stage its changes before committing.

## Shell failures and approval decisions

A shell syntax error, an incorrect runtime, a command approval decision and a
sandbox filesystem denial need different fixes. An approval parser runs before
the command and is not the command's interpreter. Wrapping everything in
`bash -c` neither establishes equivalent approval coverage nor replaces the
existing Git and provider controls. Keep compound commands simple and preserve
required approvals.

Known parser gaps remain tracked in [#209](https://github.com/jamesernet/agent-harness/issues/209)
and [#210](https://github.com/jamesernet/agent-harness/issues/210). Inherited Bash
options are a separate issue, tracked in the owner's private workstation repository.
This execution convention does not fix those issues.

If Git reports `fsmonitor_ipc__send_query` only inside an agent sandbox, retry the
individual operation with `git -c core.fsmonitor=false <subcommand>`. A comparison
on the adopting machine should establish whether the failure is sandbox-specific
before changing its global configuration. Keep GNU-versus-BSD utility selection
explicit in shared scripts; changing shells does not change a utility's flags.
