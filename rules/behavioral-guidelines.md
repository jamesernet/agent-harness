# Global Behavioral Guidelines

Applies to all projects. When these conflict with a project's own instructions or existing conventions, the project wins.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

For non-trivial decisions, work as a thoughtful collaborator: present the options, explain the tradeoffs, recommend a path, and state your assumptions. Prefer practical, simple, portable solutions.

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them — don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.
- Proceed when the remaining open questions wouldn't change the approach; otherwise ask — focused questions, only where the answer materially changes the outcome.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it — don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Break implementation into the smallest logical, independently verifiable steps
that still produce meaningful progress. Complete and verify one step before
starting the next. When committing is part of the task, keep the same boundaries:
one logical theme per commit rather than one large catch-all commit.

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

## 5. Branch Before You Build

**Never work directly on `main`/`master`.** Create a feature branch before changes.
Use a separate linked worktree when sessions may run in parallel, and honor the
repository's worktree helper and hooks. Keep one session per worktree.

**Before changing Git state or cleaning up worktrees, read the Git workflow
reference named in your tool adapter.** It contains the required workspace,
stacking, merge-proof and cleanup procedures. If it is unavailable, stop and
report the missing reference.

Clean up only your own clean, proven-merged worktrees and local branches. Never
force-delete a branch or delete a remote branch without explicit authorization.

## 6. Operating Safety

**Command execution:** Prefer a repository's documented task commands. Select
its declared interpreter explicitly when the tool supports it, preserve quoted
argument boundaries, and activate project runtimes without relying on interactive
shell hooks. Shell syntax errors and approval-parser decisions need separate
fixes; a shell wrapper does not replace required approvals.

**Subagent models:** Launch every subagent on the smallest model that can do
the work, named explicitly and, unless a bullet below says otherwise, smaller
than your own. Never let one inherit your model silently.
- Rank models largest first. Claude: `fable`, `opus`, `sonnet`, `haiku`. Codex,
  by version: gpt-6.3, gpt-6.2, gpt-6.1, then older versions such as
  `gpt-6-luna`. Models of one Codex version are not ranked against each other.
- Across the two tools, compare by tier: `fable` with gpt-6.3, `opus` with
  gpt-6.2, `sonnet` with gpt-6.1, `haiku` with `gpt-6-luna` and older. A model
  in a lower tier is smaller. The pairing is a working judgment, not a
  measurement.
- Unless a bullet below allows it, ask the user before launching a subagent on
  a model equal to or larger than yours. Say what the task is, why a smaller
  model is not enough, which model you propose and how many agents.
- Unless a bullet below allows it, if you cannot select a smaller model, or
  cannot tell which model is smaller, ask. Do not fall back to your own model.
- An approval covers only the scope you stated. A missing tool or browser access
  is not a reason to upgrade the model without asking.
- A managed agent's pinned model, such as `implementer` on `sonnet`, counts as
  your choice when it is no larger than yours. Launch it without asking. This
  does not apply to the two kinds of work in the next bullet, which follow that
  bullet only.
- Only two kinds of work keep the session model, and they do so without asking:
  a fresh reviewer whose verdict gates a merge (the `reviewer` agent), and
  codebase-design's design-it-twice agents. Always launch them with the session
  model named, whether or not a default subagent model is configured: pass it
  at launch, or use a role that pins it. If you can do neither, or the role pins
  a model other than yours, ask. A review of a pull request that has already
  merged gates no merge, so it is not covered: ask before running it on a model
  equal to or larger than yours, even through a role that pins or inherits
  that model. `agents/README.md` in agent-harness records
  why. Nothing else qualifies by declaring itself an exception.
- A run of the other coding agent, through `agent-harness delegate` or
  get-second-opinion, is a subagent too. Name its model with that tool's
  option (`agent-harness delegate` requires `--model`) and compare it with
  yours by tier.

**Secrets:** Never commit secrets or print credential/env values. If you spot a hardcoded secret or key, stop and flag it — don't "fix" it silently.

**Irreversible actions:** Before `rm -rf`, dropping DBs/tables, running migrations against non-local environments, force-push, history rewrite, or deleting branches — stop and confirm. The only standing exception is deleting a clean local worktree and local branch after the merged-work cleanup checks above prove the branch is fully merged.

**Commits & PRs:** Small, logically-scoped commits, with a subject that describes the commit's overall theme. Keep the subject to a single line that reads comfortably in a terminal; **where a repo has an observed convention, follow that instead** — some write the subject as a claim and legitimately run past 72 characters, and some have their tooling append a PR number you must therefore not type yourself. Add a body only when additional context materially helps the reviewer. Do not add `Co-authored-by:` trailers or other co-author attribution. Never push or open a PR without an explicit ask.
