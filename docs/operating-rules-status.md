# Operating rules: status

The [operating principles](agentic-operating-principles.md) state the
principles, the eleven operating rules, and the directions they point. This page
says what stops a breach of each rule in agent-harness today, and how far each
direction has got. It changes with releases; the principles should not.

Of the eleven rules, three are enforced, two are gated for Claude Code, four
are partial, and two are declared. The gaps are listed as work.

## Statuses

- **Enforced:** a check refuses the action.
- **Gated:** a check stops the action until the owner says yes.
- **Partial:** a check covers part of the rule.
- **Declared:** the rule is stated and reviewed for; nothing stops a breach.

A rule with no mechanism is a principle in disguise. Two of the eleven still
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
| R4. An agent never judges its own pull request, and the owner gives the merge | Gated for Claude Code (the merge) | the outward gate asks before a merge no `merge:N` grant covers; no check covers who judges the change |
| R5. Every pull request traces to an issue | Enforced | CI's `pr-body` job (`bin/check-pr-body.sh`) |
| R6. Decisions that would draw a "why?" get a decision record | Partial | CI's `pr-body` job, for `vendor.lock.json` or a new top-level directory |
| R7. Context is layered and never duplicated downward | Partial | `pr-body` requires probe declarations; `repo diff` reports copied rules; the mirror drift and knowledge path checks |
| R8. Destructive and outward actions stop and ask | Gated for Claude Code; partial for Codex | the irreversible and outward gates; the Codex gate refuses |
| R9. Each piece of work defines its metrics before agents join it | Declared, by decision | nothing |
| R10. Agents hold no production credentials for third-party services | Partial | the session-start environment notice names live-looking variables and warns |
| R11. A pull request that removes a claim states its search | Declared, tried once | nothing; the reviewer brief asks for the wider search |

## Rules

**R1. All work flows through pull requests.**
*Enforced:* GitHub branch protection requires a pull request, so it refuses a
direct push, admins included, and refuses a force push. Locally, the branch gate
(`bin/claude-hooks/branch-gate.sh`) and the Git pre-commit backstop
(`bin/git-hooks/pre-commit`) warn by default and refuse only where
`llmctx.branchPolicy` is `deny`.

**R2. No merge without green CI.**
*Enforced:* required status checks on the protected branch. Most of the same
checks run before the change leaves the machine: lint and the vendor check at
commit time (`bin/git-hooks/pre-commit-local.agent-harness`), and the tests at
push time (`bin/git-hooks/pre-push-local.agent-harness`).

**R3. Tests precede implementation.**
*Partial:* CI's `pr-body` job fails a pull request that changes `bin/` or a
skill's `scripts/` and nothing under `tests/`, unless its body has a line
`No test: <reason>`
([#234](https://github.com/jamesernet/agent-harness/issues/234)). Test-first
ordering, which no diff shows, stays with the `tdd` and `diagnose-bugs` skills
and review. No coverage gate measures what the tests reach.

**R4. An agent never judges its own pull request, and the owner gives the merge.**
*Gated for Claude Code (the merge):* an agent cannot merge until the owner says
yes, either once at the prompt or as a `merge:N` grant
(`bin/claude-hooks/outward-gate.sh`). No check stops an author from judging its
own change; that rests on the fresh-reviewer rule and the review itself.
GitHub requires no approving review, so nothing requires a second party to
approve. In a single-owner repository the outward gate keeps the merge the
owner's, so agents get no GitHub identity of their own until the repository
gains a second maintainer or an agent pushes from somewhere the gate does not
run, as an unattended role under RM5 would
([#235](https://github.com/jamesernet/agent-harness/issues/235)). The `reviewer`
agent is told to read and never change the tree, but it has a shell, and a push
from a branch that already holds a `push` grant is not asked.
*Declared, tried once:* the single merging session, one reviewer per head, the
authoring-session marker (`Review: by the authoring session`) and the
owner-path recommendation. Nothing stops a second session from merging: the
outward gate asks before a merge that no grant covers but does not know which
session should hold it. `review-merge-queue` holds a marked pull request with
no verdict at its head rather than reviewing it. It counts the marker only on a
pull request its own account opened, and it never merges on an author's
verdict, so the
[merge path](knowledge/agents/review-and-merge.md) is followed by the author or
the owner, not by the queue. `grab` writes the marker under `review-and-merge`.
Nothing checks that a posted verdict came from a fresh reviewer, since every
session posts as one account (RM5).

**R5. Every pull request traces to an issue.**
*Enforced:* CI's `pr-body` job (`bin/check-pr-body.sh`) fails a pull request
whose body names no issue in this repository (a closing keyword, `Part of #N`
or an issue URL) and has no `No issue: <reason>` line. The required `ci` check
needs it, and editing the body runs it again
([#236](https://github.com/jamesernet/agent-harness/issues/236)). The in-place
correction of a stale claim in a ticket's body stays *declared*, tried once.

**R6. Decisions that would draw a "why?" get a decision record.**
*Partial:* CI's `pr-body` job fails a pull request that changes
`vendor.lock.json` or adds a top-level directory, unless its body names an
`ADR-NNN` or has a line `No ADR: <reason>`
([#237](https://github.com/jamesernet/agent-harness/issues/237)). Whether
anything else would draw a "why?" stays the owner's call at review.

**R7. Context is layered and never duplicated downward.**
*Partial:* `repo diff` reports verbatim runs of 25 or more consecutive words
copied from the harness's shared rules into project instruction files, after
normalizing whitespace ([#238](https://github.com/jamesernet/agent-harness/issues/238)).
The `RESTATED` finding is report-only; it does not fail the command or detect
paraphrases. The mirror drift check (`bin/agent-harness publish sync --check`)
and knowledge path check (`tests/knowledge-test.sh`) catch stale copies and
dead references. CI's `pr-body` job also requires a
`Probe: <skill> <passed>/<total>, <model>` line for each probed skill whose files
change, or `No probe: <reason>` (`bin/check-pr-body.sh`). It checks the
declaration and expected case count; it does not verify that a model ran or
that every case passed. The `audit-docs-drift` skill audits the rest on request.

**R8. Destructive and outward actions stop and ask.**
*Gated for Claude Code:* `bin/claude-hooks/irreversible-gate.sh` and the
outward gate, with grants held in `branch.<branch>.llmctxGrant`. The outward
gate judges `git push`, `gh pr` and `gh issue` writes and a `gh api` call that
writes ([gates](knowledge/guardrails/gates.md)). Other `gh` writes, such as
`gh release create` and `gh repo delete`, and API writes from any other
client are not judged. No grant covers `gh issue create`, `gh pr revert`,
`gh issue delete|transfer|develop` or a `gh api` write, so those always get
the policy ([repository policy](repository-policy.md)).
A rebase or an amend of pushed or shared history relies on the shared confirmation rule; neither hook judges either command. Both gates ask
under their default policy, `ask`. Under `deny` the irreversible gate refuses,
and the outward gate refuses what no grant covers. A granted action still
passes, except a merge under a standing merge hold, or one the gate could not
check for holds, which asks. The outward
gate also still asks before a change to its own grants or settings, since that
prompt is the owner's yes ([repository policy](repository-policy.md) lists
them). Under `off` the
irreversible gate does not check, and the outward gate asks only where it
cannot tell which policy applies. An invalid effective irreversible policy asks
for a covered action and names the bad value and source.
*Partial for Codex:* `bin/codex-hooks/codex-gate.sh`, a Codex `PreToolUse`
hook, refuses what the irreversible gate judges and a push to a protected
branch, because this harness hook cannot request approval
([#239](https://github.com/jamesernet/agent-harness/issues/239)). It leaves
outward writes unjudged, by that decision. Codex runs it only once the owner
has trusted it in `/hooks`, which `agent-harness doctor` reports, and a hook
that errors or times out lets the command run.
*Declared* for other agent tools, which rely on the rule text. A write made
through a connector (MCP) tool, such as an email sent or a migration run, is
judged by no harness gate under any tool; it rests on that tool's own
permission settings ([not checked](knowledge/guardrails/not-checked.md)). The
build lane's grant timing (`push`, `pr:new` and `issue:N` for its own ticket
when it starts, and `pr:N` once the pull request exists if a later command
names it by number) is *declared, tried once*, and written into the `grab`
skill's steps 4 and 6.

**R9. Each piece of work defines its metrics before agents join it.**
*Declared, by decision:* nothing checks or reviews for it, and this repository
adds no check ([#240](https://github.com/jamesernet/agent-harness/issues/240)).
Each project records its own metrics baseline in its own tracker. The
`orchestrate` skill tracks parent and child issues, acceptance evidence and
tested heads. It does not collect R9's cycle time, escaped defects, review
turnaround or the share of agent pull requests a person had to fix.

**R10. Agents hold no production credentials for third-party services.**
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
*Declared, tried once*, and written into the review-merge-queue skill's
reviewer brief (`skills/review-merge-queue/BRIEF.md`), which quotes the body's
pattern, asks for the wider search, and notes a body with no pattern
([#251](https://github.com/jamesernet/agent-harness/issues/251)). Nothing
refuses such a pull request: no check reads its body for the pattern.

## Tool coverage

Gates exist for only one tool in two places: R4, and R8 except the Codex hook's
refusals. Where that is so, this page says so rather than claim more.

## Directions

**RM1. Every rule moves one step toward Enforced.**
*Status:* one issue for each rule from R3 to R10:
[#234](https://github.com/jamesernet/agent-harness/issues/234) to
[#241](https://github.com/jamesernet/agent-harness/issues/241). R11's is
[#251](https://github.com/jamesernet/agent-harness/issues/251).

**RM2. Incident-to-fix automation.**
*Status:* not started.

**RM3. Role agents with scoped context.**
*Started:* scoped briefs for scouts, implementers, researchers and independent
reviewers (`agents/README.md`). The `orchestrate` skill coordinates child
issues from a parent ledger and requires a fresh integration review before
closing the parent (`skills/orchestrate/SKILL.md`). These are role and workflow
instructions. RM3's completion criteria also require context packs, vote weights
and a triage cycle with recorded votes. The challenger pattern is
[#220](https://github.com/jamesernet/agent-harness/issues/220).

**RM4. Screens built from shared components.**
*Started:* a deliverable standard for charts and diagrams
(`standards/visualization.md`) and reproducible viewport capture
(`skills/site-visual-baseline`).

**RM5. Each agent runs where its context is, under its own identity.**
*Status:* the lane-finish trigger is declared, tried once. The tiers, the
placement and the identities are untested. Until each role has its own app or
action, every session posts as one account, so authorship on the tracker
cannot tell the owner's words from a session's.
