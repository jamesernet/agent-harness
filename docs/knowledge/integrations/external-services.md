---
type: Concept
title: External services
description: The outside services and tools the skills and hooks reach for, and what each needs from the machine.
tags: [integrations, skills]
generated: { by: process:codex-portable-setup, at: 2026-12-29T12:30:56Z }
status: draft
sources:
  - id: catalogue
    resource: https://github.com/jamesernet/agent-harness/blob/6fbc7dc87b5e8f7c5bb677cbdc9f8792775fb3f7/skills/README.md
    title: "Skill catalogue, What depends on things outside this repository"
  - id: motion
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/create-motion/references/setup.md
    title: "create-motion setup"
  - id: perf
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/vendor/web-perf/SKILL.md
    title: "Vendored web-perf skill"
  - id: hook
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/bin/git-hooks/pre-commit
    title: "Git pre-commit backstop"
  - id: readme
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/README.md
    title: "Original README, Provider accounts, now in the operations reference"
  - id: ux
    resource: https://github.com/jamesernet/agent-harness/blob/fd55406ca66b8b87603ebb57481395be2ecefb1a/skills/review-product-ux/SKILL.md
    title: "review-product-ux skill"
  - id: opinion
    resource: https://github.com/jamesernet/agent-harness/blob/e335b7beb14b0b83e388759d86c3b59f6c03dc5f/skills/get-second-opinion/SKILL.md
    title: "get-second-opinion skill"
  - id: delegate
    resource: https://github.com/jamesernet/agent-harness/blob/e335b7beb14b0b83e388759d86c3b59f6c03dc5f/bin/agent-delegate.sh
    title: "Delegation helper"
---

# External services

Most of this repository is self-contained. These are the places it reaches
outside, and the catalogue keeps the list for skills.[^catalogue]

| Used by | Reaches | Needs |
|---|---|---|
| `create-motion` | Google's Gemini API, for video, images and animation code | `GEMINI_API_KEY` in the environment; the video path is paid[^motion] |
| `get-second-opinion` | the other coding agent's command-line tool (Codex or Claude Code), and the Grok command-line tool or Google's Gemini API when the user names it | that tool signed in, or `GEMINI_API_KEY` for Gemini, which is billed per token; Grok and Gemini receive the code, so each stops where the work context forbids code egress and asks the user where it does not say[^opinion] |
| `delegate codex --local` | a model server on this machine, Ollama or LM Studio | the server running on a loopback address, and a verdict other than `refuse` from `agent-harness models check`[^delegate] |
| `setup-org-profile` | the organization on GitHub | the `gh` command-line client with access to the org[^catalogue] |
| the intake pipeline | an issue tracker | the `gh` or `glab` command-line client, or local Markdown[^catalogue] |
| `site-visual-baseline` | a browser | a suitable project-supplied capture tool, otherwise Playwright[^catalogue] |
| `review-product-ux` | a browser | whatever page-driving tool the agent has; in Claude Code, the Chrome extension[^ux] |
| `web-perf` | Chrome's developer tools | the Chrome DevTools MCP server, which the skill checks for first[^perf] |
| `review-prose` | the applicable author or organization voice guide | a file supplied with the project or task[^catalogue] |
| the Git backstop | `gitleaks`, a secret scanner | optional; skipped when absent[^hook] |
| account routing | `direnv` | it carries the account variable into the session[^readme] |

`site-visual-baseline` works with a suitable project-supplied capture tool or
Playwright. `tech-due-diligence` can use project or engagement playbooks without
requiring another repository. `review-shopify-storefront` still prefers Site
Scan and says how to work without it.[^catalogue]

Nothing here stores a credential. A key is read from the environment by the
skill that needs it, and a project declares only the *names* of its secrets; see
[Environment declaration](../environments/environment-declaration.md).

The cloud provider is a special case: a project may declare an AWS profile by
name, and the checks compare names without ever calling the provider. See
[Session preflight](../environments/session-preflight.md).

Services reached through a provider account's own connectors are a separate
matter; see [Account connectors](account-connectors.md).

[^catalogue]: Skill catalogue, What depends on things outside this repository, `skills/README.md`.
[^motion]: create-motion setup, `skills/create-motion/references/setup.md`.
[^perf]: Vendored web-perf skill, `vendor/web-perf/SKILL.md`.
[^hook]: Git pre-commit backstop, `bin/git-hooks/pre-commit`.
[^readme]: Original README, Provider accounts; now in `docs/operations.md`, Provider accounts.
[^ux]: review-product-ux skill, `skills/review-product-ux/SKILL.md`.
[^opinion]: get-second-opinion skill, `skills/get-second-opinion/SKILL.md`.
[^delegate]: Delegation helper, `bin/agent-delegate.sh`.
