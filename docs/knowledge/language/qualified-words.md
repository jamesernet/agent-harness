---
type: Concept
title: Words that are always qualified
description: Profile, context, policy, hook, target and standard each had several meanings; the qualified forms that replace them, and those for agent and brief where they could be misread.
tags: [language, vocabulary]
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-18T07:40:14Z }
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
    title: "Original README, Provider accounts, now in the operations reference"
  - id: handoff
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/rules/handoff-and-briefs.md
    title: "Handoff and briefs rule"
  - id: subagent-rule
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/rules/behavioral-guidelines.md
    title: "Behavioral guidelines, subagent models"
  - id: triage-brief
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/skills/triage/AGENT-BRIEF.md
    title: "Writing agent briefs"
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/docs/repository-policy.md
    title: "Repository policy, the briefs key"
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
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/templates/teams/opinion-gallery/README.md
    title: "opinion-gallery"
  - id: motion
    resource: https://github.com/jamesernet/agent-harness/blob/b125f0831b473bbc4fe67c740a413e791ecb2693/skills/create-motion/SKILL.md
    title: "create-motion, code animation"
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
| subagent | a run that a session starts for one task, such as a reviewer; a run of the other coding agent through `agent-harness delegate` or a second opinion counts as one too[^subagent-rule] | "agent" for that run |
| [managed agent](../agents/managed-agents.md) | a subagent definition under `agents/` that install puts in each account | "agent" for the definition |
| [agent template](agent-template-and-team.md) | a persona a project copies into its own agent directory | "agent" or "agent profile" for the copied file |
| ticket | the issue or pull request an agent works from, and the source of truth | a bare "brief" for the issue |
| agent brief | the structured comment posted on the ticket when it is ready for an agent, which is the contract | a bare "brief" for the comment |
| working brief | a copy committed under `docs/briefs/` in a repository that keeps one | a bare "brief" for the file |
| reviewer brief; the brief for a delegated child, an implementer or a second opinion | the prompt or file a fresh subagent starts from | a bare "brief" for that prompt |
| org brief | `shared.md` in the opinion-gallery team, which every persona reads | "team brief" |
| animation brief | the design spec `create-motion` writes before a code animation | a bare "brief" for the spec |

The rules name the agent brief two ways: the handoff rule says it is the
ticket, and the triage skill says it is a comment posted on the ticket, which
becomes the contract.[^handoff][^triage-brief] Both put it on the tracker.

The ticket and a brief for a fresh agent follow opposite rules. The ticket is
the source of truth. Where a repository keeps a working brief, the tracker wins
any disagreement; where it declares `"briefs": "tracker"`, nothing restates the
ticket, because a copy drifts from it.[^handoff][^policy] A brief for a fresh
agent is written out, because it starts from nothing else: a reviewer brief
quotes the pull request's claims and every open finding it must test, and a
delegation brief states the slice and links the ticket.[^rmq-brief][^delegate]
An implementer brief is the implementer's contract, which it may not
widen.[^implementer] The org brief and the animation brief are neither: one
belongs to the team's own runtime, the other specifies a piece of
work.[^teams][^motion]

Where a frozen identifier uses one of these words in the old sense, the
identifier stays and the prose uses the qualified form. See
[Frozen names](frozen-names.md).

[^adr]: ADR-003, naming.
[^adr1]: ADR-001, repository rename.
[^readme]: Original README, Provider accounts; now in `docs/operations.md`, Provider accounts.
[^handoff]: Handoff and briefs rule, `rules/handoff-and-briefs.md`.
[^rmq-brief]: Briefing a reviewer, `skills/review-merge-queue/BRIEF.md`.
[^delegate]: delegate-to-other-agent, step 3, `skills/delegate-to-other-agent/SKILL.md`.
[^implementer]: Managed implementer agent, `agents/implementer.md`.
[^subagent-rule]: Behavioral guidelines, subagent models, `rules/behavioral-guidelines.md`.
[^triage-brief]: Writing agent briefs, `skills/triage/AGENT-BRIEF.md`.
[^policy]: Repository policy, the briefs key, `docs/repository-policy.md`.
[^teams]: opinion-gallery, `templates/teams/opinion-gallery/README.md`.
[^motion]: create-motion, code animation, `skills/create-motion/SKILL.md`.
