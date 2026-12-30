# Agentic Operating Principles

Telling an agent to be careful is better aim. A check that stops the action is a
lane. This page is the thesis behind agent-harness: eight principles, eleven
operating rules, and the directions they point. What stops a breach of each
rule today, and how far each direction has got, is on the
[status page](operating-rules-status.md), which changes with releases; this
page should not.

**Bumpers, not better aim.** In bowling, bumpers do not make the throw; they
keep a bad one out of the gutter. Agents throw a lot of balls. The leverage is
in the lanes: checks that stop a bad change before it lands, so speed costs
less.

**Scope.** The setting in view is a web application built on payments, email,
analytics and an AI provider, plus the business's own data, in service of one
process. Each connection is a place where something breaks quietly. The aim is
to find and fix those breaks faster, and ship more with a small team.

The mechanisms named here are agent-harness's. A project that adopts these
rules names its own.

---

## Part I — Principles

**1. The system is the guardrail, not the prompt.**
A prompt states intent. A check stops the action. If a rule matters, put it
where it is hard to skip: a branch protection, a required CI check, a hook
that refuses the command. A guard that is wrong on ordinary work gets switched
off, so a gate must be precise before it is strict. The
[order of checks](knowledge/guardrails/gates.md) draws where each one stops a
change.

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
The [ticket lifecycle](knowledge/agents/ticket-lifecycle.md) draws the record
each step leaves.

**5. Trust is earned through verification.**
Agent output is a claim, not a fact, until a test proves it. A failing test
defines done before the implementation exists. Green CI is the price of
admission to review, not a substitute for it. The bar for a merge is "I tried
to break it and failed", not "I found nothing": for each claim the change
makes, the reviewer names the condition under which it would be false and
checks whether that condition can happen. A reviewer's brief makes the pull
request's own claims the target.

**6. Separation of duties.**
The agent that writes a change never merges it. The goal is that authorship,
review and merge authority sit with different parties. A reviewer reports its
doubts and never pushes. Only a pull request's author pushes changes to its
work; the one exception is bringing a branch that has fallen behind up to
date with its base. Independent review is not a bottleneck; it is what makes
autonomous authorship safe. [Review and merge](knowledge/agents/review-and-merge.md)
draws who does what.

**7. Humans move up the work tree.**
People own intent, priorities and judgment calls. Agents do the work inside
the checks. As the checks mature, people review decisions, not diffs.

**8. The cost of coordination should be proportional to the consequence of the work.**
One agent can trace where a payout goes. Changing the label on a receipt and
changing the account that receives the money might each take one line. The
second calls for independent verification of the destination and a plan for
payments already in flight. Before adding a handoff or another reviewer,
name the mistake that step could catch. Required checks and approvals still
apply.

---

## Part II — Operating rules

Each rule is stated so a reviewer can say yes or no. Whether a machine can say
it too is the rule's status: enforced, gated, partial or declared. A rule with
no mechanism is a principle in disguise; the
[status page](operating-rules-status.md) says which rules still are.

**R1. All work flows through pull requests.**
No direct pushes to a protected branch. A change reaches the trunk only through
a pull request, so every change has a place where its reasons and its review
are recorded.

**R2. No merge without green CI.**
Lint, the vendor check and the tests pass before a change merges. A project
that adopts this rule adds its own type checks. The same checks are worth
running before a change leaves the machine, so a failure costs a minute rather
than a round trip.

**R3. Tests precede implementation.**
New behavior ships with a test that failed before the change and passes after.
A bug fix ships with a regression test that reproduces the bug. A test written
after the code tends to describe what the code does, not what it should do.

**R4. An agent does not merge its own pull request.**
A fresh reviewer, never the author's own context, judges a change, and the
merge is the owner's to give. One session at a time merges into a repository.
Another session that finds a pull request ready tells that session instead of
merging, so two sessions never each merge what the other is still reading. One
reviewer judges a head at a time. On a path the repository assigns to its
owner, such as a `CODEOWNERS` entry, the merging session says the change is
ready at a named head and merges only on the owner's word. Before merging a
pull request whose author had it reviewed, the merging session checks only what
needs no judgment of the diff;
[review and merge](knowledge/agents/review-and-merge.md) and the
[verdict](knowledge/language/verdict.md) say what that is.

**R5. Every pull request traces to an issue.**
No orphan work. The issue tracker is the shared source of intent for people and
agents: the brief is the issue, and a handoff is a comment on it. A build agent
that finds a stale claim in its own ticket's body corrects it there, in place
and dated, so the brief stays true for the next reader.

**R6. Decisions that would draw a "why?" get a decision record.**
Architecture choices, new dependencies, schema changes, and anything that
locks in a future option. Each repository's policy says where the records live:
here, an issue titled `ADR-NNN`; elsewhere, a file under `docs/adr/`. One home
per repository, never both.

**R7. Context is layered and never duplicated downward.**
Global files hold only universal rules, organization files hold organization
conventions, repository files hold repository specifics, and task context is
assembled per task. A rule lives in exactly one layer. A published copy is a
mirror of one source. A copy kept by hand in a lower layer drifts from its
source, and then two layers disagree about what the rule says.

**R8. Destructive and outward actions stop and ask.**
Force pushes, hard resets and other history rewrites, including rebase and
amend, force or remote branch deletions, and recursive deletes outside the
repository need the owner's yes each time. A push, a merge, or a write to a
pull request, an issue or the hosting service's API is outward: other people
see it. It asks unless the owner has already
said yes to that kind of action for that branch, and no such yes counts on a
protected branch. A merge needs a yes of its own. A request that asks outright
for a pull request is itself the ask to publish that work; a conditional one
counts once its condition is known. The
[gates](knowledge/guardrails/gates.md) and the
[repository policy](repository-policy.md) say how a yes is given and held.

**R9. Each piece of work defines its metrics before agents join it.**
At minimum: cycle time, escaped defects, review turnaround, and the share of
agent pull requests a person had to fix. Without a baseline there is no way to
show an agent helped.

**R10. Agents hold no production credentials for third-party services.**
Payments, email, analytics and AI providers are reached in test mode or with
keys scoped to the task. Moving money, messaging customers, or writing to
production data is a person's action.

**R11. A pull request that removes a claim states its search, and the reviewer
searches wider.**
"No other copy" is only as good as the pattern behind it. The body quotes the
pattern the author searched with. The reviewer runs a broader one: other
phrasings of the claim, other names for its subject, phrases wrapped across
lines, which a single-line search cannot match, and generated files that
publish the text.

---

## Part III — Directions

Each direction states its intent and what done looks like. Progress is on the
[status page](operating-rules-status.md#directions).

**RM1. Every rule moves one step toward Enforced.**
Each rule that is not yet enforced gets an issue that names the check that
would stop a breach, or records why none should exist.
*Done when:* every rule is `Enforced`, or carries a linked decision explaining
why it stays where it is.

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
written thesis, not reviewed as a plan.
*Done when:* each role has a context pack and a defined vote weight, and one
triage cycle has completed with recorded votes.

**RM4. Screens built from shared components.**
Semantic HTML, design tokens and intrinsic responsive layout, so a component
adapts to the viewport without per-breakpoint overrides, and an agent can read
and test the system.
*Done when:* a new screen can be composed from system components with no
viewport-specific overrides, and visual regression tests cover the core set.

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
  triggers, so authorship on the tracker can tell the owner's words from a
  session's.

A review queue running beside build lanes in the same session wakes when a lane
finishes. A schedule is for a queue that runs unattended.
*Done when:* every role that acts unattended has its own identity, a pull
request that needs T2 is held rather than reviewed without it, and one
unattended run has completed in the cloud.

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
  let them own canonical state. Where a gate exists for only one tool, say so
  rather than claim more; the
  [status page](operating-rules-status.md#tool-coverage) says where that is.
- **Strict gates against ordinary work.** A gate that fires on routine work
  trains people to bypass it, so some actions stay unchecked on purpose.
  Dropping a database and migrating a non-local environment cannot be told
  apart from ordinary commands without guessing which connection points where.
  `git rebase` and `git commit --amend` are the ordinary way to tidy a branch.
  The shared rules require confirmation for these actions; the hooks leave
  them unchecked. The full list is in
  [what is not checked](knowledge/guardrails/not-checked.md).
