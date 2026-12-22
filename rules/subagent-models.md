# Subagent models

Launch each subagent on the smallest capable model, named explicitly and smaller than the session model. Never let it silently inherit the session model.

- Rank Claude models `fable`, `opus`, `sonnet`, `haiku`; Codex models by version: gpt-6.3, gpt-6.2, gpt-6.1, then older versions such as `gpt-6-luna`. Models of one Codex version are not ranked against each other. Across tools, compare `fable` with gpt-6.3, `opus` with gpt-6.2, `sonnet` with gpt-6.1, and `haiku` with `gpt-6-luna` and older. A lower tier is smaller; this is a working judgment, not a measurement.
- Ask before launching on an equal or larger model, or when no smaller capable model can be named. State the task, why a smaller model will not do, the proposed model and agent count. Approval covers only that scope. Missing tools or browser access do not justify a larger model.
- A managed agent's pin, such as `implementer` on `sonnet`, counts as your choice when no larger than yours; still choose the smallest capable pin.
- Only a fresh reviewer whose verdict gates a merge and codebase-design's design-it-twice agents keep the session model without asking. Always name that model at launch, whether or not a default is configured. If you cannot name it or the role pins another model, ask. A review of an already merged pull request is not merge-gating and follows the ordinary size rule. `agents/README.md` records why.
- A run of the other coding agent through `agent-harness delegate` or get-second-opinion is a subagent too. Name the model with the tool option (`agent-harness delegate` requires `--model`) and compare by tier.
