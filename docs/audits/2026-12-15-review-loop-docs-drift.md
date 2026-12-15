# Docs drift audit — the review and merge docs after v0.21.0

**Date:** 2026-12-15 · **Commit:** `813383f` · **Docs audited:** 59

## Verdict

**The docs are mostly current, with three defects.**

**The worst one is in an authority file.** `review-merge-queue` tells a queue run that `gh pr update-branch` runs without a prompt. The outward gate has judged that command since #245, so a queue working from `main` gets an unexpected prompt under `ask` and a refusal under `deny`.

**The start-a-session review seam can still send a second reviewer to a head**, even one that is already held by its author's marker or already judged.

**The README says pull requests run CI on macOS**, which stopped being true with #284.

None of the defects causes a wrong merge. Each one causes an unexpected stop or a wasted reviewer.

## Coverage

| | |
|---|---|
| references checked | 500 |
| resolved clean | 472 |
| broken | 0 |
| moved / under-specified | 3, all correct as written (below) |
| ambiguous | 2, the `docs/briefs/README.md` mentions already judged in `2026-12-14-merged-behavior-docs-drift.md` |
| generated / example | 12 |
| unverifiable | 11 (`<account>/hooks/…`, `~/.claude/…`, placeholders) |
| suspect claims | 3 defects and 4 notes, from a semantic read against the skills and the gate |
| docs in scope | `AGENTS.md`, `CLAUDE.md`, `README.md`, `agents/README.md`, `agents/reviewer.md`, `docs/agentic-operating-principles.md`, `docs/repository-policy.md`, `rules/{git-workflow,behavioral-guidelines,handoff-and-briefs}.md`, `skills/README.md`, `skills/start-a-session/{SKILL,SEAMS}.md`, `skills/close-out/SKILL.md`, `skills/triage/AGENT-BRIEF.md`, `skills/get-second-opinion/SKILL.md`, and every `docs/knowledge/` concept except the three that the 2026-12-14 audit covered |
| **not** audited | ADRs (issues), vendored content, `templates/`, `skills/setup-skills`, `skills/diagnose-bugs`, other `docs/` records, external URLs. The semantic read searched `docs/knowledge/agents/{agent-templates,teams}.md` and most of `README.md` by keyword rather than reading them whole |

**The three "moved" references are correct as written.**
- `skills/start-a-session/SKILL.md:42` and `skills/triage/AGENT-BRIEF.md:5` name files that `setup-skills` writes into a consuming repository.
- `skills/README.md:105` names `agents/openai.yaml` inside the close-out skill's folder.

**The method.** The staged path resolver ran first. A fresh `reviewer` agent then read each doc's claims against the authorities: `review-merge-queue`, `grab`, `bin/claude-hooks/outward-gate.sh` and `.github/workflows/ci.yml`. The changes it read against were #262, #265, #268, #274, #275, #284, #287, #288, #289, #290 and #291. Each defect below was re-checked against source.

## Findings

### P0 — Actively misleading

- **D1** `skills/review-merge-queue/SKILL.md:120-121` — **SUSPECT**
  - **claims:** "The gate does not judge `gh pr update-branch`, so a branch update runs without a prompt."
  - **actual:**
    - `bin/claude-hooks/outward-gate.sh:57` lists `update-branch N` among the `pr:N` writes, and `:684` includes it in `gh_pr_verbs`.
    - `tests/outward-gate-test.sh:111` expects a prompt for it with no grant.
    - The queue runs from `main`, where no grant counts. So the `behind` bucket's update asks under `ask` and is refused under `deny`.
    - The gate started covering it in #245. The sentence dates from #225 and was never updated.
  - **fix:** say the gate judges it like the other writes, and add "branch update" to the list of writes it asks before.

### P1 — Wrong but recoverable

- **D2** `skills/start-a-session/SEAMS.md:18`, `:32` and `SKILL.md:43` — **SUSPECT**
  - **claims:** the sensitive-code seam's signal is "an open PR touching `bin/claude-hooks/` … `install*`", and its destination is "a fresh `reviewer` agent … report its verdict and stop".
  - **actual:**
    - `review-merge-queue` step 1 sends nothing to a PR whose author's reviewer has the head (#262), or whose head already has a verdict.
    - R4 says "One reviewer judges a head at a time".
    - The seam also can't see the marker or a verdict's head, because the survey on `SKILL.md:43` doesn't fetch `author`, `body` or `headRefOid`.
  - **fix:** exclude PRs the queue's step 1 would hold or call judged, and add `headRefOid,author,body` to the survey.
- **D3** `README.md:532` — **SUSPECT**
  - **claims:** "CI runs the portable suite on Ubuntu and macOS and the full quality hooks on Ubuntu."
  - **actual:** `.github/workflows/ci.yml:10-14` and `:51-55` run a pull request on Linux only. macOS runs on `main`, release tags and by hand (#284). `CONTRIBUTING.md:60-64` already says so.
  - **fix:** state the pull-request and `main` cases separately.

### P3 — Lag a reader would recover from

These are summaries that predate a change. The skills they point at carry the current rule.

- **N2** `docs/repository-policy.md:84`: the `review-and-merge` row doesn't mention the authoring-session marker (#262) or a carried verdict (#275).
- **N3** `skills/start-a-session/SEAMS.md:29` and `docs/knowledge/skills/family-intake-pipeline.md:38-39` say the queue "merges on a clean verdict", without the exception that the queue never merges a marked PR.
- **N4** `skills/README.md:103` and `:107`: grab's row stops at "handoff" although step 6 publishes and may review and merge, and the queue's row lists the conflicted, held and stacked buckets but not author reviewing or behind. Incomplete, but nothing false.

## Signals that need changing, not rewording

- **N1** `skills/start-a-session/SKILL.md:49` and `SEAMS.md:16`: "approved-and-unmerged".
  - **The signal never fires here.** In agent-harness, verdicts are PR comments naming a head, and no skill posts a GitHub approving review. The principles doc says "GitHub does not yet require an approving review". So `reviewDecision` stays empty, and a PR waiting to merge with a `CLEAN` comment at its head is never surfaced as ready.
  - **The fix is to add a signal, not patch the wording.** start-a-session is shared, and a repository that requires GitHub approvals still needs `reviewDecision`. So a PR counts as ready but unmerged when `reviewDecision` is `APPROVED`, or when a `CLEAN` verdict, or a comment carrying one, names the current head. The second half is the queue's `already judged` bucket.
- **D2's check needs two fields the survey lacked.** The `author reviewing` bucket needs the account the session posts as (`gh api user`), and the sensitive-code signal needs `files`. The survey now fetches both. That the seam keeps its own copy of the queue's triage at all is the cause, and #295 addresses it.

## Proposed patch

D1, D2, D3 and N1 are fixed in this change. N2, N3 and N4 are left as they are: each points to the skill that holds the current rule, and copying that rule into the summaries would create a second copy that drifts.
