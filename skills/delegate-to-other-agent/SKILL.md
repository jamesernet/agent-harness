---
name: delegate-to-other-agent
description: Hand one well-bounded slice of a ticket you have claimed to the other coding agent on this machine (Codex from Claude Code, Claude Code from Codex), in a worktree of its own, through `agent-harness delegate`; then verify its report and diff and land the work under your own gates. Use when the user asks to delegate to, hand off to, or spin up Codex or Claude as a worker or subagent, or when an orchestrator wants the other agent to implement a slice in parallel. Not for a second opinion (get-second-opinion), not for messaging a running session (agent-harness msg), and not for passing a whole ticket to another session to own (a handoff on the ticket).
---

# Delegate a slice to the other agent

You stay the owner. The child writes code in a worktree of its own. Its sandbox blocks the network and the repository's `.git`, so it cannot push, commit, stage or move a branch. It also may not delegate again. The helper checks afterwards that it did none of those things. You read what it did, then commit and publish it under your own gates. This skill covers what to do on each side of `agent-harness delegate`.

## 1. Is this a slice to delegate

Delegate one piece of a ticket you have claimed, small enough to state as a brief with a "done means" list and checks to run. Do not delegate:

- a decision for the owner, or work that needs credentials or the network;
- a whole ticket, which is a handoff on the ticket, not a delegation;
- anything when you are a delegated child yourself. The helper refuses that, since `AGENT_HARNESS_DELEGATION_DEPTH` is set in a child.

If the other CLI is not on `PATH` (`command -v codex`, `command -v claude`), say so and stop. Do not install it.

## 2. Make the child's worktree

Give the child a worktree on a branch of its own, started from the commit it should build on:

```sh
worktree.sh new feature/<ticket>-<slice> <start-point>
```

The worktree must be clean, on an unprotected branch, and not your own checkout. The helper refuses anything else, and it refuses a repository with submodules.

## 3. Write the brief to a file

The brief is all the child knows. Include:

- the ticket URL and which slice of it this is;
- what to change, and which files or modules are in scope;
- what is already decided or ruled out, and where the repository's rules live;
- "done means": the result to reach, and the checks to run (test commands).

The helper adds the child's limits in front of the brief, so do not repeat them. It also asks the child for a report with a summary, the files changed, each check run with its exit status, and open questions.

## 4. Run it

```sh
agent-harness delegate codex <worktree> <brief-file>
agent-harness delegate claude <worktree> <brief-file> [--budget <usd>] [--timeout <seconds>]
```

Run it from your own checkout, in the background where your tools allow, since a child can take many minutes. It stops the child after an hour unless `--timeout` says otherwise.

- **From Codex:** run it outside Codex's sandbox, and approve it when Codex asks. Inside the sandbox, `claude` cannot reach its sign-in.
- **A login routed by direnv:** prefix the command with `direnv exec .`.

The report is printed as JSON on stdout, and the worktree's changes on stderr.

What each exit status means:

- **2:** refused before any child ran. Fix the cause, for example by giving the child a clean worktree. Do not work around it.
- **1:** the child failed, ran out of time, or gave no valid report. Or it changed the worktree's `.git` pointer or the git config, staged, committed, switched branch, or created a git repository of its own in the worktree. Read the message. After a `.git` or config change, run no git command in that worktree: remove it.
- **0:** there is a report to verify.

Never run the other CLI directly with a writable sandbox, `--dangerously-skip-permissions`, `--dangerously-bypass-approvals-and-sandbox`, `danger-full-access` or `bypassPermissions`. Those give the child more access than you have.

## 5. Verify

The report is the child's claim, not a result.

- **Compare the files.** The helper warns when `files_changed` and the worktree differ.
- **Read the whole diff before running anything:** `git -C <worktree> diff HEAD`, plus the untracked files. Running its checks, or committing where a hook runs tests, executes the child's code with your access, and your gates see only the outer command. Look for changes to test scripts, hooks, build files and anything those commands run.
- **Then run the checks yourself.** A reported exit status of 0 is not a passing test until you have seen it pass.
- **Read every open question.** A child that stopped short says so there.

If the work is wrong or incomplete, fix it yourself or write a new brief for a new run in a fresh worktree. Do not run a child a second time on top of its own work.

## 6. Land it and record it

Commit in the child's worktree as you would your own work, then:

- open that branch's PR, or bring the commits into your own branch;
- remove the worktree once it is merged.

Every gate applies to you as usual.

Comment on the ticket:

- what you delegated and to which agent;
- the branch;
- what you verified and what you changed;
- the child's open questions.

End the comment with your own `Agent:` line, since the work is yours.
