---
type: Concept
title: Notices
description: Startup warnings in Claude Code and trusted Codex installations that inform the person and agent without enforcing isolation.
tags: [guardrails, hooks]
generated: { by: "process:codex", at: 2026-12-22T09:43:36Z }
status: draft
sources:
  - id: builder
    resource: https://github.com/jamesernet/agent-harness/blob/1874fa634ce56557af51b866c09236b85a7d51db/bin/build-adapters.sh
    title: "Adapter and hook builder"
  - id: settings
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/claude/settings.json
    title: "Managed Claude settings"
  - id: ops
    resource: https://github.com/jamesernet/agent-harness/blob/6a8053c62fa916d92d022070c2f2c86d34f89a57/docs/operations.md
    title: "Operations reference, Provider accounts"
  - id: session
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/env-session.sh
    title: "Session preflight for a shell or Codex"
---

# Notices

A notice is a `SessionStart` hook whose message reaches the person and agent.
The harness's notices inform; they do not enforce isolation. Claude Code
registers two notices, and Codex registers the shared environment notice,
which runs only when trusted and enabled.[^settings][^builder]

- **`account-notice.sh`** reads the same account routes as the account
  [gate](gates.md). When the session's directory is routed to a different
  account it says so at once, with the fix. The gate is still what
  refuses.[^ops]
- **`environment-notice.sh`** compares the AWS profile variables in the
  environment with the read-only AWS profile the bound
  [work context](../language/work-context.md) declares, and notices ambient
  credentials that could override it. In any directory, bound or not, it also
  names variables whose names look like production credentials, such as
  `STRIPE_LIVE_KEY`, for R10. Only variable names are reported.[^ops] It also
  names, in one line, a `branchPolicy` or `irreversiblePolicy` that Git config
  has set below the committed policy and profile default.[^session]

For a shell or any caller without an active startup notice, `agent-harness env session` runs the
same checks and returns non-zero on an AWS finding (a production-shaped name
is printed but does not change the status; a lowered guard is named the same
way); `bin/env-session.sh` is the authority for what it checks.[^session]

These checks never call AWS, resolve a secret or change the environment.[^ops]
See [Session preflight](../environments/session-preflight.md).

[^settings]: Managed Claude settings, `claude/settings.json`.
[^ops]: Operations reference, Provider accounts, `docs/operations.md`.
[^session]: Session preflight for a shell or Codex, `bin/env-session.sh`.
[^builder]: Adapter and hook builder, `bin/build-adapters.sh`.
