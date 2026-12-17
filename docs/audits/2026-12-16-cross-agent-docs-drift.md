# The cross-agent docs are current apart from two gaps in the knowledge library

**Status:** for review, draft 1 · **As of:** 2026-12-16 ·
**Baseline:** `83f290a` · **Docs audited:** 14 ·
**Scope:** cross-agent configuration, messaging and delegation docs, after the merges of 16 Dec 2026 (#353, #356, #357, #358, #359, #361, #365, #368, #373, #378) ·
**Author:** Claude Code (Opus 5.5)

## Verdict

An agent following these docs today would do the right thing. Every path they
cite resolves. The rule, `docs/operations.md`, the README and `agents/README.md`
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

### P3: stale wording

- **D1** `docs/knowledge/agents/session-messages.md:40`, **STALE**
  - **claims:** a Codex session "is reached through `codex queue`", with no
    word on how a thread that Codex has not loaded is reached.
  - **actual:** `bin/agent-msg.sh` queues by the thread's id when the name is
    refused, and #347 found that a thread open in the VS Code extension is
    delivered to by that extension, not run twice.
  - **fix:** say both. Also note that a thread with no stored name cannot be
    found by `msg` (#384, open).
- **D2** `docs/knowledge/index.md:41`, **STALE**
  - **claims:** the agents section is "the three things called an agent here,
    which are installed and which are copied out".
  - **actual:** `docs/knowledge/agents/index.md` also covers session messages
    and delegation.
  - **fix:** use the agents index's own summary.

## Added in the same change

`docs/knowledge/agents/cross-agent-workflow.md` is a new concept with a Mermaid
diagram of the routes: install, the ticket as the record, `msg` with its two
transports, and `delegate` with its patch hand-back. It was drawn to the
visualization standard at the working tier. Each route was checked against
`bin/agent-msg.sh` and `bin/agent-delegate.sh` at the baseline, and the diagram
was rendered with Mermaid in Chrome at 880 px, where its text displays at about
14 px in a 720 px pane, with no crossings. It has not yet been looked at on
GitHub.

## Verify

```sh
bash tests/knowledge-test.sh
bin/lint-skills.sh
```
