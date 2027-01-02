# Agents

Managed agent definitions with shared instruction bodies, for delegated work
and the orchestrator main session. Claude accounts receive the canonical
Markdown files; Codex accounts receive native TOML for
`reviewer` and `scout`, rendered from those same bodies. `bin/agents-install.sh`
(`agent-harness agents install`) installs into registered provider accounts.
A sidecar `.llmctx-managed.json` records ownership: files added by hand survive,
and managed files are updated or pruned.

## Why these exist

A skill that spawns subagents otherwise spawns them on the session model at the
session effort. Three reviewers for one essay on the largest model at the
highest effort is the kind of spend nothing decides on purpose. An agent file
is where the model, effort and turn budget get a default that travels with the
work. A caller can still override these per invocation, so this is a default,
not a cap; whether an override survives `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` on
Claude Code was not measured (#568). A `PreToolUse` hook on the Agent tool can deny a launch or rewrite
its model (measured on Claude Code 2.1.352, #534), but no such cap ships yet.

| agent | Claude model | Codex model | Claude effort | turns | job |
|---|---|---|---|---|---|
| `orchestrator` (main session only) | fable | — | xhigh through `orchestrate` | — | plan coordination from its parent issue ledger |
| `scout` | haiku | `gpt-6-luna` | — | 25 | enumeration, read-only; lists not judgments |
| `integration-reviewer` | inherit | — | high | 40 | parent outcome across child PRs, read-only; 25 tool calls |
| `reviewer` | inherit | `gpt-6.1-sol` | high | 40 | unanchored read of code or a diff, evidence per finding |
| `prose-reviewer` | sonnet | — | high | 10 | one lens of review-prose's three; fixed output contract |
| `implementer` | sonnet | — | inherit | 150 | one slice from a brief in its own worktree, test-first |
| `researcher` | sonnet | — | inherit | 40 | one question answered with sources and evidence labels; read-only |
| no role | smaller than the caller's | smaller than the caller's | — | — | any subagent launched without one of the roles above; see below |

`orchestrator` is selected as the main session, never as a child role. It is
excluded from the child-role choices below. What each role is given and whether
it can start agents of its own. A subagent whose tools include the Agent tool
can launch subagents (measured on Claude
Code 2.1.352, #533); the ones whose `tools:` leave it out cannot. Only the
main session launches a gating role: `reviewer`, `integration-reviewer` or a
design-it-twice agent. A subagent that needs one reports back, and the session above it dispatches it
(decided 2026-12-23, #530). Nothing checks this; it is a written rule.

| agent | context given | may launch |
|---|---|---|
| `orchestrator` (main session only) | parent issue and ledger; fresh session | child roles, including fresh gating roles, under the shared model rule |
| `scout` | the pattern and where to search | nothing |
| `reviewer` | a brief written per `skills/review-merge-queue/BRIEF.md`, never the authoring context | nothing |
| `integration-reviewer` | parent outcome and criteria, complete child PR set with pinned heads and verdict references, overlap list; fresh brief | nothing |
| `prose-reviewer` | one lens and the context pack | nothing |
| `implementer` | the brief, in its own worktree | roles other than a gating role, and work no role covers |
| `researcher` | the question, where to look, and which sources count | nothing |
| no role | whatever the caller writes; CLAUDE.md loads unless a definition sets `omitClaudeMd` | roles other than a gating role, and work no role covers, when its tools include the Agent tool |

Only `reviewer` and `scout` are installed into Codex; a dash in the Codex model
column means no Codex role. A Codex role that pins no `codex-effort:` runs at
the configured default subagent effort. See [Codex installation](#codex-installation).

For Claude Code, this table records the model and effort for delegated work
and the orchestrator main session. Three things are not in it because no file
here sets them:

- **An ordinary session**, including planning, runs on whatever the person
  chose for that account with `/model`. That is machine-local on purpose; a
  managed default would fight a per-session choice. `agent-harness doctor` reports
  what each account's `settings.json` declares for model, effort, any ceiling
  and the default subagent model, whether it is forced and the subagent
  effort (`claude-model`), and says when two accounts differ. It does not verify what a session runs.
- **A ceiling**, where one applies, is written per account by
  `agent-harness context apply` (`availableModels`, `maxEffortLevel`).
- **A subagent launched without a role**, such as the built-in
  `general-purpose` agent, or one a skill or plugin starts, takes the
  machine's default subagent model. For Claude Code that is
  `CLAUDE_CODE_SUBAGENT_MODEL`; unset, the subagent inherits the session model.
  For Codex it is `[agents] default_subagent_model` and
  `default_subagent_reasoning_effort`. Both are the person's choice, so they
  live in the workstation overlay, not here (#533). Measured on Claude Code
  2.1.352 with the variable set to `haiku` in a `sonnet` session: a
  `general-purpose` launch naming no model ran on `haiku`, while `reviewer`'s
  `inherit` stayed on `sonnet` and a pinned role kept its pin. So, while
  `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset, the variable does not move the
  merge-gating reviewer. With it set to `1`, the default replaced both:
  measured on 2.1.352 with the default `opus` in a `haiku` session,
  `reviewer`'s `inherit` and `prose-reviewer`'s `sonnet` pin both ran on
  `opus`; set to `opus`, it moved nothing. Whether it also replaces a model
  passed at launch was not measured (#568). `agent-harness doctor` reports
  both defaults for each account, and for Claude Code the force variable and
  `CLAUDE_CODE_SUBAGENT_EFFORT` as declared; whether that effort reaches a
  subagent could not be observed (#568). While force is unset, a default only
  supplies a model when a launch names none; the launch is still sized against
  its caller (#530).

For delegated work, the shared rule (`rules/subagent-models.md`) sizes a
subagent by its role, not by whoever launches it (decided 2026-12-23, #530). A role runs on the
model this table pins (on Claude Code, while `CLAUDE_CODE_SUBAGENT_MODEL_FORCE`
is unset, as above), whoever launches it, without a question, and the user
is asked before a launch goes above that pin. Work no role covers keeps the
earlier rule (#376): the smallest capable model, named explicitly and smaller
than the caller's, with the user asked before an equal or larger one.
`implementer` runs on `sonnet` because execution is where most delegated
tokens go. A caller that needs more for a slice asks first. The gating roles
below are pinned to the session model, and each records why.

`reviewer` inherits the session model on purpose (decided 2026-11-25, #153).
Its verdict is what gates a merge, so it gets the model the person chose for
the session and not a cheaper one. The cost is a dearer review when the
session runs on a larger model; the stated budgets, about 25 calls for a
verdict and 15 or fewer for a re-review of a fix, are what bound it. A run
of the other coding agent may give that verdict in its place: Codex launched
from a Claude session, Claude from a Codex one, on the other tool's model at
the session model's tier, launched without asking, in a throwaway copy of
the pull request's head (decided 2026-12-29, #741; #750). The pin is for a
verdict that gates a merge. A review of a pull request that has already
merged gates none, so the caller asks before running it on a model equal to
or larger than its own (decided 2026-12-18, #426). On Claude Code,
`CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1` with a default subagent model other than
the session's replaces this `inherit` with that default (measured on 2.1.352,
#568), so the reviewer then runs on the default, not the session model.

`integration-reviewer` keeps the main session model because its verdict gates
closing a parent plan ([#532](https://github.com/jamesernet/agent-harness/issues/532)).
It pins `inherit` too, so force probably moves it the same way; that is
inferred from `reviewer`'s result, not measured (#568).
It judges the PR set against the parent's criteria, including already-merged
children, with a 25-call budget. This is a named role under the role-based model rule. A managed orchestrator running as the main session may
dispatch it; a subagent reports the need back. Its `READY-TO-CLOSE` or
`DO-NOT-CLOSE` verdict is recorded on the parent and does not replace per-PR gates.
There is no native Codex integration-reviewer role installed. A Codex main
session supplies this definition's instructions to a fresh agent and explicitly
names the session model; if it cannot do so, it reports that capability missing.
Leaving an unpinned Codex agent to its configured default does not preserve the pin.

Design subagents (codebase-design's design-it-twice) stay on the session model
on purpose: alternative interfaces are judgment work, and a cheaper model there
produces three similar designs instead of three different ones.

## Launch the orchestrator as the main session

`orchestrator` preloads [orchestrate](../skills/orchestrate/), the sole procedure
for its ledger, duties, trigger, handoff ask and review-queue limit. Its
`model: fable` pins the largest Claude tier; its skill pins `effort: xhigh`.
It does not define a Codex role or a model upgrade for an ordinary session.

`agent-harness agents install` installs the Claude definition independently of
skill selection. Before launching, explicitly select the `core` or `all` skill
bundle so `orchestrate` is available. The `default` bundle remains
repo-knowledge, diagnose-bugs and tdd. For a one-time install selection:

```sh
agent-harness skills install --bundle core
claude --agent orchestrator --autocompact 200000
```

Persist the chosen bundle through the normal
[skill-bundle configuration](../docs/operations.md#skill-bundles) if subsequent
plain installs should retain it. No saved account settings need changing for
the launch itself.

Leave compaction on. The explicit `--autocompact 200000` sets the main-session
window; the definition's `autoCompactWindow: 200000` is ignored when selected
as the main session with `--agent`. The bare `claude --agent orchestrator`
form is valid and uses the native main-session window. This follows the
[native auto-compaction reference](https://code.claude.com/docs/en/sub-agents#auto-compaction).
One bounded native trial, on Claude Code 2.1.352 against a synthetic parent
issue ([#531](https://github.com/jamesernet/agent-harness/issues/531#issuecomment-8070766653), 25 Dec 2026), observed:

- the definition running as `claude-fable-5-2`;
- a fresh session, given only the parent issue number, rebuilding the
  recorded state from the ledger and keeping the deferred next action.

The trial did not cover an account-level `core` install, discovery of live
branches and PRs, dispatching a child, or the effort that actually took
effect.

## How skills use them

- `review-prose` names `prose-reviewer` for its three parallel passes.
- `researcher` is for a session that needs a sourced answer, in place of the
  built-in `general-purpose` agent, which names no model of its own.
- `improve-codebase-architecture` names `scout` for the exploration walk.
- Skills that are judgment end to end declare `effort:` in their frontmatter.
  It is an override, not a floor: the skill runs at that level whatever the
  session is set to, up or down. `threat-model`, `tech-due-diligence`,
  `review-money-movement` and `review-shopify-storefront` pin `xhigh`, the
  highest level settings can hold;
  procedure-shaped `site-visual-baseline` pins `medium`, deliberately cheaper
  than most sessions.

A skill that should run entirely inside a subagent uses `context: fork` plus
`agent: <name>` in its frontmatter. None do today: every skill in this set has a
judgment step that belongs in the caller's context.

## Sizing a brief

Measured on 2026-11-11, across nine adversarial reviews of one day's pull
requests. The budgets above are ceilings; the brief decides whether an agent
gets to a verdict inside them.

- **A reviewer brief fits in about 25 tool calls.** `reviewer` has 40 turns,
  and a turn is roughly a tool call. Two briefs that asked for twenty probes,
  three mutations, lint and an install check hit the limit mid-probe and
  produced no report. Two that asked for the same work in a fixed order with
  a hard budget stated in the brief returned verdicts with evidence. State the
  budget in the brief, put the verdict-bearing steps first, and say "mark
  anything unreached *insufficient coverage*".
- **One question per brief; split rather than widen.** A review of a tool and
  a review of the skill that uses it are two briefs. The second reviewer on
  PR #95 covered in thirty calls what the first had not reached in forty,
  because it was asked for exactly that.
- **Fresh independent review, never the authoring context.**
  A prior verdict may carry to a new head only when
  [review-merge-queue, step 5](../skills/review-merge-queue/SKILL.md#5-fix-rounds-and-where-they-stop)
  permits it.
  Four of today's PRs had a defect introduced by their own fix, and in every
  case it was a reviewer that had not written the fix that found it. The
  authoring session's verification is a claim to falsify, not evidence.
- **A finding goes back through fix → re-review, never a quiet patch.** On
  PR #99 the first fix for a reviewer's finding had the same hole one door
  over; the second reviewer found it because it was asked to. The re-review
  is narrow and the loop has a stated stop:
  [review-merge-queue, step 5](../skills/review-merge-queue/SKILL.md).
- **Ask a stalled agent for its verdict; do not read its transcript.** An
  agent that has run long is resumed with one message: "deliver your verdict
  on the evidence in hand; mark the rest insufficient coverage". Both agents
  this was tried on answered within a minute. `TaskOutput` returns the raw
  transcript into the caller's context and is not the tool for this.
- **A verdict names what it did not reach.** A `CLEAN` with "insufficient
  coverage: part B" is a result; a `CLEAN` with no such line is a claim about
  the whole brief, and the caller should read it as one.

## Codex installation

A normal `agent-harness agents install` covers both providers. Use
`--provider codex --account <name>` for one registered Codex account, or
`--provider claude` for Claude alone. The existing `--account <name>` without a
provider stays Claude-only. Codex files are rendered copies even with `--dev`;
development links remain available for Claude's canonical Markdown.

Native Codex roles contain `name`, `description` and
`developer_instructions`, plus `model` and `model_reasoning_effort` when the
canonical file sets `codex-model:` or `codex-effort:` in its frontmatter
(`codex-effort` is one of `low`, `medium`, `high`, `xhigh`, `max`: the efforts
both Codex models in use accept, checked on Codex 0.179.0, #386). Claude
Code ignores both keys. A role that leaves either out takes Codex's configured
subagent default for it, not its parent's setting: a role that pins a model and
no effort ran at the default subagent effort while its parent ran at another
(observed with Codex 0.179.0 on 22 Dec 2026, #386). A model passed
when Codex spawns an agent does not override a role's pinned `model`: the role
runs on its pin, and a passed model applies only to a role that pins none
(observed with Codex 0.178.0 in its `multi_agent` mode, not `multi_agent_v2`,
on 21 Dec 2026, #427). So a pinned role cannot be
given another model at launch. `scout` pins
`codex-model: gpt-6-luna` and no effort. `reviewer` pins `gpt-6.1-sol`, the
owner's Codex session model, because a role that names no model would take a
configured default subagent model, and the merge-gating reviewer keeps the
session model (#153). Update it when the Codex session model changes. For the
same reason it pins `codex-effort: high`, the Claude reviewer's effort: without
it, the review that gates a merge ran at the configured default, `medium` (#386). Permissions
come from the parent. Claude model aliases, tool lists and turn limits are not
copied into unsupported Codex fields. Caller briefs still set the scope and budget.
Read-only role instructions are a behavior contract, not a separate sandbox;
use a read-only parent session when that boundary must be enforced.

`agent-harness doctor` checks the rendered content in every registered Codex
home and reports missing, changed or retired managed roles. Installation never
changes native model configuration or overwrites an unmanaged role collision.

## Tuning

Change the file here, run `agent-harness agents install`, and `agent-harness doctor` reports
the copy current. If `scout` returns thin results on a large codebase, move it
to `sonnet` before widening its turns. For Claude definitions, valid `model` values are `sonnet`,
`opus`, `haiku`, `fable`, `inherit`, or a full model id; `bin/lint-skills.sh`
checks the frontmatter, and a skill's `effort:` the same way.
