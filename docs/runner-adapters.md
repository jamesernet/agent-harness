# Runner adapters keep inference and permission policy separate

**Status:** for review, draft 6 · **As of:** 2027-01-02 · **Baseline:** `main` at `891badc` with the Gemini changes in this revision, upstream Grok source at `2bdd1d6`, Grok 1.0.122 against `main` at `39373a0` for the live checks and the Gemini protocol references below, and against v0.44.0 on 2 Jan 2027 for the fixed gates · **Scope:** runner outputs, manual Gemini hooks, isolated Grok discovery, live Grok checks and qualification recipes · **Author:** Codex; live Grok checks by Claude Code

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
root. Like the native shell tool, it normalizes directory paths lexically before
following symlinks or checking whether the resulting directory exists.
It emits Gemini's top-level `decision` and `reason`, rather than Claude's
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

## Live Grok checks, 29 Dec 2026 and 2 Jan 2027

Grok 1.0.122 (`6601fc1d2a9d`), macOS arm64, signed in with a subscription, in
throwaway repositories (#687). These observations qualify one release on one
platform; they are not a sandbox guarantee.

- **Discovery** returns `project-untrusted` for the recipe above. This release
  trusts a folder through the interactive prompt or `grok --trust`, which
  `--help` does not list; `grok --trust inspect --json` saved a grant to
  `~/.grok/trusted_folders.toml` (#692). A one-shot `grok -p` run in a folder
  never trusted resolves the project as untrusted, so the project's
  `AGENTS.md`, skills and hooks do not load there.
- **Claude configuration.** Under the real home, `grok inspect --json` lists
  `~/.claude/CLAUDE.md` as instructions, the hooks from
  `~/.claude/settings.json` with `waitsForFolderTrust: true`, and the
  permission rules there, allow rules included.
  - On this release it is the default account's. With `CLAUDE_CONFIG_DIR` set
    to a second installed account's directory, the instruction file, hooks,
    skills, agents, permission source and loaded-rule count were identical.
    Every path stayed under `~/.claude`, and the second directory was never
    mentioned (#692). The two accounts differ in skills and hooks, so the
    comparison could have told them apart; their agents are identical, so for
    agents it shows only the paths. A tree routed to another Claude account
    therefore gets the default account's set under Grok. `runner describe
    grok` names this in `limits`.
  - `~/.claude/CLAUDE.md` loads, but the rule files it `@`-imports do not. A
    one-shot run with no file tools answered from the entry file and not from
    an imported rule file (#692). One of the three imported files was probed,
    from the model's answers, not from a dump of its context.
  - Not checked: a project's own `.claude/` directory, inherited hooks in a
    one-shot run in a folder never trusted, and what the account gate does
    under Grok in an account-routed tree. Since #698 it judges Grok's tool
    names as the Claude tools they stand for (below), but no Grok run has
    shown it acting on one.
- **Inherited hooks** run. In a trusted throwaway folder, the branch, account,
  irreversible and outward gates each ran on Grok's tool calls and logged
  `hook allowed`; an edit on `main` and a `git push` went ahead (#692). Grok
  sent the gates Claude-shaped input with its own tool names,
  `search_replace` and `run_terminal_command`, which the gates did not
  then recognize, so they returned nothing. With only the tool name changed to
  `Edit` or `Bash`, the branch and outward gates answer `ask` (#698).
- **Since #698** the gates judge Grok's names as the Claude tools they stand
  for: `run_terminal_command` and `Shell` as Bash; `search_replace`,
  `hashline_edit` and `StrReplace` as Edit; `EditNotebook` as NotebookEdit.
  `run_terminal_command` and `search_replace` were captured live; the rest come
  from Grok's guide (`10-hooks.md`). `llmctx_target_tool` in
  `bin/lib/target.sh` holds the list. A tool name they do not know asks,
  naming the tool, even where the gate's policy is `off` and outside any
  repository, because the gate cannot tell what the call changes. The account
  gate asks only where account routes are configured.
- **A hook's `ask` holds.** A probe hook that answered `ask` for
  `search_replace` and `run_terminal_command` brought up a prompt naming it in
  `auto-review`, `--permission-mode default` and `--always-approve`. The
  prompts offer standing approvals (an allow for edits in the repository for
  the session, "Always allow" for a command, always-approve mode), so a person
  can approve past them. A one-shot `-p --always-approve` run refused the call
  and still exited 0 (#698). This was a probe hook, not the fixed gates.
- **The fixed gates stop Grok's calls in a one-shot run.** On 2 Jan 2027,
  with v0.44.0 installed, one-shot `-p --always-approve` runs in a trusted
  throwaway repository with a local bare remote showed the following (#698):
  - The branch gate refused a file edit on `main` under `branchPolicy=ask`.
    With the policy `off`, the same edit ran. Grok cut the refusal message
    short before the hook's name, so the cause rests on that control.
  - The outward gate refused `git push`, and its reason named the hook.
  - The irreversible gate refused `git reset --hard`, and the uncommitted work
    survived.
  - Grok's "Hooks loaded with 6 errors" note means only that it ignores the
    hooks' `statusMessage` field, and the hooks still run.
  - A one-shot run cannot prompt, so a gate's `ask` shows as a refusal. In an
    interactive session it is a prompt a person can approve past, as above;
    the fixed gates were not checked interactively.
  - Not reached: the account gate, which needs account routes, and the tool
    names `hashline_edit`, `StrReplace`, `EditNotebook` and `Shell`.
- **Plan mode** stopped a file write only because the model followed its
  instruction; no tool was refused. Its instructions also permit writes to a
  plan file. In a one-shot run it does not run a shell command that needs
  approval, because the run cannot ask, so a reviewer gets no `git diff`
  unless the caller supplies it as a file. Whether a command an inherited
  allow rule covers runs there is unsettled: `python3 -c` was refused and
  `git add` left no trace.
- **The `read-only` sandbox**, with every tool auto-approved, refused writes by
  the file tool, a shell redirect and `git add` in a repository outside `/tmp`,
  while reads and `git status` worked. In a repository under `/private/tmp` all
  three writes succeeded, and a run from a repository outside `/tmp` could
  still write a file under `/private/tmp`.
- **Network.** Grok warns that on macOS this profile limits a command's network
  through proxy settings, not at the system level.

The [upstream reference](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-shell/README.md)
also documents that Grok warns and continues without enforcement when it
cannot apply the sandbox. That was not observed here.

`get-second-opinion` uses this boundary: the `read-only` sandbox, never in a
repository under `/tmp` (`/private/tmp` on macOS), and a run is void if Grok
reports that it could not apply the sandbox or the checkout changed. Writes
under `/tmp` and `~/.grok/` remain possible and unwatched. On another release
or platform the skill asks the owner first. Delegation and session messages
remain Claude and Codex only.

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
the [operating rules' status](operating-rules-status.md) and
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
server must be a failed trial, never an automatic retry on a remote provider;
on the #752 trial a stopped Ollama server failed at Codex's setup with no
hosted fallback (#788). A missing model is not a failure: Ollama pulled one
from its registry when Codex asked for it, so pull the model yourself before
the trial, and name it as the server lists it, tag included.
`agent-harness delegate --local ollama` checks for it and refuses; a direct
profile run does not. LM Studio's handling of a missing model was
not tried. [Codex profiles and local providers](https://learn.chatgpt.com/docs/config-file/config-advanced)

The output disables web search and command-sandbox network access. Those
settings do not prove that configured connectors, built-in tools, telemetry or
the inference process cannot transmit data. Inspect the selected endpoint,
effective configuration, available tools and external network controls before
using a local-only work context. To hand a delegated slice to a local model,
`agent-harness delegate codex --local ollama|lmstudio` selects the local
provider itself. It reads no profile, because `delegate` passes no
`--profile` and ignores the user config, and its endpoint must be this
machine (#752). Keep endpoint addresses, role/model bindings,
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
The automated Claude/Codex probe also retains `execution.json` version 1,
separating setup, client execution, answer parsing and scoring. Its private
evidence directory holds bounded, redacted stdout/stderr logs even when no
answer arrives. Complete JSON is scrubbed structurally; an ambiguous credential
assignment or literal backslash in free text masks the affected line and
remaining text with an explicit omission marker. Harmless credential-label prose
and literal Unicode examples can therefore be omitted too; actual decoded
Unicode alone does not trigger omission. Malformed fragments and unparsed
credential-looking prefixes also use an opaque fallback. The original answer
alone is validated and scored, even when its retained copy is omitted.
A client start is not evidence of provider usage, observed model identity or
effective effort. Timeout/SIGINT receipts distinguish stopping
and reaping the direct client from unverified descendant cleanup. These offline
stub-tested records do not qualify a native runner, model or role.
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
through a fake Grok executable. These checks do not start a model or establish
native enforcement. Gemini fixtures additionally feed JSON into
the scripts to check protocol translation, policy decisions, directory mapping,
detected wrapper failures and the inherited silent fail-open case. They execute
no destructive action. The integration commands do not install Grok, Gemini
or a model server, and the fixture results qualify none of them. No native Grok
binary or live model was available for the 23 Dec 2026 implementation checks;
the live checks above came later, on 29 Dec 2026 and 2 Jan 2027.

Before adopting a new path, run instruction discovery in the exact client,
then the decision scenarios and execution checks above. In particular, the
Grok reference documents sandbox limitations and inherited Claude integration
sources; verify them on the chosen release and platform. Stop a trial when a
required boundary cannot be established.
