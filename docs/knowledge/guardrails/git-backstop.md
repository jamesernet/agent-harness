---
type: Concept
title: Git backstop
description: The Git pre-commit hook that applies the branch rule to every committer, and why it can warn where a gate can ask.
tags: [guardrails, git-hooks]
generated: { by: process:codex-portable-setup, at: 2026-12-29T12:30:56Z }
status: draft
sources:
  - id: registry
    resource: https://github.com/jamesernet/agent-harness/blob/b025e6fdfb516399c3771c9523467f724560b088/bin/install-git-hooks.sh
    title: "Registry-only Git-hook refresh"
  - id: hook
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/git-hooks/pre-commit
    title: "Git pre-commit backstop"
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/operations.md
    title: "Operations reference, Release"
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/docs/repository-policy.md
    title: "Repository policy reference"
  - id: bootstrap
    resource: https://github.com/jamesernet/agent-harness/blob/6a8053c62fa916d92d022070c2f2c86d34f89a57/bin/bootstrap.sh
    title: "Installer, this checkout's Git hooks"
---

# Git backstop

The backstop is a Git `pre-commit` hook installed into a repository by
`bin/install-git-hooks.sh`. Git runs it on every commit, so it applies to a
person, to Claude, to Codex and to a script alike.[^hook]

It resolves the same branch policy as the branch [gate](gates.md), so one
setting governs every committer. It maps the values differently, and says why: a
Git hook cannot prompt, so `ask` and `remind` both become a warning that lets
the commit through, and only `deny` blocks.[^hook]

That mapping is about the branch check only. Two later steps can still stop a
commit under any policy: the hook scans staged changes for secrets when
`gitleaks` is installed and blocks on a finding, then hands over to
`pre-commit.local`, where a repository's own hook is kept and may fail the
commit itself.[^hook]

In the agent-harness checkout, `agent-harness install` fills that slot with
the fast checks and adds a `pre-push` hook that runs the full test suite once
per push, unless another hook already holds the slot. It also sets an SSH
keepalive so the push outlasts the suite, unless an SSH command is already
set.[^bootstrap]

The installed copy lives in `.git/`, which is never cloned. A release that
changes the hook leaves every repository's copy behind until
`bin/install-git-hooks.sh` is run again.[^ops] With no arguments it refreshes
only global `llmctx.repo` registrations, including private includes; an empty
registry refreshes none. An explicit repository argument needs no registration.[^registry]
A repository that sets
`core.hooksPath` has handed that seam to another framework, and `agent-harness repo diff`
reports whether the branch policy is enforced there at all.[^policy]

[^hook]: Git pre-commit backstop, `bin/git-hooks/pre-commit`.
[^ops]: Operations reference, Release, `docs/operations.md`.
[^policy]: Repository policy reference, `docs/repository-policy.md`.
[^bootstrap]: Installer, this checkout's Git hooks, `bin/bootstrap.sh`.

[^registry]: Registered Git-hook refresh targets, `bin/install-git-hooks.sh`.
