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
    title: "Original README, Provider accounts and Repository policy, now in the operations reference"
  - id: retired
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/claude-hooks/retired.conf
    title: "Retired hook names"
  - id: account
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/claude-hooks/account-gate.sh
    title: "Account gate"
  - id: invalid-irreversible
    resource: https://github.com/jamesernet/agent-harness/issues/255
    title: "Invalid irreversible policy values ask instead of disabling the gate"
  - id: holds
    resource: https://github.com/jamesernet/agent-harness/issues/428
    title: "The outward gate's merge prompt does not show a DO-NOT-MERGE verdict or merge hold standing on the pull request"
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
  - id: backstop
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/bin/git-hooks/pre-commit
    title: "Git pre-commit backstop"
  - id: local-checks
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/bin/git-hooks/pre-commit-local.agent-harness
    title: "This repository's own pre-commit checks"
  - id: push-checks
    resource: https://github.com/jamesernet/agent-harness/issues/500
    title: "Issue 500: the full suite runs once per push, from a pre-push hook"
  - id: ci
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/.github/workflows/ci.yml
    title: "CI workflow, the required ci job"
  - id: principles
    resource: https://github.com/jamesernet/agent-harness/blob/d7dce78361e73205e1ea1e85fff341a0938e717a/docs/agentic-operating-principles.md
    title: "Agentic Operating Principles, R1, R2 and R4"
  - id: protection
    resource: https://github.com/jamesernet/agent-harness/issues/436
    title: "Branch protection on main requires a pull request"
  - id: adapter
    resource: https://github.com/jamesernet/agent-harness/blob/449462520674e67b41c23a82d047422eb35ac238/bin/build-adapters.sh
    title: "Adapter builder, the Claude outward-gate paragraph"
---

# Gates

A gate is a Claude `PreToolUse` hook: it runs before a tool call and can refuse
it. The scripts are in `bin/claude-hooks/` and `claude/settings.json`
registers them.[^settings] There are four: the fourth was added by ADR-004,
after the commit that source is pinned at.[^adr4]

| Gate | Runs before | Judges |
|---|---|---|
| `branch-gate.sh` | edits, writes and shell commands | whether the work is on a protected branch |
| `account-gate.sh` | edits, writes, reads (Read, Grep, Glob) and shell commands | whether this path is routed to another account |
| `irreversible-gate.sh` | shell commands | whether the command destroys something |
| `outward-gate.sh` | shell commands, and edits and writes | whether a push or a GitHub write is covered by a grant |

The branch gate obeys the `branchPolicy` setting, one of `off`, `remind`, `ask`
or `deny`.[^readme]

The account gate reads routes declared in global Git configuration. A read or
a write under a routed path from any other account is refused at the first tool
call.[^account] Some reads still pass: a Bash read by absolute path from outside
the routed tree, a Grep or Glob whose search starts in an unrouted directory
above a routed tree, and a tool the gate does not match, such as WebFetch.
`docs/operations.md` lists them all.[^readme] An unrouted
path is nobody's business. It is not a billing boundary: by the time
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

The generated Claude adapter carries this gate's operating rules, but names the
judged writes only as a set and points at the repository policy reference for the
list given above.[^adapter]

Before a `gh pr merge` the outward gate also reads the pull request's comments
for merge holds, by the rules of `review-merge-queue` step 1. A hold that stands
makes the merge ask even where a `merge:N` grant covers it, and the prompt
quotes each hold line with its `Agent:` line and its comment's address. A read
that fails or takes longer than about five seconds asks too, and says the pull
request was not checked. Under `outwardPolicy` `off` no read is made. The gate
parses no verdict prose: it sees a `DO-NOT-MERGE` only through the hold line
its comment carries.[^holds]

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
that gate on the same command, under the same `irreversiblePolicy`. The one
exception is that gate's rule for a Git action it finds among a statement's
words rather than reading it as the command, as in `xargs git branch -D`: the
irreversible gate asks there, and the Codex gate leaves it alone, so as not to
refuse a command that only names one (issue 413). Native Codex
sandbox rules still apply; native approval prompts are available only when its
approval policy permits them.[^native-approval] It also refuses a
`git push` to a protected branch, and no policy or grant lets that through. It
does not judge outward writes. Codex runs it only after the owner has trusted it
in `/hooks`, and a hook that errors or times out lets the command
run.[^codex]

A gate is the first of several checks a change passes on its way to `main` in
this repository. The diagram puts them in order and says what each can do. The
Git pre-commit backstop runs for any committer, agent or person, and chains to
this repository's own checks.[^backstop][^local-checks] Here, a pre-push hook
then runs the full test suite before a push leaves the machine; the diagram does
not show it.[^push-checks] The required `ci` check
needs every CI job to pass.[^ci] Branch protection on `main` requires a pull
request, administrators included, and takes it only when its `ci` check passed,
with linear history and resolved conversations.[^protection] It requires no
approving review, so the outward gate's question before `gh pr merge` is where
the owner's yes is given.[^principles]

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    accTitle: The checks a change passes on its way to main in agent-harness, in order
    accDescr: An edit, a write or a shell command that a Claude Code session makes is first judged by the Claude gates: the branch, account and outward gates judge edits, writes and shell commands, and the irreversible gate judges shell commands only. Each allows, warns, asks or refuses according to its policy. A git commit then runs the Git pre-commit backstop, which refuses a commit where gitleaks finds a secret or this repository's own checks fail, and refuses a commit on a protected branch only under the deny policy. The push and the pull request are judged by the outward gate, which by default asks unless a grant covers them. The required ci check runs on the pull request. When it is green, gh pr merge is judged by the outward gate again, which by default asks unless a merge grant covers it, so the owner's yes is the merge decision. GitHub branch protection on main then accepts only a pull request whose ci check passed, with linear history and resolved conversations, refuses a force push or a deletion of main, and applies to administrators too. It requires a pull request, so it refuses a direct push to main.
    T["Agent's tool call<br/>an edit, a write or a shell command"]
    G["Claude gates<br/>branch · account · outward; irreversible on shell<br/>allow, warn, ask or refuse, by policy"]
    B["Git pre-commit backstop, on every commit<br/>refuses for a secret or a failing check;<br/>on a protected branch only under deny"]
    C["Required check: ci<br/>on the pull request"]
    R["gh pr merge<br/>the outward gate asks by default<br/>unless a merge grant covers it"]
    H["GitHub branch protection on main<br/>requires a pull request whose ci passed;<br/>refuses a force push or a deletion"]
    M["main"]
    T -->|"Judged before it runs"| G
    G -->|"git commit"| B
    B -->|"Push and PR, judged by<br/>the outward gate"| C
    C -->|"Green"| R
    R -->|"Owner's yes"| H
    H -->|"Merged"| M
```

*The checks as built, for a Claude Code session in this repository; draft, for
review, 27 Dec 2026. Baseline: `841fec1`, `claude/settings.json`,
`bin/git-hooks/pre-commit`, `bin/git-hooks/pre-commit-local.agent-harness` and
`.github/workflows/ci.yml`; branch protection and rulesets read through the
GitHub API on the same day. Re-checked at `4718b86` after #795 split the macOS tests between two jobs and #808 renamed a step: the `ci` job still needs every job, so no node changes. Re-checked at `46e344a` after #802 added a README quick-start step to the existing `portable` job, on tags and manual runs only: `ci` still needs every job, so no node changes. Re-checked at `b8ab8c7` after #806 made the account gate judge Read, Grep and Glob too: the diagram follows a change on its way to `main`, which a read does not make, and the gate node still names the account gate, so no node changes. Re-checked at `d643613` after #830 added MultiEdit to the account gate's matcher in `claude/settings.json`: a MultiEdit is an edit, which the gate node already says the account gate judges, so no node changes. Re-checked at `841fec1` after #846 added MultiEdit to the branch gate's matcher in `claude/settings.json`: the accDescr already says the branch gate judges edits, and a MultiEdit is one, so no node changes. Every edge is a process step and every edge is
established. Mermaid draws one arrowhead style. "Asks" is the default `ask`
policy; under `deny` a gate refuses instead, and under `off` it stays silent.
The secret scan runs only where gitleaks is installed. Not shown: a standing
merge hold, which makes a granted merge ask; the Codex gate, which refuses instead of asking, and the gates' fail-open cases above.
Rendered with Mermaid in Chrome at its natural width of 414 px; not yet looked
at on GitHub.*

The hook files were renamed in 2026-11. `bin/claude-hooks/retired.conf` lists
each old name with its successor, so an install drops the old registration
and does not leave it running beside the new one.[^retired]

The values the gates obey come from [Policy resolution](policy-resolution.md).
What no gate looks at is in [What is not checked](not-checked.md).

[^settings]: Managed Claude settings, `claude/settings.json`.
[^adr4]: ADR-004, outward actions need a grant, issue 89.
[^grants]: A grant on a protected branch never expires, issue 211.
[^readme]: Original README, Provider accounts and Repository policy; now in `docs/operations.md`, Provider accounts and Repository policy.
[^retired]: Retired hook names, `bin/claude-hooks/retired.conf`.
[^account]: Account gate, `bin/claude-hooks/account-gate.sh`.
[^outward]: Outward gate, header, `bin/claude-hooks/outward-gate.sh`.
[^holds]: The merge prompt shows a standing merge hold, issue 428.

[^expanded]: Additional GitHub writes, issue 210.

[^invalid-irreversible]: Invalid irreversible policy values, issue 255.

[^codex]: R8 in Codex, issue 239, and the header of `bin/codex-hooks/codex-gate.sh`.

[^branch-keys]: A bad value in an unrelated policy key, issue 323.

[^backstop]: Git pre-commit backstop, `bin/git-hooks/pre-commit`.

[^local-checks]: This repository's own pre-commit checks, `bin/git-hooks/pre-commit-local.agent-harness`.

[^push-checks]: This repository's own pre-push checks, `bin/git-hooks/pre-push-local.agent-harness`.

[^ci]: CI workflow, the required `ci` job, `.github/workflows/ci.yml`.

[^principles]: Agentic Operating Principles, R1, R2 and R4, `docs/agentic-operating-principles.md`, and their status, `docs/operating-rules-status.md`.

[^protection]: Branch protection on `main` requires a pull request, issue 436.

[^native-approval]: The Codex adapter states the native approval-policy condition.

[^adapter]: The Claude adapter's outward-gate paragraph, rendered by `bin/build-adapters.sh`.
