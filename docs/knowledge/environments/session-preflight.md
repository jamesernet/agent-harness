---
type: Concept
title: Session preflight
description: The check, at the start of a session, that the AWS environment matches what the bound work context allows.
tags: [environments, aws, guardrails]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: lib
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/lib/context-session.sh
    title: "Session check library"
  - id: cmd
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/env-session.sh
    title: "Session preflight command"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "README, Provider accounts"
---

# Session preflight

When a session opens in a directory bound to a
[work-context file](work-context-file.md), the AWS variables in its environment
are compared with what that work context allows.[^lib]

It looks for three things: an AWS profile variable that names something other
than the declared read-only AWS profile, credential variables that would
override selection by profile, and a configuration file path pointing somewhere
unusual. Only variable names are reported, never values. A directory with no
binding is not judged.[^lib]

In every directory, bound or not, it also names environment variables whose
names look like a production credential: `LIVE`, `PROD` or `PRODUCTION` as a
whole underscore-separated part, in any case. That is R10's notice. It reads
names only, so a live key under an ordinary name goes unnoticed, and it does
not change `agent-harness env session`'s exit status.[^lib]

The same library is reached two ways. In Claude Code it is a
[notice](../guardrails/notices.md), which tells the person and the agent and
cannot block. From Codex or a shell it is `agent-harness env session`, which returns
non-zero on an AWS finding.[^cmd]

It opens no credential file and calls no AWS command.[^lib] It does not verify
permissions and is not a substitute for isolating credentials on the machine,
which is `workstation`'s job.[^readme]

[^lib]: Session check library, `bin/lib/context-session.sh`.
[^cmd]: Session preflight command, `bin/env-session.sh`.
[^readme]: README, Provider accounts, `README.md`.
