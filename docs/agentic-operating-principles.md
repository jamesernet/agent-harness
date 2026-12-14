# Agentic Operating Principles

Version 1.0 · last revised 2026-12-12

Telling an agent to be careful is better aim. A check that stops the action is a
lane. This page is the thesis behind agent-harness: seven principles, ten
operating rules, and, for each rule, what stops a breach today. In
agent-harness, two rules are enforced, two are gated for Claude Code, two are
partial, and four are declared. The gaps are listed as work.

**Bumpers, not better aim.** In bowling, bumpers do not make the throw; they
keep a bad one out of the gutter. Agents throw a lot of balls. The leverage is
in the lanes: checks that stop a bad change before it lands, so speed costs
less.

**Scope.** The setting in view is a web application built on payments, email,
analytics and an AI provider, plus the business's own data, in service of one
process. Each connection is a place where something breaks quietly. The aim is
to find and fix those breaks faster, and ship more with a small team.

The mechanisms named below are agent-harness's. A project that adopts these
rules names its own.

---

## Part I — Principles

**1. The system is the guardrail, not the prompt.**
A prompt states intent. A check stops the action. If a rule matters, put it
where it is hard to skip: a branch protection, a required CI check, a hook
that refuses the command. A guard that is wrong on ordinary work gets switched
off, so a gate must be precise before it is strict.

**2. Agent-agnostic by design.**
No workflow, rule or piece of context depends on one vendor, model or tool.
Instructions live in portable formats: `AGENTS.md`, plain Markdown rule files,
standard configuration. Vendor-specific files are thin adapters that point at
the canonical source, never a second source of truth. If we switched agents
tomorrow, the workflow should survive intact.

**3. Minimum viable context.**
An agent receives the context a task needs and no more. Context is layered
(global, organization, repository, task) and loaded on demand. Every
always-loaded line is a cost paid on every task, so it has to earn its place. A
pointer to a document beats a copy of it.

**4. Decisions are artifacts.**
Every meaningful choice leaves a trace a person can audit later: a decision
record, a pull request that explains why, an issue with its rationale. That
trace is what lets several agents work without reopening settled questions.

**5. Trust is earned through verification.**
Agent output is a claim, not a fact, until a test proves it. A failing test
defines done before the implementation exists. Green CI is the price of
admission to review, not a substitute for it.

**6. Separation of duties.**
The agent that writes a change never merges it. The goal is that authorship,
review and merge authority sit with different parties. Independent review is
not a bottleneck; it is what makes autonomous authorship safe.

**7. Humans move up the work tree.**
People own intent, priorities and judgment calls. Agents do the work inside
the checks. As the checks mature, people review decisions, not diffs.

---

## Part II — Operating rules

Each rule is stated so a reviewer can say yes or no. The status says whether a
machine can.

- **Enforced:** a check refuses the action.
- **Gated:** a check stops the action until the owner says yes.
- **Partial:** a check covers part of the rule.
- **Declared:** the rule is stated and reviewed for; nothing stops a breach.

A rule with no mechanism is a principle in disguise. Four of these ten still
are, and the status line says which.

**R1. All work flows through pull requests.**
No direct pushes to a protected branch.
*Enforced:* GitHub branch protection refuses a direct push, admins included,
and refuses a force push. Locally, the branch gate
(`bin/claude-hooks/branch-gate.sh`) and the Git pre-commit backstop
(`bin/git-hooks/pre-commit`) warn by default and refuse only where
`llmctx.branchPolicy` is `deny`.

**R2. No merge without green CI.**
Lint, the vendor check and the tests pass before a change merges. A project
that adopts this rule adds its own type checks.
*Enforced:* required status checks on the protected branch. Most of the same
checks run at commit time (`bin/git-hooks/pre-commit-local.agent-harness`).

**R3. Tests precede implementation.**
New behavior ships with a test that failed before the change and passes after.
A bug fix ships with a regression test that reproduces the bug.
*Partial:* the `tdd` and `diagnose-bugs` skills set the order, and review
checks it. No coverage gate refuses an untested change.

**R4. An agent does not merge its own pull request.**
*Gated for Claude Code:* an agent cannot merge until the owner says yes, either
once at the prompt or as a `merge:N` grant (`bin/claude-hooks/outward-gate.sh`). The
`reviewer` agent reads and never edits. GitHub does not yet require an
approving review, so nothing requires a second party to approve.

**R5. Every pull request traces to an issue.**
No orphan work. The issue tracker is the shared source of intent for people and
agents: the brief is the issue, and a handoff is a comment on it.
*Declared:* `rules/handoff-and-briefs.md`. Nothing checks a pull request body
for the link.

**R6. Decisions that would draw a "why?" get a decision record.**
Architecture choices, new dependencies, schema changes, and anything that
locks in a future option. Each repository's policy says where the records live:
here, an issue titled `ADR-NNN`; elsewhere, a file under `docs/adr/`. One home
per repository, never both.
*Declared:* the owner checks it at review.

**R7. Context is layered and never duplicated downward.**
Global files hold only universal rules, organization files hold organization
conventions, repository files hold repository specifics, and task context is
assembled per task. A rule lives in exactly one layer. A published copy is a
mirror of one source.
*Partial:* the mirror drift check (`bin/agent-harness publish sync --check`) and the
knowledge path check (`tests/knowledge-test.sh`) catch stale copies and dead
references. The `audit-docs-drift` skill audits the rest on request.

**R8. Destructive and outward actions stop and ask.**
Force pushes, hard resets and other history rewrites (rebase and amend
excepted), force or remote branch deletions, and recursive deletes outside the
repository need the owner's yes each time. A push or a pull request write asks
each time unless the branch holds a grant for it: the owner's yes for one
branch and one kind of action, which lasts as long as the branch. No grant
counts on a protected branch.
*Gated for Claude Code:* `bin/claude-hooks/irreversible-gate.sh` and the
outward gate, with grants held in `branch.<branch>.llmctxGrant`. *Declared* for
other agent tools, which rely on the rule text.

**R9. Each piece of work defines its metrics before agents join it.**
At minimum: cycle time, escaped defects, review turnaround, and the share of
agent pull requests a person had to fix. Without a baseline there is no way to
show an agent helped.
*Declared:* nothing checks or reviews for it yet.

**R10. Agents hold no production credentials for third-party services.**
Payments, email, analytics and AI providers are reached in test mode or with
keys scoped to the task. Moving money, messaging customers, or writing to
production data is a person's action.
*Declared:* a project's environment declaration records secrets by name only,
and the environment check confirms those names resolve. Neither limits what a
credential can do or removes one already present.

---

## Part III — Roadmap (declared, not yet implemented)

**RM1. Every rule moves one step toward Enforced.**
Each `Declared`, `Partial` and `Gated` rule above gets an issue that names the
check that would stop a breach, or records why none should exist.
*Done when:* every rule is `Enforced`, or carries a linked decision explaining
why it stays where it is. *Status:* issues not yet filed.

**RM2. Incident-to-fix automation.**
A pipeline from error monitoring, logs and designated support channels into
the agent workflow: a triage agent classifies and deduplicates, a reproduction
test is written, a fix pull request opens, and an independent review follows
R4. People see incidents as reviewed pull requests, not raw alerts.
*Done when:* an error reported in a monitored channel reaches a merged, tested
fix with no human writing code, and every step is traceable.

**RM3. Role agents with scoped context.**
Standing agents for perspectives such as UX, marketing, customer advocacy and
legal, each with its own context pack, taking part in triage or review. An item
flagged contentious needs sign-off from several roles; routine work skips this.
*Done when:* each role has a context pack and a defined vote weight, and one
triage cycle has completed with recorded votes.
*Started:* independent reviewers that advise and never merge (`agents/`), and a
multi-reviewer team template (`templates/teams/opinion-gallery`).

**RM4. Screens built from shared components.**
Semantic HTML, design tokens and intrinsic responsive layout, so a component
adapts to the viewport without per-breakpoint overrides, and an agent can read
and test the system.
*Done when:* a new screen can be composed from system components with no
viewport-specific overrides, and visual regression tests cover the core set.
*Started:* a deliverable standard for charts and diagrams
(`standards/visualization.md`) and reproducible viewport capture
(`skills/site-visual-baseline`).

---

## Part IV — Tensions to manage

- **Minimal context against agent autonomy.** Too little context and agents
  ask constantly or guess wrong; too much and every task pays for it.
  Resolution: assemble context per task, not bigger global files.
- **Automation against accountability.** Fixing production errors
  automatically is powerful and dangerous. Resolution: RM2 automates
  authorship, never merge authority.
- **Agent-agnosticism against leverage.** Vendor-specific features are
  sometimes better. Resolution: use them freely at the adapter layer, and never
  let them own canonical state. Where a gate exists for only one tool (R4, R8),
  say so rather than claim more.
- **Strict gates against ordinary work.** A gate that fires on routine work
  trains people to bypass it, so some actions stay unchecked on purpose.
  Dropping a database and migrating a non-local environment cannot be told
  apart from ordinary commands without guessing which connection points where.
  `git rebase` and `git commit --amend` are the ordinary way to tidy a branch.
  The rules ask an agent to stop before the first two; no hook judges any of
  them. The full list is in `docs/knowledge/guardrails/not-checked.md`.
