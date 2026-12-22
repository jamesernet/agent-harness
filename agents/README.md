# Agents

Managed subagent definitions with shared instruction bodies. Claude accounts
receive the canonical Markdown files; Codex accounts receive native TOML for
`reviewer` and `scout`, rendered from those same bodies. `bin/agents-install.sh`
(`agent-harness agents install`) installs into registered provider accounts.
A sidecar `.llmctx-managed.json` records ownership: files added by hand survive,
and managed files are updated or pruned.

## Why these exist

A skill that spawns subagents otherwise spawns them on the session model at the
session effort. Three reviewers for one essay on the largest model at the
highest effort is the kind of spend nothing decides on purpose. An agent file
is where the model, effort and turn budget get a default that travels with the
work: hooks can observe a subagent start but cannot change its model. A caller
can still override these per invocation, so this is a default, not a cap; a
hard cap belongs in managed settings and is a follow-up.

| agent | Claude model | Codex model | Claude effort | turns | job |
|---|---|---|---|---|---|
| `scout` | haiku | `gpt-6-luna` | — | 25 | enumeration, read-only; lists not judgments |
| `reviewer` | inherit | `gpt-6.1-sol` | high | 40 | unanchored read of code or a diff, evidence per finding |
| `prose-reviewer` | sonnet | — | high | 10 | one lens of review-prose's three; fixed output contract |
| `implementer` | sonnet | — | inherit | 150 | one slice from a brief in its own worktree, test-first |

Only `reviewer` and `scout` are installed into Codex; a dash in the Codex model
column means no Codex role. A Codex role that pins no `codex-effort:` runs at
the configured default subagent effort. See [Codex installation](#codex-installation).

For Claude Code, this table is the routing record: which model and effort each kind of
delegated work gets. Two kinds of work are not in it because no file here sets
them:

- **The session itself**, including planning, runs on whatever the person
  chose for that account with `/model`. That is machine-local on purpose; a
  managed default would fight a per-session choice. `agent-harness doctor` reports
  each account's model, effort and any ceiling (`claude-model`), and says when
  two accounts differ.
- **A ceiling**, where one applies, is written per account by
  `agent-harness context apply` (`availableModels`, `maxEffortLevel`).

The shared rule (`rules/behavioral-guidelines.md`, Subagent models, #376) is
the default for any subagent: the smallest capable model, named explicitly and
smaller than the session's, with the user asked before an equal or larger one.
`implementer` runs on `sonnet` because execution is where most delegated
tokens go. A caller that needs more for a slice asks first. A pinned model
here is the caller's explicit choice when it is no larger than the session's,
so it needs no question. The two exceptions below are the only work that keeps
the session model, and each records why.

`reviewer` inherits the session model on purpose (decided 2026-11-25, #153).
Its verdict is what gates a merge, so it gets the model the person chose for
the session and not a cheaper one. The cost is a dearer review when the
session runs on a larger model; the stated budgets, about 25 calls for a
verdict and 15 or fewer for a re-review of a fix, are what bound it. The
exception is for a verdict that gates a merge. A review of a pull request that
has already merged gates none, so the caller asks before running it on a model
equal to or larger than its own (decided 2026-12-18, #426).

Design subagents (codebase-design's design-it-twice) stay on the session model
on purpose: alternative interfaces are judgment work, and a cheaper model there
produces three similar designs instead of three different ones.

## How skills use them

- `review-prose` names `prose-reviewer` for its three parallel passes.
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
