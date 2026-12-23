# Runner adapters keep inference and permission policy separate

**Status:** for review, draft 3 · **As of:** 2026-12-23 · **Baseline:** `main` at `6a8053c` and upstream Grok source at `2bdd1d6` · **Scope:** runner outputs, isolated Grok discovery and qualification recipes · **Author:** Codex

The harness supplies portable instructions and inspectable integration output.
The runner executes tools, an inference provider serves a model, and a private
work context authorizes where the work's data and actions may go. Selecting a
model endpoint does not select a permission boundary.

## Render instructions without installing

The commands below print to stdout. They write no account files, register no
account, and can run from a linked worktree. Review the result before using it
from a stable installed release: its references name that release's source path.
A render from a disposable worktree is not a durable installation.

```sh
bin/agent-harness runner render claude
bin/agent-harness runner render codex
bin/agent-harness runner render grok
bin/agent-harness runner describe grok
```

`render` uses the canonical adapter generator. Claude and Codex retain their
existing managed installation through `install`; Grok output is an explicit
instruction entry point, with no managed Grok hook or account installation.
`describe` returns JSON describing implementation coverage and always reports
`runtimeVerified: false`. It executes no runner, model or network call. A
declared mechanism does not prove that the active client loaded or enforced it.

When the skill catalogue is packaged with the source, each adapter links it on
demand. A small installed bundle therefore keeps the rest of the procedure
library discoverable without loading every skill description or body.

The Grok entry point links the canonical shared rules instead of concatenating
them into one rule file. The documented Grok limit is 10,000 characters per rule
file; a long concatenation can truncate requirements. Its entry point requires
reading the linked rules before work. Validate discovery with `grok inspect
--json` before relying on it. Grok can also discover Claude configuration; check
the actual sources for duplicate instructions and inherited tools.
[Grok CLI reference](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-shell/README.md#agentsmd)

## Observe Grok discovery in a disposable repository

Run this only after choosing a disposable repository containing public or fake
instructions. It invokes the selected native executable as `grok inspect
--json`; it does not install Grok or start a model. The helper creates and removes
an empty temporary home, clears inherited credentials and runner configuration
environment variables, and supplies only a small environment for the child.
It never consults the owner's Grok or Claude home. This is project discovery
under that isolated home, not the owner's effective configuration. Native
system-managed configuration can still apply; this helper is not a sandbox.

```sh
trial=$(mktemp -d /tmp/grok-discovery.XXXXXX)
mkdir "$trial/repo"
git -C "$trial/repo" init -q
bin/agent-harness runner render grok > "$trial/repo/AGENTS.md"
bin/agent-harness runner discover grok \
  --repo "$trial/repo" --expect AGENTS.md \
  --executable /path/to/grok --timeout 10 > "$trial/discovery.json"
```

Repeat `--expect` for each required instruction file, using paths relative to
the disposable repository. Name a nonempty, existing repository directory;
explicit `.` is allowed. Expected paths must name existing regular files using
their original OS spelling, before normalization. Invalid argument paths produce
a generic parser error and no discovery JSON record. Absolute paths, paths
escaping the repository, and disabled or
absent native instruction entries cannot pass; an existing expected file absent
from the native report returns structured `expected-instruction-missing`.
Native reported paths must also name regular files using their original
spelling before canonical paths can match the expected files.
The executable is a
single program name or path, never a shell command. Its dependencies must be
available on the system's default search path. Timeout defaults to 10 seconds
and accepts 1–60; a timeout kills the native process group. Inspection output
over 1 MiB is unsupported.

The [upstream inspection implementation at `2bdd1d6`](https://github.com/xai-org/grok-build/blob/2bdd1d6a6369de0e8c68132ea4539e9abd9e14a8/crates/codegen/xai-grok-shell/src/inspect/mod.rs)
was checked on 23 Dec 2026. It serializes `grokVersion`, `cwd`,
`projectTrusted`, `projectInstructions` and `configSources.layers` in camel case.
The helper validates the fields it uses and the discovery section arrays.
Duplicate JSON keys are unsupported. Present `configWarnings` and
`mcpConfigProblems` must be arrays of objects; nonempty valid arrays return
`native-config-incomplete`. The
README documents inspection but provides no stable JSON schema guarantee;
other shapes return `unsupported-output` and require a fresh source check.
The fixture follows that observed shape; it establishes no released-client
compatibility claim.

The JSON record contains a UTC `observedAt` timestamp, strictly formatted native
version, harness source revision when available, isolation declarations, active instruction count,
duplicate-path count, recognizable Claude-source count and expected-file match
booleans by argument index. It prints no instruction names, content, config
values, endpoints, repository paths or native stdout/stderr. Claude counts use
explicit vendor tags or recognizable path components; zero does not establish
that no inherited source exists. Duplicate counts detect paths, not repeated
content. Neither count is an automatic qualification verdict.
`sourceRevision` identifies harness HEAD when available; it does not attest
that the working tree was clean.

Exit 0 means the supported inspection shape reported a trusted project and
every expected instruction was present and enabled. Missing executables,
native failure, malformed or incomplete output, configuration warnings,
untrusted projects, missing instructions and timeout return nonzero with a
failure reason. `decisionQualified` and `executionQualified` stay false.
`runner describe grok` continues to report `runtimeVerified: false`.

The empty home contains no folder-trust grants. The pinned
[native trust gate](https://github.com/xai-org/grok-build/blob/2bdd1d6a6369de0e8c68132ea4539e9abd9e14a8/crates/codegen/xai-grok-shell/src/agent/folder_trust.rs)
can gate project instructions, so a release requiring a trust grant may return
`project-untrusted` for the example above. This helper neither grants trust nor
qualifies those releases' instruction discovery; that remains a separate
disposable-home native check using the selected release's verified trust flow.

## Required controls name their enforcement

The following describes harness implementation coverage. Active settings,
identity, scope and native behavior require a separate live check.

| Requirement | Claude Code | Codex | Grok integration output |
|---|---|---|---|
| Repository and task instructions | Generated `CLAUDE.md` | Generated `AGENTS.md` | Rendered `AGENTS.md` entry point |
| Branch and destructive-action policy | Managed policy hooks, subject to policy and hook operation | Trusted managed hook covers destructive actions and protected pushes | Behavioral instructions; no managed gate installed |
| Outward-write authorization | Managed outward hook for its documented command set | Behavioral instructions and native permissions | Behavioral instructions and native permissions |
| Environment preflight | Session notice and explicit `env session` | Trusted session notice and explicit `env session` | Explicit `env session` |
| Connector and model access | Native permissions and credential scope | Native permissions and credential scope | Native permissions and credential scope |

For a binding requirement, identify its mechanism, verify that mechanism in the
actual runner and execution surface, and stop the operation if it is absent or
unverified. Obtain the owner's decision about the limitation before proceeding.
A notice cannot block, a behavioral instruction is not a sandbox, and model
qualification is not authorization. Existing gate coverage remains defined by
the [operating principles](agentic-operating-principles.md) and
[unchecked actions](knowledge/guardrails/not-checked.md).

Keep a task's required standards separate from optional procedures and reference
material. The [standards index](../standards/README.md) owns their applicability;
the [skill catalogue](../skills/README.md) owns procedure selection. A missing
required validator is reported as unverified rather than as a pass.

## A local inference profile is private configuration

Render a profile for the supported local provider you intend to use:

```sh
bin/agent-harness runner local-config ollama
bin/agent-harness runner local-config lmstudio
```

Review the output into a private Codex profile file. Current Codex profiles use
top-level keys in a separate file named for the profile, rather than nested
`[profiles.name]` tables. Select that profile with `--profile`, plus `--oss`,
`--local-provider` and an explicit `--model` naming a model installed on that
server. The generated profile selects the local provider explicitly; a missing
server or model must be a failed trial, never an automatic retry on a remote
provider. [Codex profiles and local providers](https://learn.chatgpt.com/docs/config-file/config-advanced)

The output disables web search and command-sandbox network access. Those
settings do not prove that configured connectors, built-in tools, telemetry or
the inference process cannot transmit data. Inspect the selected endpoint,
effective configuration, available tools and external network controls before
using a local-only work context. Keep endpoint addresses, role/model bindings,
credentials and organization policy in private configuration; the harness
does not apply them on the owner's behalf.

## Qualification is versioned evidence

Record the runner/version/surface, inference server/version, model/checkpoint,
chat template or tool parser where applicable, source commit, configuration
hashes, exact prompt, unedited response, checks and resource usage. Keep private
prompts and endpoint values outside a public tracker. Redact identifiers before
publishing a result.

Reuse the [skill decision scenarios](../tests/skill-scenarios/README.md) for
instruction decisions. A runner without an automated probe adapter can receive
the generated prompt manually, with its response checked by the same scorer.
Then test actual instruction discovery, tool-call/schema handling, patch
application, filesystem and network restrictions, approval behavior, hook trust
and failure behavior, cancellation, and truncated or malformed responses in a
disposable repository. Never run a dangerous action to test a hook decision.

Qualify each role separately: enumeration, implementation and independent
review have different outcomes. Bound task size, tool access, total calls,
elapsed time and spending using controls the runner can enforce. A model tier
or API-compatible endpoint establishes none of these qualifications.

## Coverage and remaining live checks

Automated fixtures check rendering, JSON/TOML output, invalid arguments,
unmanaged-account isolation, hook-file ownership, copied-account upgrades,
event-specific trust, reference delivery and isolated discovery failure paths
through a fake Grok executable. These checks do not start a model
or establish native enforcement. The integration commands do not install Grok
or a model server, and the fixture results qualify neither. No native Grok
binary or live model was available for the 23 Dec 2026 implementation checks.

Before adopting either new path, run instruction discovery in the exact client,
then the decision scenarios and execution checks above. In particular, the
Grok reference documents sandbox limitations and inherited Claude integration
sources; verify them on the chosen release and platform. Stop a trial when a
required boundary cannot be established.
