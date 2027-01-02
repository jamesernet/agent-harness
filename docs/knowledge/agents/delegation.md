---
type: Concept
title: Delegation to the other agent
description: How a Claude Code or Codex session hands one slice of a ticket to the other agent's CLI, sandboxed in a worktree of its own, and keeps every commit, push and PR for itself.
tags: [agents, delegation, guardrails]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-16T12:00:00Z }
status: draft
sources:
  - id: issue
    resource: https://github.com/jamesernet/agent-harness/issues/317
    title: "An orchestrator can delegate one slice to the other agent (Claude ⇄ Codex) without widening its access"
  - id: local
    resource: https://github.com/jamesernet/agent-harness/issues/752
    title: "delegate codex can run a slice on a local model on this machine, through Codex's local provider, with no fallback to a hosted provider"
  - id: executor
    resource: https://github.com/jamesernet/agent-harness/issues/771
    title: "delegate refuses CODEX_EXEC_SERVER_URL for every Codex child, not only a --local one"
  - id: missing
    resource: https://github.com/jamesernet/agent-harness/issues/788
    title: "delegate --local: a down server fails with no fallback, and a missing Ollama model is pulled, not refused, as observed on the #752 trial"
---

# Delegation to the other agent

Delegation runs the other coding agent's CLI once, on one slice of a ticket
the caller has claimed, through `agent-harness delegate` (`bin/agent-delegate.sh`).[^issue] The child
works in a linked worktree of its own, and its work comes back as a patch. The
caller reads the report and the patch, applies the patch in a worktree of its
own, and commits, pushes and opens the PR there under its own gates. It runs
nothing in the child's worktree, following the `delegate-to-other-agent` skill
(`skills/delegate-to-other-agent/SKILL.md`).[^issue] `delegate` requires
`--model`: the caller names the child's model, and the child never runs on its
account's default. The [subagent model rule](subagent-models.md) says how to
choose it.

The child cannot take an outward or irreversible action, because the caller's
gates would not see it.[^issue] A Codex child runs in Codex's
`workspace-write` sandbox with the network off. It runs without the account's
config, MCP servers or rules, and without the features whose tools act outside
that sandbox, such as ChatGPT apps and browser use. It is not started while
`CODEX_EXEC_SERVER_URL` is set, because a remote executor would run its
commands outside that sandbox.[^executor] A Claude child runs with Claude
Code's own Bash sandbox and no unsandboxed retries. Both the sandbox and the
edit tools are denied the repository's `.git`. Measured with the shipped
flags, neither child could push, reach the network, call `gh`, stage, commit,
move a ref, or write outside its worktree and a temporary directory.[^issue] A
child cannot delegate again: `AGENT_HARNESS_DELEGATION_DEPTH` is set in it,
and the helper refuses when it is set.[^issue]

A Codex child can also run on a model served on this machine: `--local ollama`
or `--local lmstudio` adds Codex's own local provider to the same sandboxed
run, with the account's config still ignored. The endpoint must be this
machine, so `delegate` refuses a `CODEX_OSS_BASE_URL` whose host is not
loopback, and runs the child without proxy variables. It does not read system
or managed Codex configuration. The model first meets `agent-harness models check`, and a `refuse` verdict
stops the run. An LM Studio server that is down fails the run, which
`delegate` does not retry.[^local] Ollama downloads a model it does not have when
Codex asks for it, so with `--local ollama` the helper first asks the server for
its models, and refuses when none come back, so a down Ollama server stops the run before
the child starts, or when the model is not listed under the name given, tag
included.[^missing]

The child's report follows a fixed schema: a summary, the files changed, each
check with its exit status, and open questions. Afterwards the helper fails a
child that touched the `.git` pointer or the git config, staged anything,
moved the branch, or created a git repository of its own. It refuses a repository with submodules. It checks the report against the schema and against the
patch.[^issue] Running the child's checks, or committing its work, runs its
code with the caller's access, so the caller reads the patch first. Files git
ignores never reach the patch.

Not to be confused with a [session message](session-messages.md), which reaches
a session that is already running and hands it no work. Nor with
`get-second-opinion`, which asks the other agent to read and never to write.
Nor with a handoff, which passes a whole ticket to another session to own.

[^issue]: Issue #317, the design and the sandbox spike.
[^local]: Issue #752; the option and the endpoint rule were decided there, refining #741 decision 6.
[^executor]: Issue #771, found by the gating review of #752's pull request.
[^missing]: Issue #788, from the recorded local trial on #752; the owner chose the check there.
