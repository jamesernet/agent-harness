# Subagent models

Launch every subagent on the smallest model that can do
the work, named explicitly and, unless a bullet below says otherwise, smaller
than your own. Never let one inherit your model silently.
- Rank models largest first. Claude: `fable`, `opus`, `sonnet`, `haiku`. Codex,
  by version: gpt-6.3, gpt-6.2, gpt-6.1, then older versions such as
  `gpt-6-luna`. Models of one Codex version are not ranked against each other.
- Across the two tools, compare by tier: `fable` with gpt-6.3, `opus` with
  gpt-6.2, `sonnet` with gpt-6.1, `haiku` with `gpt-6-luna` and older. A model
  in a lower tier is smaller. The pairing is a working judgment, not a
  measurement.
- Unless a bullet below allows it, ask the user before launching a subagent on
  a model equal to or larger than yours. Say what the task is, why a smaller
  model is not enough, which model you propose and how many agents.
- Unless a bullet below allows it, if you cannot select a smaller model, or
  cannot tell which model is smaller, ask. Do not fall back to your own model.
- An approval covers only the scope you stated. A missing tool or browser access
  is not a reason to upgrade the model without asking.
- A managed agent's pinned model, such as `implementer` on `sonnet`, counts as
  your choice when it is no larger than yours. Launch it without asking. This
  does not apply to the two kinds of work in the next bullet, which follow that
  bullet only.
- Only two kinds of work keep the session model, and they do so without asking:
  a fresh reviewer whose verdict gates a merge (the `reviewer` agent), and
  codebase-design's design-it-twice agents. Always launch them with the session
  model named, whether or not a default subagent model is configured: pass it
  at launch, or use a role that pins it. If you can do neither, or the role pins
  a model other than yours, ask. A review of a pull request that has already
  merged gates no merge, so it is not covered: ask before running it on a model
  equal to or larger than yours, even through a role that pins or inherits
  that model. `agents/README.md` in agent-harness records
  why. Nothing else qualifies by declaring itself an exception.
- A run of the other coding agent, through `agent-harness delegate` or
  get-second-opinion, is a subagent too. Name its model with that tool's
  option (`agent-harness delegate` requires `--model`) and compare it with
  yours by tier.
