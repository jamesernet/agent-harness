# The cross-agent docs are current apart from two gaps in the knowledge library

**Status:** for review, draft 1 · **As of:** 2026-12-16 ·
**Baseline:** `83f290a` · **Docs audited:** 14 ·
**Scope:** cross-agent configuration, messaging and delegation docs, after the merges of 16 Dec 2026 (#353, #356, #357, #358, #359, #361, #365, #368, #373, #378) ·
**Author:** Claude Code (Opus 5.5)

## Verdict

An agent following these docs today would do the right thing. No path they
cite is broken; 19 account paths and placeholders could not be resolved by
machine and are listed as unverifiable below. The rule, `docs/operations.md`, the README and `agents/README.md`
already describe today's merges, including native Codex roles, tool-neutral
ownership, self-titled sessions and delegation.

Two gaps were in the knowledge library. The session-messages concept stopped at
"reached through `codex queue`" and did not say a thread can be reached by id,
which #347 checked. The library's top-level summary of the agents section still
described it as it was before messaging and delegation were added. Both are
fixed in this change.

## Coverage and limits

The staged resolver inspected 252 references in 14 documents:

| Resolver result | Count | Disposition |
|---|---:|---|
| OK | 199 | Resolved |
| Generated | 30 | Section anchors and files the code creates |
| Moved | 2 | `skills/grab/SKILL.md:103` and `:119` name `docs/agents/workflow.md`, which `setup-skills` writes in the target repository; correct in context |
| Ambiguous | 2 | Paths in a consuming repository or a skill's own folder; correct in context |
| Unverifiable | 19 | Account paths and placeholders |
| Broken | 0 | |

The documents were `rules/handoff-and-briefs.md`, `docs/operations.md`,
`docs/knowledge/agents/*.md`, `README.md`, `skills/README.md`,
`agents/README.md`, and the `delegate-to-other-agent`, `get-second-opinion` and
`grab` skills. The claims read for meaning were those about messaging routes,
delegation, session names and Codex roles. Two "Claude-only" statements, in
`agents/README.md:108` and `docs/operations.md:403`, were checked and are still
true after #358: they describe `--account` without `--provider`. The rest of
`docs/`, ADRs, standards and vendored content were not audited.

## Findings

Both are defects, fixed in this change. The skill's level is in brackets.

### D1. The session-messages concept did not say how a Codex thread Codex has not loaded is reached

Kind: defect · Severity: Minor (P3) · State: fixed in this change

**Condition.** `docs/knowledge/agents/session-messages.md:40` said a Codex
session "is reached through `codex queue`" and stopped there. **Criterion.**
`bin/agent-msg.sh` queues by the thread's id when Codex refuses the name, and
#347 found that a thread open in the VS Code extension, queued that way, is
delivered to by the extension and not run twice. **Effect.** A reader of the
library could not tell how a thread that is not loaded gets the message, or that
a nameless thread cannot be found by `msg` (#384). The rule and
`docs/operations.md` already say it, so nobody acting on it is misled.
**Basis:** observed, the concept against `bin/agent-msg.sh` and #347.
**Certainty:** established. **Recommendation.** Say both, and that finding a
VS Code thread by name through `msg` is unverified. **Verify.**
`bash tests/knowledge-test.sh`, and read the paragraph against #347.

### D2. The library's summary of the agents section predates messaging and delegation

Kind: defect · Severity: Polish (P3) · State: fixed in this change

**Condition.** `docs/knowledge/index.md:41` described the agents section as
"the three things called an agent here, which are installed and which are
copied out". **Criterion.** `docs/knowledge/agents/index.md` also covers session
messages and delegation. **Effect.** None on any outcome; the agents index
itself lists both pages. **Basis:** observed. **Certainty:** established.
**Recommendation.** Use the agents index's own summary. **Verify.** The two
summaries match.

## Added in the same pull request

`docs/knowledge/agents/cross-agent-workflow.md` is a new concept with a Mermaid
diagram of the routes: install, the ticket as the record, `msg` with its two
transports, and `delegate` with its patch hand-back. It was drawn to the
visualization standard at the working tier. Each route was checked against
`bin/agent-msg.sh` and `bin/agent-delegate.sh` at the baseline, and the diagram
was rendered with Mermaid in Chrome at 880 px, where its text displays at about
12 px in a 720 px pane, with no crossings. It has not yet been looked at on
GitHub.

`docs/knowledge/agents/session-messages.md` gains a second diagram: how `msg`
finds a session by name, from the two agents' own lists (`claude agents --json`,
and Codex's daemon and `threads` table) through the name check and the filters
in `bin/agent-msg.sh`. It was drawn, rendered and checked the same way, also at
about 12 px in a 720 px pane.

## Verify

```sh
bash tests/knowledge-test.sh
bin/lint-skills.sh
```
