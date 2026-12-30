---
name: delegate-to-other-agent
description: Hand one well-bounded slice of a ticket you have claimed to the other coding agent on this machine (Codex from Claude Code, Claude Code from Codex), in a worktree of its own, through `agent-harness delegate`; then verify its report and diff and land the work under your own gates. Use when the user asks to delegate to, hand off to, or spin up Codex or Claude as a worker or subagent, or when an orchestrator wants the other agent to implement a slice in parallel. Not for a second opinion (get-second-opinion), not for messaging a running session (agent-harness msg), and not for passing a whole ticket to another session to own (a handoff on the ticket).
---

# Delegate a slice to the other agent

You stay the owner. The child writes code in a worktree of its own. Its sandbox blocks the network and the repository's `.git`, so it cannot push, commit, stage or move a branch. It also may not delegate again. Its work comes back to you as a patch. You read the patch, apply it in a worktree of your own, and commit and publish it under your own gates. You run nothing in the child's worktree. This skill covers what to do on each side of `agent-harness delegate`.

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
agent-harness delegate codex <worktree> <brief-file> --model <model> [--timeout <seconds>]
agent-harness delegate claude <worktree> <brief-file> --model <model> [--budget <usd>] [--timeout <seconds>]
```

`--model` is required, so the child never runs on its account's default. Pass the smallest model that can do the slice, in a lower tier than yours: the global Subagent models rule pairs the two tools' models by tier. From an `opus` session the largest you may pick without asking is a gpt-6.1 model such as `gpt-6.1-sol` for a Codex child; from a gpt-6.2 session, `sonnet` for a Claude child. A smaller one, such as `gpt-6-luna` or `haiku`, is better when it can do the slice. Ask the user before a model in your tier or above.

A model run with `--local` is outside Claude and Codex, so it has a tier only where this machine declares one. Before delegating to it, run `agent-harness models check <model> --session <your model>` in the repository and follow its verdict: `run` goes ahead, `ask` asks the user, `refuse` stops. `delegate` repeats the work-context part of that check and refuses what it refuses, since it cannot ask.

Run it from your own checkout, in the background where your tools allow, since a child can take many minutes. It stops the child after an hour unless `--timeout` says otherwise.

- **From Codex:** run it outside Codex's sandbox, and approve it when Codex asks. Inside the sandbox, `claude` cannot reach its sign-in.
- **A login routed by direnv:** prefix the command with `direnv exec .`.

The report is printed as JSON on stdout. The child's changes are written as a patch to `<worktree>.patch`, and the files it changes are listed on stderr. Files git ignores are not in the patch.

What each exit status means:

- **2:** refused before any child ran. Fix the cause, for example by giving the child a clean worktree. Do not work around it.
- **1:** the child failed, ran out of time, or gave no valid report. Or it changed the worktree's `.git` pointer or the git config, staged, committed, switched branch, or created a git repository of its own in the worktree. Read the message, then remove the child's worktree without running anything in it. A failed or refused run leaves no patch.
- **0:** there is a report to verify.

Never run the other CLI directly with a writable sandbox, `--dangerously-skip-permissions`, `--dangerously-bypass-approvals-and-sandbox`, `danger-full-access` or `bypassPermissions`. Those give the child more access than you have.

## 5. Verify

The report is the child's claim, not a result.

- **Compare the files.** The helper warns when `files_changed` and the patch differ.
- **Read the whole patch** (`<worktree>.patch`) before you run anything with it. Running the checks, or committing where a hook runs tests, executes what the patch adds with your access, and your gates see only the outer command. Look for changes to test scripts, hooks, build files and anything those commands run. A binary file (`GIT binary patch`) cannot be read, so reject it unless the brief asked for it. Reject a new symlink too, unless you can see where it points and why. Check any mode change (`new mode 100755`), any `Subproject commit` line, and any change to `.gitattributes`, which decides how git treats files on later checkouts. The patch carries each file's real content: the helper builds it with every configured clean filter, such as git-lfs, switched off.
- **Read every open question.** A child that stopped short says so there.

Do not run anything in the child's worktree, not even `git status`: what it left there outside the patch has not been checked. If the work is wrong or incomplete, fix it yourself after applying it, or write a new brief for a new run in a fresh worktree.

## 6. Land it and record it

In a clean worktree of your own on the branch the work belongs to, apply the patch, then run the checks yourself:

```sh
git apply --index <worktree>.patch
```

A reported exit status of 0 is not a passing test until you have seen it pass. Commit there as you would your own work, and open the PR as usual; every gate applies to you.

Then remove the child's worktree (`git worktree remove --force <worktree>`, since it holds uncommitted files), its branch, and the patch file.

Comment on the ticket:

- what you delegated and to which agent;
- the branch the work landed on;
- what you verified and what you changed;
- the child's open questions.

End the comment with your own `Agent:` line, since the work is yours.
