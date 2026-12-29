# Contributor guidance and the fixture licensing index need small corrections

**Status:** for review, draft 1 · **As of:** 2026-12-16 ·
**Baseline:** `207d906` · **Docs audited:** 60 ·
**Scope:** repository documentation references, recent ownership and fixture changes, and the open issue backlog ·
**Author:** Codex (GPT-6)

## Verdict

The path scan found no broken references after the candidates were resolved in
context. Contributor guidance still describes the brand directory as personal
material and omits the verification entry point and its uv requirement. The
licensing index also omits a font fixture whose license already exists beside
it. This patch corrects those three documentation gaps.

Known Codex role and routing corrections remain with their existing owners in
#336 and #337. This cleanup does not implement or describe those changes as
shipped.

## Coverage and limits

The staged resolver inspected 556 references in 60 documents:

| Resolver result | Count | Disposition |
|---|---:|---|
| OK | 479 | Resolved by the extractor |
| Generated | 51 | Reported as generated or literal references |
| Moved | 2 | Correct in their installed or historical context |
| Ambiguous | 4 | Optional consuming-repository paths or historical audit text |
| Unverifiable | 20 | Machine paths and placeholders remain unverified |
| Broken | 0 | No broken path established |

The scan covered the four root instruction/contributor documents and the
Markdown under `docs/`, including the knowledge library. The semantic read
focused on ownership, verification, source fixtures, licensing and recent
worktree/messaging changes; it was not a semantic review of every paragraph.
`LICENSING.md`, `NOTICE`, the fixture provenance and license, `justfile`,
`AGENTS.md` and the shared source-copy helper supplied additional evidence.

External URLs, private account configuration, vendored content and historical
ADR paths were not validated. Historical audit reports were not rewritten.
The audit verified documented commands against source rather than executing
them as a test of their documentation. Patch verification is recorded on the
pull request. This report is Markdown source, not a rendered export.

## P1 — Wrong but recoverable

- **D1 — SUSPECT, fixed in this patch.** `CONTRIBUTING.md:53` describes all of
  `brand/` as reserved personal material. The current
  `brand/voice-and-style.md` expressly governs Emergent Labs' organization
  voice, and keeps personal author voice and other brands separate. The
  contributor text now follows that ownership boundary.
- **D2 — SUSPECT, fixed in this patch.** `CONTRIBUTING.md:75` lists the
  underlying checks without the `just check` entry point or required uv
  precondition. `AGENTS.md` and `justfile` require it; a skipped gallery suite
  is not passing coverage. The contributor text now states that requirement
  and links the shared source-copy helper introduced by #360, so new fixture
  copies can follow the same generated-output boundary.

## P2 — Under-specified

- **D3 — SUSPECT, fixed in this patch.** `LICENSING.md:7` and `NOTICE:1` omit
  `tests/fixtures/brand-tokens/variable-subset.ttf`. Its adjacent
  `font-license.txt` identifies SIL Open Font License 1.1, and
  `font-provenance.json` records the pinned Raleway source, hashes, subsetting
  and renaming. Both indexes now point at those existing records. No license,
  font bytes or ownership terms change.

## Backlog reconciliation

All 14 open issue bodies were read, along with their available claim and
progress comments and the six open pull requests at capture time. No open
issue was established as wholly complete: the remainder is active, paused,
waiting on an owner check, or explicitly deferred.

The reconciliation targets the existing indexes #224 and #331, plus the
remaining manual check in #347. Shipped work moves out of the pending lists;
active work keeps its own issue and owner. #327 and an issue in the owner's
private workstation repository already have session-pause notes. No new implementation, runtime adoption or broad
backlog closure is part of this pass.

## Proposed patch set

- Correct contributor ownership and verification guidance; document the
  existing source-fixture helper.
- Add the existing fixture font's license and provenance to both indexes.
- Reconcile tracker bodies in place, preserving their historical comments and
  keeping unresolved work open.

Re-run the path resolver against these documents, inspect the diff against the
cited authorities, and run the repository's required checks before publication.
