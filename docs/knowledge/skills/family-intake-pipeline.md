---
type: Concept
title: Intake pipeline skills
description: The slash-only skills that carry work from a session's start through an issue, a worktree and a review to a handoff.
tags: [skills, family, workflow]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/skills/README.md
    title: "Skill catalogue"
  - id: policy
    resource: https://github.com/jamesernet/agent-harness/blob/522ea473fdc7843a4baf2c93f4819679cfcb0270/docs/repository-policy.md
    title: "Repository policy reference, mergePolicy"
---

# Intake pipeline skills

These run in an order: session start, issue, triage, slices, worktree,
implementation, review, handoff. All are invoked by typing the name, never
loaded from a phrase, because most of them write to a tracker or start a
branch.[^catalogue]

| Step | Skill |
|---|---|
| Set a repository up once | `setup-skills` |
| Open a session and pick what to do | `start-a-session` |
| Decide what an issue is | `triage` |
| Turn a plan into slices | `to-issues` |
| Take one slice from issue to handoff | `grab` |
| Review the open pull requests | `review-merge-queue` |
| Hand a session on | `handoff` |
| Close sessions without losing work | `close-out` |

`setup-skills` writes per-repository notes that the others read, so none of them
hardcodes where a repository keeps its tracker, labels or briefs.[^catalogue]

`review-merge-queue` ends as the repository's `mergePolicy` says: it may record a
verdict and stop, or merge on a clean one.[^policy] That key is explained under
[Policy resolution](../guardrails/policy-resolution.md).

The pipeline assumes a tracker a command-line client can reach; see
[External services](../integrations/external-services.md).

[^catalogue]: Skill catalogue, `skills/README.md`.
[^policy]: Repository policy reference, mergePolicy, `docs/repository-policy.md`.
