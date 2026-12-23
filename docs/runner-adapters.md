# Runner adapters keep inference and permission policy separate

**Status:** for review, draft 3 · **As of:** 2026-12-23 · **Baseline:** `main` at `6a8053c` and the Gemini protocol references below · **Scope:** runner integration outputs and control coverage · **Author:** Codex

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
bin/agent-harness runner render gemini
bin/agent-harness runner describe grok
bin/agent-harness runner describe gemini
bin/agent-harness runner hooks gemini
```

`render` uses the canonical adapter generator. Claude and Codex retain their
existing managed installation through `install`; Grok and Gemini output are
explicit instruction entry points, with no managed account installation.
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

## Gemini hooks require manual wiring and verification

`runner render gemini` concatenates the same shared rules as the Codex adapter
into a `GEMINI.md` instruction entry point. Standards and optional skills stay
linked for reading on demand. `runner hooks gemini` prints a settings fragment
with `BeforeTool` scoped to `^run_shell_command$` and a `SessionStart` notice.
Neither command writes `~/.gemini`, registers an account or installs hooks.
The description therefore reports `managedInstall: false` and
`runtimeVerified: false`.

For a manual trial, review the rendered instructions and merge the settings
fragment into the intended Gemini settings without replacing unrelated keys or
hooks. Render from a durable source path: the settings invoke scripts there and
those scripts need their sibling canonical gates and libraries. Do not copy
only the Gemini scripts. Confirm instruction discovery, enabled hook entries,
trust, working directory and actual decisions in that exact CLI release before
relying on the trial. No model or live native trial was run for this adapter.

The tool wrapper translates Gemini input into the existing command gate. It
reads `tool_input.command`, `cwd` and optional `tool_input.dir_path`; a relative
`dir_path` requires `GEMINI_PROJECT_DIR` and resolves against that workspace
root. It emits Gemini's top-level `decision` and `reason`, rather than Claude's
permission schema. Covered destructive actions follow `irreversiblePolicy`:
`off` allows, while `remind`, `ask` and `deny` refuse. Protected pushes are
refused regardless of that policy or a grant. Refusals retain the canonical
policy source. File tools, connectors and other tools are outside this gate;
outward writes and branch-before-build remain behavioral instructions.

Directory paths containing a line feed (LF) are unsupported. The shell wrapper
refuses them in `cwd`, `dir_path` and a workspace root used for a relative path,
and also checks the physical directory so a symlink cannot conceal one. The
session wrapper reports preflight as unavailable for such paths. These checks
prevent shell path extraction from selecting a same-named sibling directory.
Ordinary spaces and apostrophes in paths and multiline command strings remain
supported. Encoded NUL is rejected with a code-point check compatible with
older jq versions.

Malformed shell payloads, missing checked dependencies and observable delegate failures
are refused. If JSON serialization is unavailable or the wrapper encounters an
unexpected error, it exits 2, the documented tool-block response. This does not
make the shared policy fail closed: the reused Codex and irreversible gates can
return silence after an internal error, which remains an allow. Their parser
limits also carry over, including variable-held destinations and commands
passed to another interpreter. Native launch errors, timeouts and disabled or
untrusted hooks are outside the wrapper's control and remain unverified.

The session wrapper reuses canonical environment and lowered-policy notices,
emitting only `systemMessage` and `hookSpecificOutput.additionalContext`.
SessionStart is advisory and cannot block startup. Gemini documents a sanitized
hook environment, so only variables it passes can be checked. Detected wrapper
failures report preflight as unavailable; silent failures inside the canonical
notice remain a limit. Run explicit `env session` for a bound context and verify
native credential isolation separately.

The implementation follows the documented JSON protocol, event scope, matchers
and exit codes in the [Gemini hook reference](https://geminicli.com/docs/hooks/reference/),
uses the project-root environment from the [hook overview](https://geminicli.com/docs/hooks/),
and reads `dir_path` as specified by the [shell tool reference](https://geminicli.com/docs/tools/shell/).
It keeps the hot path local and scoped to shell calls, following the
[hook best practices](https://geminicli.com/docs/hooks/best-practices/).

## Required controls name their enforcement

The following describes harness implementation coverage. Active settings,
identity, scope and native behavior require a separate live check.

| Requirement | Claude Code | Codex | Grok integration output | Gemini integration output |
|---|---|---|---|---|
| Repository and task instructions | Generated `CLAUDE.md` | Generated `AGENTS.md` | Rendered `AGENTS.md` entry point | Rendered `GEMINI.md` |
| Branch and destructive-action policy | Managed policy hooks, subject to policy and hook operation | Trusted managed hook covers destructive actions and protected pushes | Behavioral instructions; no managed gate installed | Manually wired shell gate; inherited limits and native behavior unverified |
| Outward-write authorization | Managed outward hook for its documented command set | Behavioral instructions and native permissions | Behavioral instructions and native permissions | Behavioral instructions and native permissions |
| Environment preflight | Session notice and explicit `env session` | Trusted session notice and explicit `env session` | Explicit `env session` | Manually wired advisory session notice and explicit `env session` |
| Connector and model access | Native permissions and credential scope | Native permissions and credential scope | Native permissions and credential scope | Native permissions and credential scope |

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
event-specific trust and reference delivery. These checks do not start a model
or establish native enforcement. Gemini fixtures additionally feed JSON into
the scripts to check protocol translation, policy decisions, directory mapping,
detected wrapper failures and the inherited silent fail-open case. They execute
no destructive action. The integration commands do not install Grok, Gemini
or a model server, and the fixture results qualify none of them.

Before adopting a new path, run instruction discovery in the exact client,
then the decision scenarios and execution checks above. In particular, the
Grok reference documents sandbox limitations and inherited Claude integration
sources; verify them on the chosen release and platform. Stop a trial when a
required boundary cannot be established.
