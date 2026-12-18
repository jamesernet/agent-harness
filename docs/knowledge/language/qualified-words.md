---
type: Concept
title: Words that are always qualified
description: Profile, context, policy, hook, target and standard each had several meanings; the qualified forms that replace them, and those for agent and brief where they could be misread.
tags: [language, vocabulary]
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-10T22:00:00Z }
status: draft
sources:
  - id: adr
    resource: https://github.com/jamesernet/agent-harness/issues/159
    title: "ADR-003, naming"
  - id: adr1
    resource: https://github.com/jamesernet/agent-harness/issues/21
    title: "ADR-001, repository rename"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "README, Provider accounts"
  - id: handoff
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/rules/handoff-and-briefs.md
    title: "Handoff and briefs rule"
  - id: rmq-brief
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/skills/review-merge-queue/BRIEF.md
    title: "Briefing a reviewer for one pull request"
  - id: delegate
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/skills/delegate-to-other-agent/SKILL.md
    title: "delegate-to-other-agent, step 3"
  - id: implementer
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/agents/implementer.md
    title: "Managed implementer agent"
  - id: teams
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/templates/teams/README.md
    title: "Teams"
---

# Words that are always qualified

Several words drifted into more than one meaning each. They are now written
with a qualifier, every time.[^adr]

| Say | For | Not |
|---|---|---|
| [repository profile](repository-profile.md) | `personal` or `client` in the policy file | a bare "profile" |
| AWS profile | a named AWS credential profile | a bare "profile" |
| [work context](work-context.md), work-context file | the identity and security boundary, and its TOML | "profile" or "context" for that file |
| [repository policy](repository-policy.md) | `.llmctx.json` and its keys | "policy" for model limits or work-context rules |
| Claude hook, Git hook | which tool runs it | a bare "hooks" |
| [hosting target](hosting-target.md) | a kind of deployment destination | "target" for a publish destination |
| [deliverable standard](deliverable-standard.md) | a document under `standards/` that says how one kind of deliverable is made | "the standard" for what `agent-harness repo diff` compares against |

The rule for "profile" is older than the rest: it was set when the repository
was renamed and had drifted since.[^adr1] The README states why an account, a
repository profile and a work context are three different things.[^readme]

`workstation` is written lowercase, as the repository's name.

`standard` as a `level` value in a work-context file is a setting, not prose,
and stays as written.

## Agent and brief

"Agent" and "brief" are ordinary words in this field, and prose about agents in
general keeps them bare. Where more than one of the meanings below could be
read, write the qualified form.

| Say | For | Not |
|---|---|---|
| Claude Code, Codex, or the other coding agent | the tool a session runs in | "agent" where a session or a subagent could be meant |
| session | one running conversation of a coding agent, reached by its name ([Session messages](../agents/session-messages.md)) | "agent" for one running conversation |
| subagent | a run that a session starts for one task, such as a reviewer | "agent" for that run |
| [managed agent](../agents/managed-agents.md) | a subagent definition under `agents/` that install puts in each account | "agent" for the definition |
| [agent template](agent-template-and-team.md) | a persona a project copies into its own agent directory | "agent" or "agent profile" for the copied file |
| ticket (the rules also say agent brief) | the issue an agent works from | a bare "brief" for the issue |
| reviewer brief, delegation brief, implementer brief | the prompt or file a fresh subagent or delegated child starts from | a bare "brief" for that prompt |
| team brief | the document all of a team's personas read | a bare "brief" |

The two kinds of brief follow opposite rules. The ticket is pointed at and
never restated, because a copy drifts from it.[^handoff] A brief for a fresh
agent is written out, because it starts from nothing else: a reviewer brief
quotes the pull request's claims and every open finding it must test, and a
delegation brief states the slice and links the ticket.[^rmq-brief][^delegate]
An implementer brief is the implementer's contract, which it may not
widen.[^implementer] A team brief belongs to the team's
own runtime and inherits nothing from the rules.[^teams]

Where a frozen identifier uses one of these words in the old sense, the
identifier stays and the prose uses the qualified form. See
[Frozen names](frozen-names.md).

[^adr]: ADR-003, naming.
[^adr1]: ADR-001, repository rename.
[^readme]: README, Provider accounts, `README.md`.
[^handoff]: Handoff and briefs rule, `rules/handoff-and-briefs.md`.
[^rmq-brief]: Briefing a reviewer, `skills/review-merge-queue/BRIEF.md`.
[^delegate]: delegate-to-other-agent, step 3, `skills/delegate-to-other-agent/SKILL.md`.
[^implementer]: Managed implementer agent, `agents/implementer.md`.
[^teams]: Teams, `templates/teams/README.md`.
