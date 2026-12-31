# Briefing a reviewer for one pull request

The brief decides whether a verdict is worth anything. Nine adversarial
reviews on 2026-11-11 produced findings in proportion to how specific their
brief was, and the two that hit the turn limit without reporting were the two
written as "review this PR".

## Who the reviewer is

Step 3's reviewer takes one of two forms. Each is fresh, gets no authoring
context, and changes nothing outside its own scratch space:

- the managed `reviewer` agent where it is installed, or this tool's nearest
  independent equivalent, read-only, with fixtures under `$(mktemp -d)`;
- a run of the other coding agent, Codex from Claude Code or Claude Code from
  Codex, on the model the subagent-model rule pairs with the session model's
  tier. It is named at launch and launched without asking, with this brief in
  place of [get-second-opinion](../get-second-opinion/)'s own.

A read-only run of the other agent cannot run the suite or a mutation, so it
works in a throwaway copy of the pull request's head. From Claude Code, run
this from the worktree, with `direnv exec .` before `gh` where
[get-second-opinion](../get-second-opinion/) says the login is routed:

```sh
work="$(mktemp -d)"
git clone --quiet --no-local "<worktree>" "$work/copy"
git -C "$work/copy" checkout --quiet --detach <head-sha>
git -C "$work/copy" remote remove origin
mkdir "$work/tmp"
gh pr view <n> -R <owner/repo> --json body -q .body > "$work/claims.md"
grep -q '[^[:space:]]' "$work/claims.md" ||
  { echo "no claims: stop" >&2; exit 1; }
git -C "<worktree>" diff <base-sha>...<head-sha> > "$work/pr.diff"
[ -z "${CODEX_EXEC_SERVER_URL+set}" ] ||
  { echo "CODEX_EXEC_SERVER_URL is set: stop" >&2; exit 1; }
off=(); for f in apps plugins remote_plugin browser_use browser_use_external \
  computer_use in_app_browser in_app_local_automation memories \
  image_generation; do off+=(--disable "$f"); done
codex exec -m <paired model> -C "$work/copy" --sandbox workspace-write \
  --ignore-user-config --ignore-rules "${off[@]}" \
  -c sandbox_workspace_write.network_access=false -c 'web_search="disabled"' \
  -c sandbox_workspace_write.exclude_slash_tmp=true \
  -c sandbox_workspace_write.exclude_tmpdir_env_var=true \
  -c "shell_environment_policy.set.TMPDIR=\"$work/tmp\"" \
  --add-dir "$work/tmp" --ephemeral -o "$work/verdict.md" "<the brief>" </dev/null
```

These are the limits `agent-harness delegate` sets for Codex: the user's
Codex config and the features that act outside the sandbox are off, a set
`CODEX_EXEC_SERVER_URL` stops the block, since a remote executor would run
the commands outside the sandbox, and the run can write only to the copy and
`$work/tmp`, which is its `TMPDIR`. A `claims.md` with
no text stops it too. The run has no network, so the brief points it at
`$work/claims.md` and `$work/pr.diff` in place of `gh pr view`, and its second
line reads: *Write only inside this copy and `$TMPDIR`: no git command that
writes, no network, no GitHub.* The sandbox refuses writes under the copy's
`.git`, so a mutation is undone by saving the file under `$TMPDIR` first and
copying it back, not with `git checkout`. After the run, check
`git -C "<worktree>" status --short` is as it was, then discard `$work`. From
Codex no command for Claude Code has been tried yet: ask before launching one.

A run of any other family, such as Grok, Gemini or a local model, is an
advisory opinion and never the verdict. This session posts the verdict either
way.

## The contract

**The PR body is the falsification target, not the summary.** A body that
claims "measured on git 2.56: outside a repository, exit 128" is an assertion
with a reproduction attached. Quote the claims and say *falsify these*. A
reviewer told to "look for problems" produces the generic findings that get
skimmed.

**Name the failure class that matters here**, from the diff's subject:

| the PR touches | the dangerous class | the class that gets it switched off |
|---|---|---|
| a guard or hook | a wrong answer with exit 0 on the action it exists to catch | a false positive on ordinary work |
| an installer | silently skipping a step, or overwriting what it does not own | refusing a machine that is actually fine |
| a reporting tool | reporting success about a place it did not look | a finding a mature repository must learn to ignore |
| a skill | a step that writes before the one yes; two agents reading it differently | — |
| a statement it says should no longer appear anywhere | another copy left standing: another phrasing, another name for the subject, a phrase wrapped across lines, a generated or published copy | treating every prose edit as a claim's removal |

**State the budget, in the brief.** About 25 tool calls. Put the
verdict-bearing steps first and number them, so a reviewer that runs out has
still answered the question. End with: *mark anything unreached "insufficient
coverage"*.

**Ask for mutation evidence, not agreement.** "Revert the fix in a scratch
copy and name the test that fails" is checkable. "Looks correct" is not.

**Carry the open findings.** A `DO-NOT-MERGE` stays open until a `CLEAN`
marks each of its findings answered. If the PR has an open one, quote the
findings of every open one in the brief and ask of each: *answered or not,
with evidence*. A verdict that leaves one unanswered is not `CLEAN`. Every
review after an open `DO-NOT-MERGE` does this, narrow or full, whatever was
pushed since, or a finding nobody answered leaves the PR because nobody told
the reviewer it was there.

**A claim's removal carries its search.** A PR removes a claim when its point
is that a statement should no longer appear anywhere: a retired name, a
withdrawn figure, an instruction that is no longer true, however small the edit
that corrects it. Rewording a sentence whose old meaning was still true is
not that. For such a PR, quote the search pattern its body gives and tell the
reviewer to search wider than it: other phrasings and
other names for the subject; multi-line, with `rg -U` or with newlines
normalised first, since a single-line search misses a phrase wrapped across
lines; and generated or published copies of the text. The author's pattern is
the floor, not the probe: rerunning it finds only what the author already
found. A copy left standing is a defect. A body that quotes no pattern is a
note, not a defect, since the author answers it with a body edit and no
commit; the orchestrator does not invent one, and the reviewer runs its own
wider search all the same. A narrow re-review of a fix that removes a
leftover copy runs the wider search again.

**Say what is out of scope**, with the ticket that owns it, or the reviewer
spends its budget on a known limitation and reports it as news.

## The shape

```
Adversarial review of <repo> PR #<n>, branch <b>, head <sha>, worktree <path>.
Read only: modify nothing, no git mutations, no GitHub writes, fixtures under
$(mktemp -d) only. HARD BUDGET: 25 tool calls.

The change: <two sentences>. `gh pr view <n>` has the claims table — falsify it.
<The dangerous class for this subject, named.>
<If a DO-NOT-MERGE is open: its findings, quoted. Say of each whether it is answered.>
<If it removes a claim: the body's search pattern, quoted, or "none given". Search wider either way.>

1. Run <the suite>.
2. <The probe that would expose the dangerous class>, as a table of input → result.
3. Mutations, in a scratch COPY: (a) … (b) … — which test message fails for each?
4. Lint, portability, and <anything the author claimed but could not verify>.

Report: verdict first (`CLEAN` or `DO-NOT-MERGE`), then the table, then findings
ranked by severity with command, observed, expected, and regression-versus-main
or pre-existing. State what you did not reach. Evidence only, no rewrites.
```

## Reading the verdict

- A `CLEAN` with no "insufficient coverage" line is a claim about the **whole**
  brief. Read it as one, and check the brief was the right brief.
- A finding goes back to the PR's author through fix → re-review. The second
  review of a fix is not optional: on PR #99 the first fix for a reviewer's
  finding had the same hole one door over, and on PR #83 three consecutive
  fixes each introduced the next defect.
- That second review is narrow: the fix commit's claims, that commit's diff,
  a budget of 15 calls or fewer, and the instruction to look one door over.
  [The skill's step 5](SKILL.md) says where the loop stops.
- A reviewer that stopped early is asked for its verdict on the evidence it
  has, not read out of its transcript.
