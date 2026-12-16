# Handoff & Briefs

Where cross-agent work lives, so any agent — Claude Code, Codex, or a human engineer — knows where to look on session start.

- The **issue tracker is the source of truth**, for briefs and handoffs alike. Trackers vary by repo — the repo's own CLAUDE.md/AGENTS.md names which one, and what it calls a ticket that is ready to pick up.
- **An agent brief is the ticket**, not a copy of the ticket. A brief that restates its ticket is worse than no brief, because it is a second copy free to drift.
- **A mid-flight handoff is a comment on that ticket**: what you did, what you were about to do, and what you learned that the ticket does not already say. Then stop.
- **Working notes stay local and uncommitted.** Scratch a plan wherever your agent tool puts temporary files; do not commit it.
- **For a repository with a machine-local `llmctx.contextProfile` binding, run `env session` with the agent-harness command named in your tool adapter before work** and resolve any finding. Codex relies on this preflight; Claude also has a SessionStart notice. Neither verifies IAM permissions or removes credentials.
- **On session start, read the tracker** — open, unassigned, ready-labelled tickets — before asking what to work on.
- **Claim a ticket before implementing it, by any route**: `/grab`, a direct request, or a ticket picked up mid-session. If it is already assigned or claimed, ask the owner before going on. Otherwise assign it where the tracker allows, comment with the branch you will use, then re-read and ask the owner if an earlier claim you had not seen appears. Parallel sessions often share one account, so the claim comment, not the assignee, says whose it is. On a tracker you do not run, ask before claiming: the claim is a public comment. `grab` step 1 has the details.

**This file no longer prescribes a directory.** It used to mirror briefs into `docs/briefs/` and tell a session to look there first. A global file cannot know whether a repo has adopted that layout, retired it, or forbidden it — one repo retired it after the mirror rotted, and now gitignores the path. A committed briefs directory is still fine where a repo chooses one. **Where a repo says otherwise, the repo wins**, so read the repo before creating a directory for artifacts.

## Routing work

Work items are agent-agnostic; route by the work's shape, not by habit:

- **Implementation and orchestration** — either supported coding tool may own a ticket. Choose using the owner's preference, the repository's supported tools, required capabilities and available context.
- **Independent review** — use a fresh reviewer that did not author the change. Follow the repository's review requirements and report unavailable review capability.
- **Tool mechanics** — follow the active tool adapter for hooks, approvals, delegation and session addressing. State missing capabilities before depending on them.
- **Human engineer** — anything requiring judgment the ticket can't encode: ambiguous product calls, credentials/infra access agents shouldn't hold, irreversible migrations. Hand over the ticket, not a chat log.
- **Mid-flight handoff** (any direction): comment on the ticket saying where the work stands, update its status, stop. The next session resumes from the tracker, not from memory and not from a file.

## Materials

A project that keeps approved materials (brand files, collateral, templates) can follow the agent-harness rule `rules/materials-flow.md`. It is a pattern, not a default: read the project's own docs first, and set nothing up unless the owner asks.
