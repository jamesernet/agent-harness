# Security policy

## Reporting a vulnerability

[Report privately on GitHub](https://github.com/jamesernet/agent-harness/security/advisories/new).
If GitHub reporting is unavailable, use the
[encrypted contact method](https://jamesernet.com/contact/).

Keep suspected vulnerabilities, exposed credentials and unsafe agent
instructions out of public issues, pull requests and comments. Even in a
private report, omit live credentials, client data and unredacted logs.

Include the affected release or commit, the trust boundary crossed, the
impact and the smallest example you can safely reproduce with dummy data.

## Supported versions

Security fixes land on `main` and ship in the next tagged release. Pin
workstation automation to a tested [release tag](README.md#quick-start).

## Scope

Report failed controls and bypasses privately. These areas are in scope.

- Installation scripts, generated agent settings, tool hooks and repository
  policy enforcement.
- Agent and skill instructions that invoke tools, their dependencies and
  third-party content pinned in `vendor.lock.json`.
- Delegation to Claude Code or Codex through `agent-harness delegate` and the
  Claude message relay in `agent-harness msg`.

The [operations guide](docs/operations.md#safe-multi-agent-work) describes the
delegation sandboxes, protections for Git metadata, Codex network restrictions
and the relay's tool and spending limits.

## What the checks cover

The [publication boundary](docs/publication-boundary.md) explains what must
stay private. The [security standard](standards/security.md) guides changes
that cross trust boundaries. The [operating rules status](docs/operating-rules-status.md)
shows which rules tools enforce and where they rely on instructions.

Even if `doctor` and `env check` pass, verify the active cloud identity, target
and permissions independently before deploying. Neither check authorizes a
deployment.
