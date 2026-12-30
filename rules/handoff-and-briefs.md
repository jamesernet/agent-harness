# Handoff & Briefs

Where cross-agent work lives, so any agent — Claude Code, Codex, or a human engineer — knows where to look on session start.

- The **issue tracker is the source of truth**, for briefs and handoffs alike. Trackers vary by repo — the repo's own CLAUDE.md/AGENTS.md names which one, and what it calls a ticket that is ready to pick up.
- **An agent brief is the ticket**, not a copy of the ticket. A brief that restates its ticket is worse than no brief, because it is a second copy free to drift.
- **A mid-flight handoff is a comment on that ticket**: what you did, what you were about to do, and what you learned that the ticket does not already say. Then stop.
- **Working notes stay local and uncommitted.** Scratch a plan wherever your agent tool puts temporary files; do not commit it.
- **A public tracker publishes what you write.** Before writing an issue, pull request or comment, check the repository you are writing to, not the one you are in: on GitHub, `gh repo view <owner>/<repo> --json visibility`. If you cannot tell, treat it as public. If it is public, name no client, private repository, private account (a Claude, Codex or cloud account) or machine, and no path that carries one. Public names are fine: a public repository, a public GitHub login. Describe the shape instead ("a client repository", "the second Mac"), and cite evidence from a private repository without its name. This includes the `Agent:` line below. If your session's name carries a private name, rename the session before you sign: `session-title` with the agent-harness command, the owner's `/rename` in a terminal session, or Codex's rename. A `session-title` rename takes effect at the owner's next prompt, so until then sign with the new name and put the unverified-address notice in the body, as the session messages rule says. For a session not yet named, set `llmctx.sessionCode` in that checkout first; in a checkout you do not run, ask the owner before setting it. A list of where private text still lives, such as edit history to clean up, goes on a private tracker, because on a public one it points at the text.
- **For a repository with a machine-local `llmctx.contextProfile` binding, run `env session` with the agent-harness command named in your tool adapter before work** and resolve any finding. Claude Code and trusted Codex installations also provide a SessionStart notice. Neither verifies IAM permissions or removes credentials.
- **On session start, read the tracker** — open, unassigned, ready-labelled tickets — before asking what to work on.
- **Claim a ticket before implementing it, by any route**: `/grab`, a direct request, or a ticket picked up mid-session. If it is already assigned or claimed, ask the owner before going on, unless it is a claim an orchestrator made for you, as `grab` step 1 defines; then post none of your own. Otherwise assign it where the tracker allows, comment with the branch you will use, then re-read and ask the owner if an earlier claim you had not seen appears. Parallel sessions often share one account, so the claim comment, not the assignee, says whose it is. On a tracker you do not run, ask before claiming: the claim is a public comment. `grab` step 1 has the details.

**This file no longer prescribes a directory.** It used to mirror briefs into `docs/briefs/` and tell a session to look there first. A global file cannot know whether a repo has adopted that layout, retired it, or forbidden it — one repo retired it after the mirror rotted, and now gitignores the path. A committed briefs directory is still fine where a repo chooses one. **Where a repo says otherwise, the repo wins**, so read the repo before creating a directory for artifacts.

## Routing work

Work items are agent-agnostic; route by the work's shape, not by habit:

- **Implementation and orchestration** — either supported coding tool may own a ticket. Choose using the owner's preference, the repository's supported tools, required capabilities and available context. Either may run the merge queue while the other owns the pull request.
- **Independent review** — use a fresh reviewer that did not author the change. Follow the repository's review requirements and report unavailable review capability.
- **Tool mechanics** — follow the active tool adapter for hooks and approvals, the `delegate-to-other-agent` skill when delegating across tools, and the session messages rule your tool adapter links for session addressing. State missing capabilities before depending on them.
- **Human engineer** — anything requiring judgment the ticket can't encode: ambiguous product calls, credentials/infra access agents shouldn't hold, irreversible migrations. Hand over the ticket, not a chat log.
- **Mid-flight handoff** (any direction): comment on the ticket saying where the work stands, update its status, stop. The next session resumes from the tracker, not from memory and not from a file.

## Messages between sessions

- **A message is a doorbell, not the record.** A verdict, a merge hold or a handoff is a comment on the PR or ticket first; the message points at it. A message that was not delivered loses nothing.
- **Say which agent wrote it.** Sessions often post as one account, so every PR or issue body and every comment an agent writes ends with a line `Agent: claude-code <session>` or `Agent: codex <session>`. `msg --print-from`, run with the agent-harness command named in your tool adapter, prints `<session>` as it is now; after a rename that has not taken effect yet, sign with the new name, as the public-tracker bullet above says. Another runner follows its adapter's signature and reply-address limitations.

For how to work out `<session>`, and for everything else about messages, read the session messages rule that your tool adapter links.
