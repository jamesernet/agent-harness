# Public references

The public sources behind parts of the harness, and a few tools worth evaluating.
Each entry says how it relates to the repository. A reference is background;
an adapted idea informs our own material; an upstream supplies material we use.
The watchlist records candidates that have not been adopted.

These links do not claim blanket compliance with a guide or specification.
The repository's rules, procedures and licensing records describe what we
actually ship. Public documentation can change; check it against the version
of a tool you are using.

## Prompting

| Source | Relationship and use here |
|---|---|
| [DAIR.AI Prompt Engineering Guide](https://github.com/dair-ai/Prompt-Engineering-Guide), especially [prompt elements](https://www.promptingguide.ai/introduction/elements) | Adapted ideas: instruction, context, input and output inform the [prompt starters](../templates/prompts/README.md). An educational guide; we choose the parts relevant to each task. |

The starters add task-specific constraints and success criteria. They are
original scaffolding, and can be copied into a chat or used to frame work for
an agent. They do not require loading the linked guide during every task.

## Harness guidance

The [operating principles](agentic-operating-principles.md) explain the harness's
boundaries and enforcement choices. Its [deliverable standards](../standards/README.md)
govern the results of a task:

- [Findings and evidence](../standards/findings-and-evidence.md): basis,
  certainty, severity and finding state, with mappings for existing skill labels.
- [Written deliverables](../standards/written-deliverables.md): provenance,
  structure, coverage and verification for reports and decision documents.

The [prompt starters](../templates/prompts/README.md) frame the request.
[Report](../templates/deliverables/report.md) and
[decision-memo](../templates/deliverables/decision-memo.md) templates structure
the resulting document. Follow the canonical standards and their stated project
differences instead of copying their rules into each prompt.

## Agent formats and integrations

| Source | Relationship and use here |
|---|---|
| [AGENTS.md](https://agents.md/) | Format reference for repository instructions. The harness generates a Codex adapter and keeps this repository's own instructions in [AGENTS.md](../AGENTS.md); see [source to installed](knowledge/install/data-flow.md). |
| [Agent Skills specification](https://agentskills.io/specification) | Format reference for skill directories, `SKILL.md` metadata and supporting resources. Our [skill catalogue](../skills/README.md) describes the procedures and provider-specific fields we use. |
| [Model Context Protocol](https://modelcontextprotocol.io/docs/getting-started/intro) | Protocol reference for tools and context exposed to agents. Our [MCP declarations](knowledge/integrations/mcp-declarations.md) name expected servers; the harness does not install or configure those servers. |

## Existing upstream sources

| Source | Relationship and use here |
|---|---|
| [mattpocock/skills](https://github.com/mattpocock/skills) | Adapted upstream: seeded the design, intake pipeline, TDD and domain-modeling families. See the [catalogue attribution](../skills/README.md#attribution-and-licence) and [upstream notice](../skills/LICENSE.upstream). |
| [cloudflare/skills](https://github.com/cloudflare/skills) | Vendored upstream: `web-perf` is installed by selected bundles. [Vendor documentation](../vendor/README.md) and the [lock file](../vendor.lock.json) record the source, pinned revision and content hash. |

[Licensing](../LICENSING.md) records the ownership and licence boundaries.
Follow the existing vendor update procedure when updating a vendored source.

## Git

**Status: reference stub.** Start with the official [branch](https://git-scm.com/docs/git-branch)
and [worktree](https://git-scm.com/docs/git-worktree) manuals for Git's mechanics.
Git is an existing harness dependency; our [Git workflow](../rules/git-workflow.md)
is the authority for branching, isolated sessions, merge proof and cleanup.
The [worktree helper](../bin/worktree.sh) implements the repository's layout.

This stub links the foundations for future guidance; it adds no workflow policy.

## Connectivity and remote access

**Status: reference stub.** Background for reaching Git remotes, model APIs
and MCP services. These sources explain the underlying concepts; they do not
establish a network configuration or access policy for the harness.

- [Cloudflare's DNS overview](https://www.cloudflare.com/learning/dns/what-is-dns/): name resolution.
- [MDN's HTTP overview](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Overview) and [Cloudflare's TLS overview](https://www.cloudflare.com/learning/ssl/transport-layer-security-tls/): web requests and transport security.
- [curl tutorial](https://curl.se/docs/tutorial.html): HTTP connections and proxies.
- [OpenSSH manuals](https://www.openssh.org/manual.html): SSH clients, authentication and configuration.
- [Tailscale quickstart](https://tailscale.com/docs/how-to/quickstart) and [WireGuard quickstart](https://www.wireguard.com/quickstart/): optional VPN references; neither is an adopted harness dependency.

Portable explanations belong here. Machine-specific VPN and proxy setup belongs
in workstation; private endpoints and access requirements belong with their
owning project. The harness's [environment checks](knowledge/environments/environment-declaration.md)
are local checks and do not prove network reachability or access permissions.

## Tooling watchlist

These are candidates for evaluation, with no integration or dependency added.
The review date records a documentation review, not a successful tool trial.

| Candidate | Why evaluate it | Status | Last reviewed |
|---|---|---|---|
| [Promptfoo](https://www.promptfoo.dev/docs/intro/) | Compare prompt variants against task-specific cases and assertions before treating a template change as an improvement. | Candidate; not trialled in the harness | 2026-12-12 |
| [GitHub Spec Kit](https://github.com/github/spec-kit) | Compare its specification and task scaffolding with our existing [intake pipeline](../skills/README.md#intake-pipeline) before adopting any additional workflow. | Candidate; not trialled in the harness | 2026-12-12 |

Keep this list small. Add an entry with a concrete use case and review date;
update its status and repository links when an evaluation leads to adoption or
rejection. Record any resulting work in the issue tracker.
