---
type: Concept
title: Media skills
description: The one family the all bundle leaves out, because it bills per use; installed only when its bundle is named.
tags: [skills, family, media]
generated: { by: claude-code/claude-fable-5-2, at: 2026-11-28T06:00:00Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/README.md
    title: "Skill catalogue"
  - id: setup
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/create-motion/references/setup.md
    title: "create-motion setup"
---

# Media skills

One skill today: `create-motion` makes short rendered video, longer videos
planned shot by shot, and code animations that ship inside a page.[^catalogue]

It is the one family kept apart because it bills per use; `get-second-opinion`,
in the core bundle, also bills per token, but only on its Gemini route. It needs an API key for the
model provider, and the video path has no free tier; a render is refused until
the price it will bill has been confirmed back to it.[^catalogue][^setup]

For that reason it lives in the `metered` [bundle](bundles.md), which is never
part of `all`. It arrives only when the bundle is named, and stays only if the
name is kept in configuration, because a one-off flag is undone by the next
plain install.[^catalogue]

The skill is named for what it makes, not for the provider; see
[Naming a skill](naming-rule.md). The provider and its key are listed under
[External services](../integrations/external-services.md).

[^catalogue]: Skill catalogue, `skills/README.md`.
[^setup]: create-motion setup, `skills/create-motion/references/setup.md`.
