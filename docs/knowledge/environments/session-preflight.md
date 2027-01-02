---
type: Concept
title: Session preflight
description: The check, at the start of a session, that the AWS environment matches what the bound work context allows.
tags: [environments, aws, guardrails]
generated: { by: "process:codex", at: 2026-12-22T09:43:36Z }
status: draft
sources:
  - id: builder
    resource: https://github.com/jamesernet/agent-harness/blob/1874fa634ce56557af51b866c09236b85a7d51db/bin/build-adapters.sh
    title: "Adapter and hook builder"
  - id: lib
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/lib/context-session.sh
    title: "Session check library"
  - id: loader
    resource: https://github.com/jamesernet/agent-harness/blob/e335b7beb14b0b83e388759d86c3b59f6c03dc5f/bin/lib/context-policy.sh
    title: "Work-context loader"
  - id: cmd
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/env-session.sh
    title: "Session preflight command"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Provider accounts, now in the operations reference"
---

# Session preflight

When a session opens in a directory bound to a
[work-context file](work-context-file.md), the AWS variables in its environment
are compared with what that work context allows.[^lib]

Among what it looks for: an AWS profile variable that names something other
than the declared read-only AWS profile, credential variables that would
override selection by profile, and a configuration file path pointing somewhere
unusual. Only variable names are reported, never values. A directory with no
binding is not judged. A binding that cannot be read, including an
`:(optional)` path to a missing file, is not a missing binding: the check
stops and `env session` exits non-zero.[^loader][^cmd]

In every directory, bound or not, it also names environment variables whose
names look like a production credential: `LIVE`, `PROD` or `PRODUCTION` as a
whole underscore-separated part, in any case. That is R10's notice. It reads
names only, so a live key under an ordinary name goes unnoticed, and it does
not change `agent-harness env session`'s exit status.[^lib]

The same library backs the startup [notice](../guardrails/notices.md) in
Claude Code and trusted Codex installations. The notice cannot enforce
isolation.[^builder] The explicit `agent-harness env session` command also
works from Codex or a shell and returns non-zero on an AWS finding. It remains
the fallback when a startup hook is unavailable.[^cmd]

It opens no credential file and calls no AWS command.[^lib] It does not verify
permissions and is not a substitute for isolating credentials on the machine,
which is `workstation`'s job.[^readme]

[^lib]: Session check library, `bin/lib/context-session.sh`.
[^loader]: Work-context loader, `bin/lib/context-policy.sh`.
[^cmd]: Session preflight command, `bin/env-session.sh`.
[^readme]: Original README, Provider accounts; now in `docs/operations.md`, Provider accounts.
[^builder]: Adapter and hook builder, `bin/build-adapters.sh`.
