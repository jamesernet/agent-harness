---
type: Concept
title: Gates
description: The four Claude hooks and the one Codex hook that run before a tool call and can refuse it, and what each one judges.
tags: [guardrails, claude-hooks, codex-hooks]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-16T05:00:00Z }
status: draft
sources:
  - id: adr4
    resource: https://github.com/jamesernet/agent-harness/issues/89
    title: "ADR-004, outward actions need a grant"
  - id: grants
    resource: https://github.com/jamesernet/agent-harness/issues/211
    title: "A grant on a protected branch never expires, so the outward gate should not count one there"
  - id: settings
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/claude/settings.json
    title: "Managed Claude settings"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "README, Provider accounts and Repository policy"
  - id: retired
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/claude-hooks/retired.conf
    title: "Retired hook names"
  - id: account
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/claude-hooks/account-gate.sh
    title: "Account gate"
  - id: invalid-irreversible
    resource: https://github.com/jamesernet/agent-harness/issues/255
    title: "Invalid irreversible policy values ask instead of disabling the gate"
  - id: expanded
    resource: https://github.com/jamesernet/agent-harness/issues/210
    title: "Additional GitHub writes after the pinned hook revision"
  - id: outward
    resource: https://github.com/jamesernet/agent-harness/blob/69a052eaebca33f0fd70592fd2b6508dc55e3073/bin/claude-hooks/outward-gate.sh
    title: "Outward gate, header"
  - id: codex
    resource: https://github.com/jamesernet/agent-harness/issues/239
    title: "R8 in Codex: refuse only what cannot be undone"
  - id: native-approval
    resource: https://github.com/jamesernet/agent-harness/blob/52fcf1456b1f2d1bff5ef7640da340ae2c7d9a4b/bin/build-adapters.sh
    title: "Native approval availability follows the approval policy"
  - id: branch-keys
    resource: https://github.com/jamesernet/agent-harness/issues/323
    title: "A bad value in an unrelated policy key switches off the branch gate and the git backstop"
---

# Gates

A gate is a Claude `PreToolUse` hook: it runs before a tool call and can refuse
it. The scripts are in `bin/claude-hooks/` and `claude/settings.json`
registers them.[^settings] There are four: the fourth was added by ADR-004,
after the commit that source is pinned at.[^adr4]

| Gate | Runs before | Judges |
|---|---|---|
| `branch-gate.sh` | edits, writes and shell commands | whether the work is on a protected branch |
| `account-gate.sh` | edits, writes and shell commands | whether this path is routed to another account |
| `irreversible-gate.sh` | shell commands | whether the command destroys something |
| `outward-gate.sh` | shell commands, and edits and writes | whether a push or a GitHub write is covered by a grant |

The branch gate obeys the `branchPolicy` setting, one of `off`, `remind`, `ask`
or `deny`.[^readme]

The account gate reads routes declared in global Git configuration. A write
under a routed path from any other account is refused at the first tool call.
An unrouted path is nobody's business. It is not a billing boundary: by the time
it fires, the session is already open on the wrong login.[^readme]

The irreversible gate judges the action, not the branch: force push, hard reset,
history rewrite, force or remote branch deletion, and a recursive delete that
reaches outside the repository. Its default is `ask` in every repository, and
`remind` is treated as `ask`, because warning once and then allowing every
destructive command protects nothing.[^readme] The gate has no rule for
`worktree.sh`; `bin/worktree.sh sweep` deletes nothing and prints, for each
branch a merged pull request left behind, a leased `git push` line that deletes
it, and the gate asks when that line is run unless `irreversiblePolicy` is
`off`.

The outward gate judges what leaves the machine: `git push`,
`gh pr create|comment|edit|review|ready|close|merge|reopen|lock|unlock|update-branch|revert`,
`gh issue create|comment|edit|close|reopen|lock|unlock|pin|unpin|delete|transfer|develop`, and a `gh api` call that writes.
Other `gh` writes, such as `gh release create` and `gh repo delete`, are not
judged.[^outward][^expanded] It allows a command it judges
silently when the branch's local Git configuration holds a grant for it, under
`branch.<branch>.llmctxGrant`: `push`, `pr:new`, `pr:N`, `issue:N` or
`merge:N`. Where no grant covers the action it obeys `outwardPolicy`, `ask` by
default. Writing a grant asks under every policy but `off`, because that prompt
is the owner's approval, and so does an edit or a write to a repository's
`.git/config`.[^adr4][^outward] A `git config` write that lowers `branchPolicy` or
`irreversiblePolicy` asks too, directly or through `llmctx.profile`, which sets the
built-in `branchPolicy`; a write to the repository's own config that keeps or raises
the value in effect is silent.[^outward]

No grant counts on a protected branch. A grant is removed only with its branch,
and a protected branch is never deleted, so every action the outward gate judges
there obeys `outwardPolicy` whatever the branch holds. The protected branches
are the ones the branch gate reads.[^grants]

The first three gates fail open. When one cannot decide, because a tool it needs
is missing, a library is missing or the policy does not resolve, it allows the
call; the account gate says so in its header, and says the branch gate does the
same.[^account] For the branch gate the policy is the keys that decide the branch
rule and no others, so an invalid value in a key it does not read does not make
it allow; [Policy resolution](policy-resolution.md) names
them.[^branch-keys] An invalid effective `irreversiblePolicy` is a known configuration
error rather than an execution failure: covered actions ask and name the bad
value and source.[^invalid-irreversible] The outward gate fails the other way
on the commands it covers:
what it cannot read counts as no grant, so the command obeys `outwardPolicy`: it
asks under `ask` and is refused under `deny`.[^adr4][^outward] The account gate
can also be suspended on purpose with a marker file in the account
directory.[^readme] A gate is a strong default, not a guarantee.

Codex has one gate, `bin/codex-hooks/codex-gate.sh`, installed into each
Codex account's `hooks/` and registered in its `hooks.json`. This hook cannot
request approval, so it refuses where the irreversible gate would ask: it runs
that gate on the same command, under the same `irreversiblePolicy`. Native Codex
sandbox rules still apply; native approval prompts are available only when its
approval policy permits them.[^native-approval] It also refuses a
`git push` to a protected branch, and no policy or grant lets that through. It
does not judge outward writes. Codex runs it only after the owner has trusted it
in `/hooks`, and a hook that errors or times out lets the command
run.[^codex]

The hook files were renamed in 2026-11. `bin/claude-hooks/retired.conf` lists
each old name with its successor, so an install drops the old registration
and does not leave it running beside the new one.[^retired]

The values the gates obey come from [Policy resolution](policy-resolution.md).
What no gate looks at is in [What is not checked](not-checked.md).

[^settings]: Managed Claude settings, `claude/settings.json`.
[^adr4]: ADR-004, outward actions need a grant, issue 89.
[^grants]: A grant on a protected branch never expires, issue 211.
[^readme]: README, Provider accounts and Repository policy, `README.md`.
[^retired]: Retired hook names, `bin/claude-hooks/retired.conf`.
[^account]: Account gate, `bin/claude-hooks/account-gate.sh`.
[^outward]: Outward gate, header, `bin/claude-hooks/outward-gate.sh`.

[^expanded]: Additional GitHub writes, issue 210.

[^invalid-irreversible]: Invalid irreversible policy values, issue 255.

[^codex]: R8 in Codex, issue 239, and the header of `bin/codex-hooks/codex-gate.sh`.

[^branch-keys]: A bad value in an unrelated policy key, issue 323.

[^native-approval]: The Codex adapter states the native approval-policy condition.
