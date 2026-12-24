# Agents

The three things called an agent here, which are installed and which are copied out, how one running session reaches another, and how one hands the other agent a slice of work.

- [Cross-agent workflow](cross-agent-workflow.md): How one install configures Claude Code and Codex alike, and the three ways their sessions work together, with a diagram of the routes.
- [Managed agents](managed-agents.md): The subagent definitions the harness installs into Claude accounts and renders into Codex accounts, so delegated work has a default model, effort and turn budget.
- [Subagent models](subagent-models.md): How an agent chooses the model a subagent runs on, by its role or, for work no role covers, against its caller, and where each model setting is defined and installed for Claude Code and Codex.
- [Agent templates](agent-templates.md): Single-file personas a project copies into its own agent directory and then deepens against real work.
- [Teams](teams.md): Several personas with a shared brief and their own runtime, copied whole into an organisation's repository.
- [Session messages](session-messages.md): How a Claude Code or Codex session reaches another on the same machine by session name, with a fixed set of messages whose record stays on the PR or ticket.
- [Session message principles](session-message-principles.md): The core principles that govern how agent sessions talk to each other, with the terms they use.
- [Delegation to the other agent](delegation.md): How a Claude Code or Codex session hands one slice of a ticket to the other agent's CLI, sandboxed in a worktree of its own, and keeps every commit, push and PR for itself.
- [Review and merge](review-and-merge.md): Who authors a pull request, who reviews it and who merges it, and the records that pass between them, with a diagram of the sequence.
- [Ticket lifecycle](ticket-lifecycle.md): The states a ticket passes through from triage to cleanup, and the comment, label or commit each step leaves, with a diagram.
