---
type: Concept
title: Work-context file
description: The private TOML policy view read by environment checks and the Claude model-limits command.
tags: [environments, work-context]
generated: { by: codex/gpt-6.1-sol, at: 2026-12-23T13:29:33Z }
status: draft
sources:
  - id: operations
    resource: https://github.com/jamesernet/agent-harness/blob/891badcf8196518fa141d2ec024a0af94101145b/docs/operations.md
    title: "Operations reference, Environments"
  - id: lib
    resource: https://github.com/jamesernet/agent-harness/blob/891badcf8196518fa141d2ec024a0af94101145b/bin/lib/context-policy.sh
    title: "Work-context policy reader"
  - id: apply
    resource: https://github.com/jamesernet/agent-harness/blob/891badcf8196518fa141d2ec024a0af94101145b/bin/context-apply.sh
    title: "Model limits renderer"
  - id: scope
    resource: https://github.com/jamesernet/agent-harness/issues/489
    title: "The harness's policy view and workstation schema ownership"
---

# Work-context file

For this harness, a work-context file supplies the policy view needed by two
readers. `templates/work-context.example.toml` shows that view; the workstation
or personal configuration owns the full schema for a
[work context](../language/work-context.md), including identities, paths and
provider bindings.[^scope]

A workstation may generate the policy view or bind an existing private file;
a person without a workstation can write it by hand. Environment checks find
it through the machine-local Git key `llmctx.contextProfile`, set locally or
supplied for a directory tree by a conditional include.[^scope][^operations]

**The environment check** reads one file through `bin/lib/context-policy.sh`;
it never combines a definition and a binding. It parses `[context] id`, the
ambient and step-up AWS profiles in `[cloud] aws_profile` / `aws_write_profile`,
and `[ai] agents_allowed` / `allow_code_egress`. Legacy `[aws] default_profile`
/ `write_profile` remain accepted, but contradictory spellings and identical
ambient and step-up profiles are invalid.[^lib] These are checks against a
declaration; they do not prove IAM permissions or constrain MCP execution.[^operations]

**`agent-harness context apply`** reads `[providers.claude] account`, `models`,
`max_effort` and `policy`. It renders model limits into a registered Claude
account's settings as `availableModels`, `enforceAvailableModels` and
`maxEffortLevel`, preserving other settings. `--check` reports drift without
writing. A disabled policy prevents applying limits; omitting a limit removes
that restriction, and at least one limit is required.[^apply]

With `--binding`, `context apply` takes model limits and policy from the
definition and the account from the binding, defaulting to the context ID.
The binding's `[binding] context` must match the definition's `[context] id`.
It refuses misplaced provider fields, `shared_with` bindings, and `mode` in
either split file. The combined-file input still accepts legacy `mode`, with
`mode = "disabled"` preventing application. `client apply` remains a
compatibility alias, and the legacy `[ai]` model-policy input is still
accepted.[^apply]

The check at session start that uses this file is
[Session preflight](session-preflight.md).

[^operations]: Operations reference, `docs/operations.md`, Environments.
[^lib]: Work-context policy reader, `bin/lib/context-policy.sh`.
[^apply]: Model limits renderer, `bin/context-apply.sh`.
[^scope]: Policy-view scope and schema ownership, issue #489.
