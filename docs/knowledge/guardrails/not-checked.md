---
type: Concept
title: What is not checked
description: The actions no hook judges and the limits of the checks that exist, each left that way on purpose.
tags: [guardrails, limits]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/docs/repository-policy.md
    title: "Repository policy reference"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/README.md
    title: "README, Repository policy and Environments"
  - id: hook
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/bin/git-hooks/pre-commit
    title: "Git pre-commit backstop"
---

# What is not checked

A guard that is wrong on ordinary work gets switched off, and then it protects
nothing. Several things are left unchecked for that reason.[^readme]

**Actions no hook judges**[^policy]

- Dropping a database, or running a migration against a non-local environment.
  Neither can be recognised from a command string without guessing which
  connection string points where.
- `git rebase` and `git commit --amend`. They are the ordinary way to tidy a
  branch before review.
- Pushing, or opening a pull request, without being asked. The stage for that
  would be a `pre-push` hook, which this repository does not have.

**Limits of the checks that exist**

- A [notice](notices.md) cannot block. It informs.[^readme]
- The [Git backstop](git-backstop.md) cannot prompt, so `ask` and `remind`
  degrade to a warning there.[^hook]
- The account gate is not a billing boundary.[^readme]
- The environment checks verify that a declaration resolves on this machine.
  They do not prove IAM permissions, remove ambient credentials, constrain what
  an MCP server does, or authorise a deployment.[^readme]

The rules in `rules/` still ask an agent to stop and confirm before the
unchecked actions. The hooks are the part that does not depend on the agent
reading them. The checked actions are in [Gates](gates.md).

[^policy]: Repository policy reference, `docs/repository-policy.md`.
[^readme]: README, Repository policy and Environments, `README.md`.
[^hook]: Git pre-commit backstop, `bin/git-hooks/pre-commit`.
