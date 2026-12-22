# Agentic Operating Principles

Version 1.1 · last revised 2026-12-14

Telling an agent to be careful is better aim. A check that stops the action is a
lane. This page is the thesis behind agent-harness: seven principles, eleven
operating rules, and, for each rule, what stops a breach today. In
agent-harness, three rules are enforced, two are gated for Claude Code, four
are partial, and two are declared. The gaps are listed as work.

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
off, so a gate must be precise before it is strict. The
[order of checks](https://github.com/jamesernet/agent-harness/blob/main/docs/knowledge/guardrails/gates.md) draws where each one stops a
change in this repository.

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
pointer to a document beats a copy of it. Context is also tiered by who may
read it (RM5).

**4. Decisions are artifacts.**
Every meaningful choice leaves a trace a person can audit later: a decision
record, a pull request that explains why, an issue with its rationale. That
trace is what lets several agents work without reopening settled questions.
The [ticket lifecycle](https://github.com/jamesernet/agent-harness/blob/main/docs/knowledge/agents/ticket-lifecycle.md) draws the record
each step leaves.

**5. Trust is earned through verification.**
Agent output is a claim, not a fact, until a test proves it. A failing test
defines done before the implementation exists. Green CI is the price of
admission to review, not a substitute for it. The bar for a merge is "I tried
to break it and failed", not "I found nothing": for each claim the change
makes, the reviewer names the condition under which it would be false and
checks whether that condition can happen. A reviewer's brief makes the pull
request's own claims the target (`skills/review-merge-queue/BRIEF.md`).

**6. Separation of duties.**
The agent that writes a change never merges it. The goal is that authorship,
review and merge authority sit with different parties. A reviewer reports its
doubts and never pushes. Only a pull request's author pushes changes to its
work; the one exception is bringing a branch that has fallen behind up to
date with its base. Independent review is not a bottleneck; it is what makes
autonomous authorship safe. [Review and merge](https://github.com/jamesernet/agent-harness/blob/main/docs/knowledge/agents/review-and-merge.md)
draws who does what.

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

A rule with no mechanism is a principle in disguise. Two of these eleven still
are, and the status line says which.

*Tried once* on a declared rule means it was followed for one session on one
private project in December 2026. That shows it can be followed, not that it
is right.

The table is a summary for comparing the rules. The status line under each rule
is the authority, and says what the mechanism misses.

| Rule | Status | What stops a breach today |
|---|---|---|
| R1. All work flows through pull requests | Enforced | GitHub branch protection on `main` requires a pull request whose `ci` passed, administrators included; locally, the branch gate and the Git pre-commit backstop warn by default, and refuse only under `deny` |
| R2. No merge without green CI | Enforced | the required `ci` check |
| R3. Tests precede implementation | Partial | CI's `pr-body` job, for a change under `bin/` or a skill's `scripts/` |
| R4. An agent does not merge its own pull request | Gated for Claude Code | the outward gate asks before a merge no `merge:N` grant covers |
| R5. Every pull request traces to an issue | Enforced | CI's `pr-body` job (`bin/check-pr-body.sh`) |
| R6. Decisions that would draw a "why?" get a decision record | Partial | CI's `pr-body` job, for `vendor.lock.json` or a new top-level directory |
| R7. Context is layered and never duplicated downward | Partial | `repo diff` reports copied rules; the mirror drift and knowledge path checks |
| R8. Destructive and outward actions stop and ask | Gated for Claude Code; partial for Codex | the irreversible and outward gates; the Codex gate refuses |
| R9. Each piece of work defines its metrics before agents join it | Declared, by decision | nothing |
| R10. Agents hold no production credentials for third-party services | Partial | the session-start environment notice names live-looking variables and warns |
| R11. A pull request that removes a claim states its search | Declared, tried once | nothing; the reviewer brief asks for the wider search |

**R1. All work flows through pull requests.**
No direct pushes to a protected branch.
*Enforced:* GitHub branch protection requires a pull request, so it refuses a
direct push, admins included, and refuses a force push. Locally, the branch gate
(`bin/claude-hooks/branch-gate.sh`) and the Git pre-commit backstop
(`bin/git-hooks/pre-commit`) warn by default and refuse only where
`llmctx.branchPolicy` is `deny`.

**R2. No merge without green CI.**
Lint, the vendor check and the tests pass before a change merges. A project
that adopts this rule adds its own type checks.
*Enforced:* required status checks on the protected branch. Most of the same
checks run before the change leaves the machine: lint and the vendor check at
commit time (`bin/git-hooks/pre-commit-local.agent-harness`), and the tests at
push time (`bin/git-hooks/pre-push-local.agent-harness`).

**R3. Tests precede implementation.**
New behavior ships with a test that failed before the change and passes after.
A bug fix ships with a regression test that reproduces the bug.
*Partial:* CI's `pr-body` job fails a pull request that changes `bin/` or a
skill's `scripts/` and nothing under `tests/`, unless its body has a line
`No test: <reason>`
([#234](https://github.com/jamesernet/agent-harness/issues/234)). Test-first
ordering, which no diff shows, stays with the `tdd` and `diagnose-bugs` skills
and review. No coverage gate measures what the tests reach.

**R4. An agent does not merge its own pull request.**
One session at a time merges into a repository. Another session that finds a
pull request ready tells that session instead of merging, so two sessions
never each merge what the other is still reading. One reviewer judges a head
at a time. An authoring session that has its own pull request reviewed by a
fresh reviewer opens it with the body line `Review: by the authoring session`,
and the queue does not review it again. Before merging such a pull request,
the merging session checks only what needs no judgment of the diff: a fresh
reviewer's `CLEAN` verdict, posted by the author on the pull request, names the
current head (or a comment carries it to that head, as the review-merge-queue
skill allows after a tests-only commit, a comment-only commit the owner asked for, or a clean merge of the base), every required check is green at that head, the merged
tree passes the repository's checks where that head does not contain the base's
tip, the closing references are right, and no comment in the thread holds it, an unclosed
`DO-NOT-MERGE` included. On a
path the repository assigns to its owner, such as a `CODEOWNERS` entry, the
merging session posts "ready at `<sha>`" and merges only on the owner's word.
*Gated for Claude Code:* an agent cannot merge until the owner says yes, either
once at the prompt or as a `merge:N` grant (`bin/claude-hooks/outward-gate.sh`).
GitHub requires no approving review, so nothing requires a second party to
approve. In a single-owner repository the outward gate separates author from
merger, so agents get no GitHub identity of their own until the repository
gains a second maintainer or an agent pushes from somewhere the gate does not
run, as an unattended role under RM5 would
([#235](https://github.com/jamesernet/agent-harness/issues/235)). The `reviewer`
agent is told to read and never change the tree, but it has a shell, and a push
from a branch that already holds a `push` grant is not asked.
*Declared, tried once:* the single merging session, one reviewer per head, the
authoring-session marker and the owner-path recommendation. Nothing stops a
second session from merging: the outward gate asks before a merge that no
grant covers but does not know which session should hold it.
`review-merge-queue` holds a marked pull request with no verdict at its head
rather than reviewing it. It counts the marker only on a pull request its own
account opened, and it never merges on an author's verdict, so the merge path
above is followed by the author or the owner, not by the queue. `grab` writes
the marker under `review-and-merge`. Nothing checks that a posted verdict came
from a fresh reviewer, since every session posts as one account (RM5).

**R5. Every pull request traces to an issue.**
No orphan work. The issue tracker is the shared source of intent for people and
agents: the brief is the issue, and a handoff is a comment on it. A build agent
that finds a stale claim in its own ticket's body corrects it there, in place
and dated, so the brief stays true for the next reader.
*Enforced:* CI's `pr-body` job (`bin/check-pr-body.sh`) fails a pull request
whose body names no issue in this repository (a closing keyword, `Part of #N`
or an issue URL) and has no `No issue: <reason>` line. The required `ci` check
needs it, and editing the body runs it again
([#236](https://github.com/jamesernet/agent-harness/issues/236)). The in-place
correction stays *declared*, tried once.

**R6. Decisions that would draw a "why?" get a decision record.**
Architecture choices, new dependencies, schema changes, and anything that
locks in a future option. Each repository's policy says where the records live:
here, an issue titled `ADR-NNN`; elsewhere, a file under `docs/adr/`. One home
per repository, never both.
*Partial:* CI's `pr-body` job fails a pull request that changes
`vendor.lock.json` or adds a top-level directory, unless its body names an
`ADR-NNN` or has a line `No ADR: <reason>`
([#237](https://github.com/jamesernet/agent-harness/issues/237)). Whether
anything else would draw a "why?" stays the owner's call at review.

**R7. Context is layered and never duplicated downward.**
Global files hold only universal rules, organization files hold organization
conventions, repository files hold repository specifics, and task context is
assembled per task. A rule lives in exactly one layer. A published copy is a
mirror of one source.
*Partial:* `repo diff` reports verbatim runs of 25 or more consecutive words
copied from the harness's shared rules into project instruction files, after
normalizing whitespace ([#238](https://github.com/jamesernet/agent-harness/issues/238)).
The `RESTATED` finding is report-only; it does not fail the command or detect
paraphrases. The mirror drift check (`bin/agent-harness publish sync --check`)
and knowledge path check (`tests/knowledge-test.sh`) catch stale copies and
dead references. The `audit-docs-drift` skill audits the rest on request.

**R8. Destructive and outward actions stop and ask.**
Force pushes, hard resets and other history rewrites, including rebase and
amend, force or remote branch deletions, and recursive deletes outside the
repository need the owner's yes each time. A push or a pull request write gets
the outward policy, `ask` by default, unless the branch holds a grant for it:
the owner's yes for one branch and one kind of action, which lasts as long as
the branch. No grant
counts on a protected branch. A build lane started by a request that asks
outright for its pull request, not on a condition, treats that request as the
ask to publish: it writes
`push`, `pr:new` and `issue:N` for its own ticket when it starts, and adds
`pr:N` once the pull request exists if a later command names it by number.
`pr:new` already covers a comment on or an edit to the branch's own pull
request that names no number. A merge is covered only by a `merge:N` grant,
and otherwise gets the outward policy, `ask` by default.
*Gated for Claude Code:* `bin/claude-hooks/irreversible-gate.sh` and the
outward gate, with grants held in `branch.<branch>.llmctxGrant`. Rebase and
amend rely on the shared confirmation rule; neither hook judges them. Both ask
under their default policy, `ask`. Under `deny` they refuse instead, except
that the outward gate still asks before a change to its own grants or
settings, since that prompt is the owner's yes (`docs/repository-policy.md`
lists them). Under `off` the irreversible
gate does not check, and the outward gate asks only where it cannot tell
which policy applies. An invalid effective irreversible policy asks for a
covered action and names the bad value and source. *Partial for Codex:*
`bin/codex-hooks/codex-gate.sh`, a Codex `PreToolUse` hook, refuses what the
irreversible gate judges and a push to a protected branch, because this harness
hook cannot request approval ([#239](https://github.com/jamesernet/agent-harness/issues/239)).
It leaves outward writes unjudged, by that decision. Codex runs it only once
the owner has trusted it in `/hooks`, which `agent-harness doctor` reports,
and a hook that errors or times out lets the command run. *Declared* for other
agent tools, which rely on the rule text. A write made through a connector
(MCP) tool, such as an email sent or a migration run, is judged by no harness
gate under any tool; it rests on that tool's own permission settings
(`docs/knowledge/guardrails/not-checked.md`). The lane's grant timing is
*declared, tried once*, and written into the `grab` skill's steps 4 and 6.

**R9. Each piece of work defines its metrics before agents join it.**
At minimum: cycle time, escaped defects, review turnaround, and the share of
agent pull requests a person had to fix. Without a baseline there is no way to
show an agent helped.
*Declared, by decision:* nothing checks or reviews for it, and this repository
adds no check ([#240](https://github.com/jamesernet/agent-harness/issues/240)).
The harness has no notion of a piece of work to attach a check or template to,
so each project records its own baseline in its own tracker.

**R10. Agents hold no production credentials for third-party services.**
Payments, email, analytics and AI providers are reached in test mode or with
keys scoped to the task. Moving money, messaging customers, or writing to
production data is a person's action.
*Partial:* at session start, the Claude Code environment notice and
`agent-harness env session` name any environment variable whose name has
`LIVE`, `PROD` or `PRODUCTION` as a whole part, such as `STRIPE_LIVE_KEY`
([#241](https://github.com/jamesernet/agent-harness/issues/241)). They read
names only, so a live key under an ordinary name goes unnoticed, and they warn
without refusing. A project's environment declaration records secrets by name
only, and the environment check confirms those names resolve. Nothing limits
what a credential can do or removes one already present.

**R11. A pull request that removes a claim states its search, and the reviewer
searches wider.**
"No other copy" is only as good as the pattern behind it. The body quotes the
pattern the author searched with. The reviewer runs a broader one: other
phrasings of the claim, other names for its subject, phrases wrapped across
lines, which a single-line search cannot match, and generated files that
publish the text.
*Declared, tried once*, and written into the review-merge-queue skill's
reviewer brief, which quotes the body's pattern, asks for the wider search, and
notes a body with no pattern
([#251](https://github.com/jamesernet/agent-harness/issues/251)). Nothing
refuses such a pull request: no check reads its body for the pattern.

---

## Part III — Roadmap (declared, not yet implemented)

**RM1. Every rule moves one step toward Enforced.**
Each `Declared`, `Partial` and `Gated` rule above gets an issue that names the
check that would stop a breach, or records why none should exist.
*Done when:* every rule is `Enforced`, or carries a linked decision explaining
why it stays where it is. *Status:* one issue for each rule from R3 to R10:
[#234](https://github.com/jamesernet/agent-harness/issues/234) to
[#241](https://github.com/jamesernet/agent-harness/issues/241). R11's is
[#251](https://github.com/jamesernet/agent-harness/issues/251).

**RM2. Incident-to-fix automation.**
A pipeline from error monitoring, logs and designated support channels into
the agent workflow: a triage agent classifies and deduplicates, a reproduction
test is written, a fix pull request opens, and an independent review follows
R4. People see incidents as reviewed pull requests, not raw alerts.
*Done when:* an error reported in a monitored channel reaches a merged, tested
fix with no human writing code, and every step is traceable.

**RM3. Role agents with scoped context.**
Standing agents for perspectives such as UX, marketing, customer advocacy and
legal, each with its own context pack (a T1 lens in RM5), taking part in triage
or review. An item flagged contentious needs sign-off from several roles;
routine work skips this. A specialist answers one question in a fixed shape:
findings with their evidence, or the words "nothing in my lens", and what it
could not check. It never merges and never writes to GitHub. Silence is not
approval, because a specialist that returns nothing may have found nothing or
may not have been able to look. A design is attacked by such challengers as a
written thesis, not reviewed as a plan
([#220](https://github.com/jamesernet/agent-harness/issues/220)).
*Done when:* each role has a context pack and a defined vote weight, and one
triage cycle has completed with recorded votes.
*Started:* independent reviewers that advise and never merge, and that name
what they did not reach (`agents/README.md`), and a multi-reviewer team
template (`templates/teams/opinion-gallery`).

**RM4. Screens built from shared components.**
Semantic HTML, design tokens and intrinsic responsive layout, so a component
adapts to the viewport without per-breakpoint overrides, and an agent can read
and test the system.
*Done when:* a new screen can be composed from system components with no
viewport-specific overrides, and visual regression tests cover the core set.
*Started:* a deliverable standard for charts and diagrams
(`standards/visualization.md`) and reproducible viewport capture
(`skills/site-visual-baseline`).

**RM5. Each agent runs where its context is, under its own identity.**
Context has three tiers, and each agent gets the smallest one its job needs:

- **T0, the repository:** `AGENTS.md`, principles, decision records,
  glossaries. Every agent reads it.
- **T1, lens documents:** what a reviewer for one concern, such as money,
  schema, legal or UX, reads first. Each lens holder reads its own.
- **T2, restricted material:** legal opinions, design source files, vendor
  contracts. A named specialist reads it locally and cites it by name, digest
  and page. It is never pasted into a prompt, a comment or a document.

An agent runs where its tier is, and wakes on the event that gives it work:

- **A local loop** sees worktrees, T2 and unpushed branches. It suits a
  specialist that needs T2. It stops when the machine sleeps.
- **A cloud routine** sees a fresh clone of the trunk. It suits a review queue
  that needs only T0 and T1. A pull request that needs T2 or local-only work
  gets a hold.
- **An app or action per role** gives each role its own identity and event
  triggers. Until each role has one, every session posts as one account, so
  authorship on the tracker cannot tell the owner's words from a session's.

A review queue running beside build lanes in the same session wakes when a lane
finishes. A schedule is for a queue that runs unattended.
*Done when:* every role that acts unattended has its own identity, a pull
request that needs T2 is held rather than reviewed without it, and one
unattended run has completed in the cloud.
*Status:* the lane-finish trigger is declared, tried once. The tiers, the
placement and the identities are untested.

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
  let them own canonical state. Where a gate exists for only one tool (R4, and
  R8 except the Codex hook's refusals), say so rather than claim more.
- **Strict gates against ordinary work.** A gate that fires on routine work
  trains people to bypass it, so some actions stay unchecked on purpose.
  Dropping a database and migrating a non-local environment cannot be told
  apart from ordinary commands without guessing which connection points where.
  `git rebase` and `git commit --amend` are the ordinary way to tidy a branch.
  The shared rules require confirmation for these actions; the hooks leave
  them unchecked. The full list is in `docs/knowledge/guardrails/not-checked.md`.
