# Runtime documentation matches the shipped interfaces

**Status:** for review, draft 3 · **As of:** 2026-12-22 · **Baseline:** `cf50146682997cee74dc6b93696a42aaf68bbc80` · **Scope:** runtime context, bundle and runner documentation · **Author:** Codex

## Verdict

The runtime changes were documented, but some entry points retained older
bundle, hook and rule-delivery descriptions. This patch corrects those
statements and links readers to the implemented runner and qualification
interfaces. It changes no execution or authorization policy.

## Coverage

Reference extraction covered 71 instruction and documentation files at the
baseline: 756 references, classified as 672 OK, 55 generated, 3 moved,
5 ambiguous and 21 unverifiable. None was classified broken. This is the
extractor's inventory, not a claim that every reference or statement was
independently verified.

Semantic checks focused on the root, skill and standards READMEs, adoption and
operations guides, runner reference and affected knowledge concepts. CLI
examples were compared with handlers and configuration reads in
`bin/runner.sh`, `bin/build-adapters.sh`, `bin/skills-install.sh` and
`bin/lib/skills.sh`; they were not executed to test the documentation.

External URLs, machine paths, live clients and model servers were not verified.
Historical audit records were retained. Full-repository validation is a
separate change check, recorded with the documentation PR and #510.

## Findings

All items below are defects of Minor severity, established by source inspection.
Their extractor-style status is SUSPECT: the paths resolve, but the statements
are inaccurate or incomplete. Each is corrected by the accompanying diff.

### P1 — Wrong but recoverable

| ID | Source at baseline | Expected | Actual | Remediation |
|---|---|---|---|---|
| D1 | `docs/adoption.md:134` | A persistent example writes the saved selection. | The example used one-shot `--bundle` while promising persistence. | Set Git configuration before plain installation; explain the override. |
| D2 | `docs/operations.md:174`; `docs/knowledge/install/data-flow.md:40` | The map names the gate and startup registrations and their shared sources. | Both maps still described one Codex hook entry. | Describe both event registrations and the reused notice/libraries. |
| D3 | `docs/operations.md:78` | `all` excludes opt-in metered skills. | It was called the full set without that qualification. | Explain the non-metered set and explicit metered selection. |

The resolver's CLI path returns a selection without writing Git configuration;
its saved-key path reads global Git settings. See
[`bin/lib/skills.sh`](../../bin/lib/skills.sh#L18).
The builder registers `PreToolUse` and `SessionStart` separately; see
[`bin/build-adapters.sh`](../../bin/build-adapters.sh#L420).

### P2 — Under-specified

| ID | Source at baseline | Expected | Actual | Remediation |
|---|---|---|---|---|
| D4 | `skills/README.md:218` | Selection covers both managed providers. | The introduction named only Claude accounts. | Name Claude and Codex and distinguish owned pruning from unmarked content. |
| D5 | `standards/README.md:9`; `docs/operations.md:193–202`; `docs/knowledge/language/deliverable-standard.md:43`; `bin/build-adapters.sh:101` | Descriptions include the linked delegation policy and current output standards. | Enumerations omitted newer references. | Align the lists with the builder and retain the existing session-message trigger. |

The core and reading triggers are implemented in
[the shared core](../../bin/build-adapters.sh#L104) and
[trigger renderers](../../bin/build-adapters.sh#L627).
Knowledge changes retain draft status, update authorship and cite that inspected
commit; they do not claim owner verification.

## Resolved candidates and limits

The two apparent moved paths in the adoption guide name installed account
hooks. The third is inside a historical audit. Conditional brief-layout
examples and older audit examples account for the ambiguous references;
parameterized paths and globs remain conditional, not broken repository paths.
Generated files and account paths were not rewritten as source paths.

The README's two-provider table correctly describes managed installation.
A separate paragraph now exposes rendered Grok instructions and local-inference
setup while retaining their live-qualification limits. The existing session
messages trigger was also correct; removing it was not warranted.

## Review corrections

Independent review caught ambiguous wording about combining `all` with
`metered`, an overbroad new preservation assurance and inaccurate evidence
coordinates. The corrected text states that `all` stands alone, gives a valid
named-bundle combination, explains installer-hash adoption across current
entry points and points to the exact baseline statements. These are
documentation corrections; installer behavior is unchanged. The narrow re-review
established that the comparison excludes symlinks and marker files, so
the text now names matching installer hashes and whole-directory replacement
instead of promising identical contents. Adoption hardening is a separate
implementation follow-up on #510.

## Patch set and verification

The accompanying diff updates existing entry points and concepts, plus a stale
builder comment. It adds no runtime dependency or test framework. The required
standards and knowledge checks, reference extraction and repository checks
provide change validation; native discovery and enforcement require the
separate qualification procedure in [runner adapters](../runner-adapters.md).
