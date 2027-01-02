# Subagent models

A subagent is sized by its role, not by whoever launches it. Name its model
at launch, and never let one inherit your model silently.
- **A managed role runs on the model its definition pins, whoever launches
  it.** The routing table in agent-harness's `agents/README.md` records each
  role's pin. Launch it without asking, even when the pin is equal to or
  larger than your own model. On Claude Code the pin holds while
  `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset: set to `1`, it made the
  default subagent model replace a pin (#568). `doctor`, run with the
  agent-harness command named in your tool adapter, reports what each
  account's settings declare for the force variable.
- **Ask before launching a role above its pin.** Say what the task is, why the
  pin is not enough, which model you propose and how many agents.
- **The gating roles' pin is the session model:** a fresh reviewer whose
  verdict gates a merge (the `reviewer` agent), the `integration-reviewer`
  whose verdict gates closing a parent plan, and codebase-design's
  design-it-twice agents. Always launch them with the session model named,
  whether or not a default subagent model is configured: pass it at launch, or
  use a role that pins it. If you can do neither, or the role pins a model
  other than the session's, ask. On Claude Code, first check that
  `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset in your environment: set, it
  can replace a role's pin and its `inherit` with the default subagent model
  (#568), so ask before launching a gating role.
- **Only the main session launches a gating role.** A subagent that needs a
  gating review or a design reports back, and the session above it dispatches
  one.
  The `reviewer` and `integration-reviewer` agents count as gating roles.
  A managed orchestrator running as the main session is a main session.
- **A merge-gating review may be a run of the other coding agent**: Codex
  launched from a Claude Code session, or Claude Code from a Codex session.
  It runs on the other tool's model at the session model's tier in the
  pairing below, named at launch, and needs no question, as a native gating
  launch needs none. Only the main session launches it. If the other tool
  cannot run a model at that tier, or the session model has no tier, ask. It
  is briefed as any gating review is, with no authoring context, and changes
  nothing outside a throwaway copy of the pull request's head, as
  review-merge-queue's `BRIEF.md` says; where that file gives no command for
  the other tool, ask. The session posts its verdict. A run of any other
  family is never a gating review.
- **A per-PR review of a pull request that has already merged gates no merge**, so it
  is not sized as a gating launch. Size it as work no role covers: ask before
  running it on a model equal to or larger than yours,
  even through a role that pins or inherits that model.
- **Work no role covers runs on the smallest model that can do it**, smaller
  than your own. Ask before launching it on a model equal to or larger than
  yours. If you cannot select a smaller model, or cannot tell which model is
  smaller, ask. Do not fall back to your own model. Where
  `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is unset, a machine's default subagent
  model only supplies a model when a launch names none; the launch is still
  measured against yours.
- An approval covers only the action and the effects you described, as the
  behavioral guidelines' Approvals rule says of every approval. A missing tool
  or browser access is not a reason to upgrade the model without asking.
- A role is a definition in agent-harness's `agents/` with a row in its routing
  table, or one of the gating roles above. Nothing qualifies by declaring
  itself one.
- Rank models largest first. Claude: `fable`, `opus`, `sonnet`, `haiku`. Codex,
  by version: gpt-6.3, gpt-6.2, gpt-6.1, then older versions such as
  `gpt-6-luna`. Models of one Codex version are not ranked against each other.
- Across the two tools, compare by tier: `fable` with gpt-6.3, `opus` with
  gpt-6.2, `sonnet` with gpt-6.1, `haiku` with `gpt-6-luna` and older. A model
  in a lower tier is smaller. The pairing is a working judgment, not a
  measurement.
- Any other model, such as Grok, Gemini or a local model, has a tier only
  where this machine declares one, in the private file the Git key
  `llmctx.modelTiers` names. Before launching one, run `models check <model>
  --session <your model>` with the agent-harness command, in the repository,
  and follow its verdict: `run` goes ahead, `ask` asks, `refuse` stops. It
  also applies the work context's data rule: a hosted model needs code egress
  allowed, and only a model declared local runs where egress is off.
- Any other run of the other coding agent, through `agent-harness delegate`
  or get-second-opinion, is a subagent too, and no role covers it. Name its
  model with that tool's option (`agent-harness delegate` requires `--model`)
  and compare it with yours by tier.
