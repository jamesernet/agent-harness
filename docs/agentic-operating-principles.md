# Agentic Operating Principles

## The system is the guardrail.

> *If I have to remember the rule and trust the agent to follow it, there’s no guardrail.*

The way we work should travel with the project. I should be able to switch machines, change LLMs or return to a project six months later without digging through old conversations. A new teammate should have that same advantage on day one.

Say we retire a product name on Friday. On Monday, that new teammate asks an agent to improve the homepage for first-time visitors. Does the old name come back?

I want the parts of the system that enforce our standards to be deterministic. Our terminology, rules and requirements should evolve in the same pull requests as the code, so we can enforce them where the work happens.

---

### What changes in Friday’s pull request?

- **Shared glossary** Record the approved name and the one it replaces. Give every agent the same place to look.
- **Decision record** Explain why we changed the name and why the old one still belongs in historical quotes.
- **Reviewer persona** Add a question to the brand reviewer’s brief. Could a reader think the old name refers to a different product?
- **Required check** Flag the retired name in new marketing copy. Test a new headline that should fail and a historical quote that should pass.

> **Give the next agent the repo and a fresh session.**
>
> Can it pick up the work, explain the last decision and tell what still needs approval?

This example illustrates the nine principles below. The [status page](operating-rules-status.md) shows which of the eleven operating rules the harness enforces and where a person still needs to check the work.

---

## Part I — Principles

*Who decides, and what’s at stake?*

### 01. Keep judgment with people.

People decide what the work is for and what risks to accept. A system can check whether someone followed the rules. It takes judgment to decide whether those rules still serve the project.

> **In practice**
>
> An access request names an owner and an expiration date. Both checks pass. A person still has to ask whether read-only access would be enough.

### 02. The cost of coordination should be proportional to the consequence of the work.

Before adding a handoff or another reviewer, name the mistake that step could catch. Consider who could be affected and what you could undo. Required checks and approvals still apply.

> **In practice**
>
> Changing a receipt label and changing a payout destination can each take one line. The second warrants independent verification and a plan for payments already in flight. Reverting the code won’t bring the money back.

*What travels with the project?*

### 03. Record the reason for the decision.

A glossary tells us what a term means. A decision record explains why we chose one approach over another and what would make us reconsider. I reserve the longer record for real tradeoffs that would be costly to reverse.

> **In practice**
>
> If a client login is missing, falling back to my personal account could put the work under the wrong identity. We chose to interrupt setup and ask for the right account. The record explains why that interruption is deliberate.

### 04. Standardize what repeats.

A saved prompt spares me from rewriting the brief. A template tells the next person where to find the answers. Two reviewers can reach different conclusions and still give me evidence I can compare.

> **In practice**
>
> A handoff should answer three questions. What changed? What did we learn that the ticket doesn’t say? What should the next session try first? [Link to the work](knowledge/agents/ticket-lifecycle.md) so the next person can check.

### 05. Make the workflow portable.

I want the workflow to be agent-agnostic by design. Each tool should read the same versioned standards and glossary. If a tool can’t enforce a rule, I want to know where that gap is.

> **In practice**
>
> On another computer, I ask a different LLM for the approved product name and the glossary entry behind it. Changing that entry once should be enough for the next session to find it.

*What guides the work?*

### 06. Load only what the task needs.

Every line loaded by default costs attention on every task. I start with the minimum viable context. Shared instructions tell the agent when to open a specialist’s brief and where to find it.

> **In practice**
>
> A brand reviewer needs the glossary and voice guide. An access review needs the account policy. The system should enforce account restrictions even if the agent reads neither.

### 07. Put the check where the action happens.

A prompt helps the agent choose the right action. A required check can prevent the wrong one. The check belongs where the system can see the target and the identity that will act on it.

> **In practice**
>
> If my personal session quotes a client path in a handoff, the account check should allow it. If that session tries to edit the client file, the check should stop it, even through a symbolic link.

*What earns approval?*

### 08. Don’t trust. Verify.

Treat agent output as a claim that requires evidence. A passing test can hide a broken safeguard. The strongest form of verification is an honest attempt to disprove the claim.

*What would have to be true for this conclusion to be wrong? Have we checked?*

> **In practice**
>
> A test push with a personal account failed. Did the right rule stop it, or was the network down? Check why it failed and repeat the test with the approved account. If both attempts fail, keep looking.

### 09. Separate authorship, review and merge authority.

Someone other than the author should challenge the assumptions behind a change. The author never judges its own change: a fresh reviewer does, and reports what they could verify. The merge waits for the owner's yes, given at the prompt or ahead of time by a grant or the repository's merge policy.

> **In practice**
>
> A reviewer signs off. Then the author changes how the account is selected. The earlier review covered a different revision. Have the reviewer check the new logic and record which commit they examined.

---

### What happens on Monday?

When our new teammate pulls the latest code, Friday’s decision comes with it. The agent gets the new name from the updated glossary. The reviewer asks whether a reader might mistake one product for two. The new check blocks the old name in a headline and allows it in a historical quote.

> **Monday’s prompt**
>
> *“Improve the homepage for first-time visitors.”*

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

**R4. An agent never judges its own pull request, and the owner gives the merge.**
A fresh reviewer, never the author's own context, judges a change, and the
merge is the owner's to give: at the prompt, or ahead of time by a grant or the
repository's merge policy. The session that runs the merge may be the
author's; the owner's yes is what lets it. One session at a time merges into a repository.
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
Force pushes, hard resets, a rebase or an amend of history that was pushed or
that another session shares, force or remote branch deletions, and recursive
deletes outside the repository need the owner's yes each time. Rebasing or
amending a branch that only this session has, and has not pushed, is ordinary
tidying and needs none. A push, a merge, or a write to a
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
