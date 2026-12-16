---
name: handoff
description: Compact the current conversation into a handoff document for another agent to pick up.
argument-hint: "What will the next session be used for?"
disable-model-invocation: true
---

Write a handoff summarising the current conversation so a fresh agent can continue the work.

**Where it goes is the repo's call, so read `docs/agents/workflow.md` if `setup-skills` has been run here, else the repo's CLAUDE.md/AGENTS.md first.** Two shapes are in use. Where the repo keeps handoffs in the tree, write `docs/briefs/handoffs/<yyyy-mm-dd>-<slug>.md` and delete it once the next session has absorbed it. Where the repo has retired that path — some gitignore it so it cannot come back — **a mid-flight handoff is a comment on the ticket**: what you did, what you were about to do, and what you learned the ticket does not already say. Do not create a directory the repo does not already use; that is how a retired mirror comes back. If there is no repo at all (a non-code session), fall back to the OS temporary directory.

Under Claude Code the outward gate asks before that `gh issue comment` unless a grant on the branch already covers the ticket ([grab](../grab/) writes those: in step 4 when the request asked outright for the pull request, otherwise at publish in step 6). Write no grant for it, whichever tool is running this.

If you claimed the ticket ([grab](../grab/) step 1), say in a comment on it, even when the handoff itself is a file, that the work is handed off. Its first line is exactly `` Handed off: branch `<branch>`, pushed `` or `` Handed off: branch `<branch>`, not pushed ``; `worktree.sh sessions` reads that line to show the session as parked, so put anything else on the lines after it. Leave the claim and the assignment in place. The next session finds them and asks the owner, who decides whether it resumes the work.

This is for **session-to-session continuity** of one piece of work you're already carrying, while it is still in flight. Ending a session is [close-out](../close-out/), which calls this for each ticket that needs it. It is not for distributing a unit of work to someone else, and not where requirements live. If you're handing a task to another agent or person to own, write an agent brief on the issue instead (see the `triage` skill's `AGENT-BRIEF.md`) and keep the durable requirements there. A handoff doc points at those artifacts; it does not replace them.

Whether the handoff is a file or a ticket comment, include a "suggested skills" section, which suggests skills that the agent should invoke.

Do not duplicate content already captured in other artifacts (PRDs, plans, ADRs, issues, commits, diffs). Reference them by path or URL instead.

Redact any sensitive information, such as API keys, passwords, or personally identifiable information.

If the user passed arguments, treat them as a description of what the next session will focus on and tailor the doc accordingly.

The next session opens with [start-a-session](../start-a-session/), which reads the tracker and the worktrees rather than a handoff file — so put what it cannot see (what you were about to do, and what you learned) on the ticket, and leave what it can see out.
