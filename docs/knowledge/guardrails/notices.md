---
type: Concept
title: Notices
description: The two Claude hooks that run when a session opens and can warn but never refuse.
tags: [guardrails, claude-hooks]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: settings
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/claude/settings.json
    title: "Managed Claude settings"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "README, Provider accounts"
  - id: session
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/env-session.sh
    title: "Session preflight for a shell or Codex"
---

# Notices

A notice is a Claude `SessionStart` hook. It runs once, before the first prompt,
and its message reaches both the person and the agent. It cannot refuse
anything.[^readme] Two are registered.[^settings]

- **`account-notice.sh`** reads the same account routes as the account
  [gate](gates.md). When the session's directory is routed to a different
  account it says so at once, with the fix. The gate is still what
  refuses.[^readme]
- **`environment-notice.sh`** compares the AWS profile variables in the
  environment with the read-only AWS profile the bound
  [work context](../language/work-context.md) declares, and notices ambient
  credentials that could override it. In any directory, bound or not, it also
  names variables whose names look like production credentials, such as
  `STRIPE_LIVE_KEY`, for R10. Only variable names are reported.[^readme] It also
  names, in one line, a `branchPolicy` or `irreversiblePolicy` that Git config
  has set below the committed policy and profile default.[^session]

For Codex, a shell, or any caller without a SessionStart notice, `agent-harness env session` runs the
same checks and returns non-zero on an AWS finding (a production-shaped name
is printed but does not change the status; a lowered guard is named the same
way); `bin/env-session.sh` is the authority for what it checks.[^session]

These checks never call AWS, resolve a secret or change the environment.[^readme]
See [Session preflight](../environments/session-preflight.md).

[^settings]: Managed Claude settings, `claude/settings.json`.
[^readme]: README, Provider accounts, `README.md`.
[^session]: Session preflight for a shell or Codex, `bin/env-session.sh`.
