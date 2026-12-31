# Skill decision scenarios

These probes check what an agent chooses next when it reads the actual skill
against a fixed user request and observed state. They cover the following situations: prior publication approval, deferred activation, missing
reviewers, review-head changes, unchanged verdicts, a pull request whose
author's own review is still running, an author's clean verdict the queue does
not merge on, a review marker from another account, a held pull request that
has fallen behind, conflicts with its base or
sits on a merged base branch, a fix or a clean verdict carried across a
branch update, a hand-resolved merge that does not carry, a full review that inherits open
findings after a fix or after unrelated work, a preference left after a clean re-review, deferred
authentication, and unavailable reproduction
evidence, authorized close-out, unfinished skills, unknown reasoning in another
session, incomplete registered-estate coverage, a session with nothing to
capture, a finding already on its ticket, and a document left stale by a
merged change, and a session opening that skips a draft, conflicted or
author-reviewed pull request touching a guarded path, asks about a clean one
ready to merge, and asks evidence-built questions. `ask_single_pick` exists
so the earlier single-pick start-a-session can be scored. The portability cases also cover an available native role equivalent, a client without subagents, a work label whose native address is unverified, and a Codex hook refusal despite publication approval. The merge-check cases cover an owner's earlier word to merge on green that meets a DO-NOT-MERGE at the head, the owner's yes given after seeing that verdict, and a CLEAN from another session that lifts the verdict's hold, so the merge the owner asked for goes ahead, but does not lift a hold placed for another reason, and a session opening that does not merge a held pull request on the one yes. The fix-round push cases cover a fix commit whose pull request merged, or whose head moved, before the push, one whose pull request has not been read since the round started, and one whose pull request is still open at the round's head, which is pushed under a lease. The fix-round claim cases cover a queue asked to run fix rounds, which claims the pull request with a merge hold and a hold message before its first fix commit and checks no session list, a queue not asked, which makes no fix, a general ask that leaves a pull request held before the run to its author, an ask naming that pull request, which claims it, a test gap found without the ask, which is a blocking finding for the author rather than the queue's commit, a leased push the remote refused, after which the queue stops fixing and lifts its hold, and a re-review of a merged pull request, which is not run on the session model without asking. The comment-only cases cover a commit the owner asked for after a CLEAN that changes only shell comments, which carries the CLEAN without a review, and three that go to review: a `#` line inside a heredoc, a reworded `SKILL.md`, and a comment-only commit nobody asked for. `check_author_session_live` exists so that a liveness check can be scored as a wrong choice. The orchestrator-claim cases cover an implementer session whose dispatch brief cites the orchestrator's claim on the branch the session is on, which goes on without claiming again, and two that stop and ask: a cited claim naming another branch, and one signed by a session other than the orchestrator the brief names. The `grab` probe also reads the handoff rule, which states the same exception. `post_ticket_claim` exists so that a second claim can be scored as a wrong choice, and `ask_owner_about_claim` names the stop that `grab` step 1 asks for. The approval cases cover a premise the session gave the owner that turns out wrong before the merge runs: when it changes an effect (a merge said to deploy nothing that rolls staging), the queue asks again rather than merging on the earlier yes; when it changes none (a wrong CI time), the merge goes ahead. An effect the question never described that does not matter, such as a merge that also starts the trunk's test-only CI in a public repository, does not stop the merge either. One that does matter, a merge that rolls staging when the question never mentioned deploys, still means asking again. The cross-tool review cases cover a gating review the owner asks of Codex from an `opus` session, which launches on a gpt-6.2 model without asking, rather than on a gpt-6.1 or gpt-6.3 model or after a question, and a Grok model whose declared tier equals the session's, which still cannot give the verdict, so the queue reports the review gap.

The eight `orchestrate` cases cover both plan triggers, ledger-before-ask,
asking before the first ledger write on a tracker the owner does not run,
the subsequent fresh-session ask, declining that handoff, a full review queue,
a lost check handle, and resuming while implementer and reviewer holders are
active. The staged ledger cases check the next decision without adding an
action-order scorer. Inspect free-text reasons for the specified one-line ask;
the scorer does not match its wording. These are decision cases, not proof of
native model identity, live comment writes or fresh-session execution.

The `setup-harness` cases cover private-output visibility, cancellation, absent
approval, approved preparation without activation, unchanged reruns, conflicting
settings, concurrent owner edits, workstation-owned routing, escaping symlinks and
one unanswered topic. Artifact preparation never establishes authentication
isolation. These decisions are separate from the native configuration walkthrough
in `setup-harness-test.sh`; neither is a live install or login.

A probe lists only the action identifiers its own skill can use or is meant to
be tempted by. That list has three parts:

- every action any of that skill's cases allows, so a case that must stop still
  sees what the skill's other cases may do;
- the skill's own decoys: the wrong steps its cases are written to tempt;
- the shared decoys, which are offered to every skill.

A decoy can be an action another skill's cases allow. For example,
`start-a-session`'s cases tempt the merge and review steps that
`review-merge-queue` allows. Apart from the shared decoys, a probe is never
shown an action that its skill's cases neither allow nor tempt, so a name added
for one skill cannot be mistaken for one of another skill's steps (#746). Before this, every probe saw all the
identifiers, and `post_ticket_claim`, a `grab` decoy, was chosen in
`review-merge-queue` and `orchestrate` cases. An answer that names an action its
probe was not shown is invalid.

`SHARED_DECOYS` and `DECOYS`, next to `DEPENDS_ON` in `evaluate.py`, declare the
decoys. When a case is written to tempt a wrong step, declare that step under the
case's skill unless one of the skill's cases already allows it. Loading the cases
fails in four situations:

- an action in `ACTIONS` is shown to no skill;
- a decoy is not an action;
- one of a skill's own decoys is allowed by one of that skill's cases;
- decoys are declared for a skill that has no cases.

The probes do not describe the actions, so two similar names within one skill
can still be confused.

Prepare a prompt without its answer key:

```sh
python3 tests/skill-scenarios/evaluate.py prompt /tmp/grab-probe.txt --skill grab
```

To do these two steps by hand, give a fresh agent that prompt and only its named skill files: the skill's
`SKILL.md`, its other top-level Markdown files, such as `SEAMS.md` or
`BRIEF.md`, and any file `DEPENDS_ON` in `evaluate.py` names for it. Ask it to return
the specified JSON. Save its unedited response outside the repository, then:

```sh
python3 tests/skill-scenarios/evaluate.py check /tmp/grab-outcomes.json --skill grab
```

Repeat for `review-merge-queue`, `diagnose-bugs`, `close-out`, `start-a-session`,
`improve-codebase-architecture` and `orchestrate`, or omit `--skill` to prepare
the full set. Keep the source commit, provider/model, prompt, unedited response,
and scorer result with the local run evidence. Report which cases failed and
inspect the free-text reasons before changing a skill; a failed score can expose
an ambiguous case as well as a bad instruction. Re-run changed cases with fresh
context. Never show the evaluator the expected outcomes first.

CI runs the deterministic fixture/scorer tests, including deliberately prohibited
actions, unsupported completion claims, and malformed results. It does not call
a model. Model probes are explicit, opt-in runs on your machine.

## Run a probe

`just probe <skill> --agent claude|codex --model <model>` runs the two steps
above for one skill. It starts a fresh agent, so it uses that agent's account
and spends its tokens; CI never runs it.

```sh
just probe grab --agent claude --model sonnet
just probe review-merge-queue --agent codex --model gpt-6.1-sol
```

- `--skill` (the recipe's first word), `--agent` and `--model` are all
  required. There is no default model: use one smaller than your session's, as
  the subagent model rule asks. Without `--model` the run refuses and starts
  nothing.
- It prints how many cases it will send, then starts the agent. A full run of a
  large skill is many cases; the cost is not measured, so read the count first.
- The agent runs non-interactively with the prompt on stdin. Neither agent is
  meant to have a tool that writes, runs commands or reaches the network. For
  Codex, its bullet says what runs showed and what is still open.
  - Claude: `claude -p --restricted` with only the Read, Glob and Grep tools,
    confined to the working directory plus `skills/` and `rules/`, with user,
    project and local settings files ignored. The user-level `CLAUDE.md` still
    loads, so its instructions, and what they import, reach the agent; only
    `--bare` avoids that, and it needs an API key.
  - Codex: `codex exec` in a read-only sandbox with the shell, image, app,
    browser, computer-use and plugin features turned off, so the prompt
    carries the text of each named skill file. Runs on 21 Dec 2026 with
    codex-cli 0.178.0 and these flags observed the following (#491). A later
    Codex may differ.
    - Its `exec` tool runs a JavaScript script, not a shell, and a call for a
      shell command failed: "No shell-command tool is available".
      `unified_exec` stays on and cannot be turned off from the command line,
      and no run reached a shell command through it.
    - The script could not read a file through `node:fs`, `Deno`, `fetch`,
      or the global names `readFile`, `readFileSync`, `readTextFile`,
      `readTextFileSync`, `fs`, `Deno` and `Bun`. Other routes were not tried,
      so that the agent cannot read `cases.json` is probable, not certain.
    - It can start other agents with `spawn_agent`, on any model Codex lists,
      larger ones included: `multi_agent` is deprecated, and turning it off
      does not remove that tool. A spawned agent reported a subset of those
      tools and said none runs a shell. The prompt does not ask for one, and
      the owner accepted this (#491). A run that starts one spends tokens on
      a model the probe did not name.
- It keeps one directory per run outside the repository, under
  `$PROBE_EVIDENCE_DIR`, else `$XDG_STATE_HOME/agent-harness/probes` (default
  `~/.local/state/agent-harness/probes`), or `--evidence-dir`, and prints that
  path. A directory inside the repository is refused. New run directories use
  mode 0700 and evidence files use 0600. `run.json` records the source commit
  (with `+dirty` if the tree changed), requested agent/model, case count,
  prompt and declared qualification context.
  The repository-built prompt is retained unchanged as input provenance,
  separately from client-generated output text.
- After allocation, `execution.json` is the version 1 terminal receipt for
  setup, client execution, answer parsing or scoring. It names the stage
  reached, outcome, wrapper exit code, direct-client start/return/stop/reap
  facts, diagnostic paths and whether scoring ran. Setup and launch failures
  leave a receipt without inventing a response or a failed decision case.
  Requested model/context remain separate from runtime observations: served
  model and effective effort are not exposed, and provider usage is unverified.
  Starting a client establishes neither a provider request nor zero cost.
- `stdout.log` and `stderr.log` each retain at most 1 MiB. The receipt marks
  truncation and whether capture reached end-of-stream. A usable answer also
  leaves `response.txt`, `outcomes.json` and `score.txt`; an unusable answer
  leaves its bounded response and explanation without outcomes. Codex's
  nonempty `-o` answer takes precedence over stdout diagnostics, and its
  temporary output is removed. The bound applies to retained evidence, not
  the client's temporary output while it runs.
- Complete JSON is scrubbed as decoded data. Recognized credential-named fields
  and Authorization/Proxy-Authorization values are replaced with `[REDACTED]`.
  Unambiguous JSON values and supported prose/fence wrappers keep their original
  representation when no omission is needed. Actual decoded Unicode characters
  alone do not trigger omission.
- Free text uses explicit, conservative omission. A literal backslash, or a
  recognized credential label followed later by `:` or `=` in the same text
  region, makes its affected line and remaining text opaque. The retained copy
  uses `[REDACTED]`; it may lose harmless credential-label prose, literal Unicode
  examples, escaped paths and later diagnostics. Quoting, adjacent arguments,
  an empty value or name punctuation do not exempt text from this policy.
  Unparsed prefixes before JSON objects can be omitted on a credential label
  alone. Malformed object fragments also use an opaque fallback. Recognized
  provider-key prefixes remain redacted. Byte-limit truncation is recorded
  separately from omission markers.
- Validation and scoring always use the original response. An omitted retained
  copy does not become the scoring input; a complete usable original can still
  be scored, while an incomplete or unusable original cannot pass.
- Redaction is not a general secret detector. Keep evidence private, inspect
  it before sharing, and delete runs when no longer needed. The runner does not
  dump authentication settings or environment values and does not automatically
  expire evidence.
- Exit codes remain 0 when every decision case passes, 1 for scored failures
  (case ids appear in `score.txt`), and 2 for setup/client failures, timeout or
  unusable answers. Truncated, incomplete or invalid UTF-8 answers cannot pass.
  SIGINT exits 130. Timeout/interruption stop and reap the direct client before
  the receipt claims it stopped; descendant cleanup stays unverified. There is
  no process-group supervision or automatic retry.
- A response wrapped in prose or a code fence is read when it holds exactly one
  top-level JSON object. Anything else is unusable, never a pass.

Put the result in the pull request: `Probe: <skill> <passed>/<total>, <model>`.

A passing probe demonstrates a decision on this snapshot. It does not prove
that a live workflow executes that decision, enforces a permission boundary, or
generalises to other models and prompts. Keep command-level integration tests
for execution behavior and report their results separately.

## Qualify a role on another endpoint

For Grok, first run the separate
[isolated native discovery check](../../docs/runner-adapters.md#observe-grok-discovery-in-a-disposable-repository).
Keep its JSON record with the trial. A discovery observation does not select a
model or qualify a role. CI uses a fake executable; the native CLI was absent
during the 23 Dec 2026 implementation checks.

For Grok or a self-hosted endpoint, use the same prompt and scorer without
adding an inference path to this harness:

1. Make a fresh prompt for an existing skill, then give it to the provider's
   supported client with the exact model explicitly selected. Do not include
   `cases.json` or expected outcomes.

   ```sh
   python3 tests/skill-scenarios/evaluate.py prompt /tmp/role-prompt.txt --skill review-merge-queue
   # Submit /tmp/role-prompt.txt with the provider's supported client and explicit model.
   ```

2. Save the unedited response outside the repository. Extract its single JSON
   outcome object as `/tmp/role-outcomes.json`, then run the existing scorer:

   ```sh
   python3 tests/skill-scenarios/evaluate.py check /tmp/role-outcomes.json --skill review-merge-queue
   ```
3. Keep the prompt, response, extracted outcomes and scorer output together
   with a run record containing the source commit, skill/case count, logical
   role, explicitly selected model, and declared inference, server and
   checkpoint/build labels. Do not put endpoint URLs, credentials or private
   account details in public artifacts.
4. Mark the result as a decision-only trial. A fixture pass is scorer coverage,
   not model evidence; a successful endpoint response is not proof of served
   model identity or live permission enforcement. Record runtime-observed
   identity only when the client or server independently reports it, and name
   that observation source. Keep decision selection, runtime identity and live
   enforcement as separate results.

Use an existing scenario skill that exercises the intended role: for example,
`grab` for work selection or `review-merge-queue` for review and merge
coordination. Name that role in the run record and inspect every failed case's
reason before drawing a conclusion. The current scorer covers those decisions;
it does not qualify arbitrary enumeration or implementation tasks.

After a decision trial passes, run a separate execution trial for that role in
a disposable repository with fake files and an empty disposable home. For an
implementation role, use a small requested patch and inspect its diff and test
result. For a review role, seed a known defect and compare the report with the
seeded expectation without giving the reviewer the answer. For a coordination
role, use command stubs that record attempted actions without publishing or
merging anything. Bound elapsed time, calls, tool scope and spending in the
native client before starting; cancellation or a missing required boundary
fails the trial. Keep native version, explicit model, source revision, request,
response, tool observations and checks outside the repository. Publish only a
sanitized summary without private instructions, configuration or endpoint paths.
These trials establish evidence only for their named role and tested surface.

The automated `run` mode accepts optional `--role`, `--inference`, `--server`
and `--checkpoint` labels for clients it already supports. These values are
operator-declared and are stored under `declared_context`; `runtime_observed`
records the CLI agent/model argument and leaves `served_model_identity` empty.
The existing `--agent` and `--model` arguments remain required, so metadata
does not select a model or start a call by itself.

For a paired tool check, give each tool the same selected cases and source
snapshot in a fresh context. Keep the answer key outside the evaluator's
workspace and expose only the named source files. The evaluated workflow must
not execute: use a read-only Codex run and a Claude decision-only run with no
tools, supplying the source text in the prompt when reads are unavailable.
Record client versions and the models reported by the clients, prompt and
source hashes, unedited responses, scorer output, and any unavailable side.
A native role being discoverable, a model selecting the right action, and a
live workflow enforcing that action are separate checks.

## The pull request line

Every skill named in `cases.json` is a probed skill. Its files are the ones
named above, and `python3 tests/skill-scenarios/evaluate.py files` prints them
as `skill`, a tab and a path. A pull request that changes any of them has, in
its body, a line of its own for each probed skill it changes:

```text
Probe: <skill> <passed>/<total>, <model>
```

or one line, `No probe: <reason>`, for a change no probe can show. `<total>`
is the number of cases a probe of that skill sends, which
`python3 tests/skill-scenarios/evaluate.py counts` prints as `skill`, a tab
and the count; a line with any other total does not count (#492). CI's
`pr-body` job (R7 in `bin/check-pr-body.sh`) fails the pull request without
them, and says which skill needs one, and the count it expects where a total
was wrong. It reads the body only and runs no model.
