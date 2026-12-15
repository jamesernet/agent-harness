# The scoped docs match the merged behavior

**Status:** for review, draft 1 · **As of:** 2026-12-14 · **Baseline:** `fede6ad19d93bab63f0ba34e905324c45ab5a255` · **Scope:** eight documents, focused on doctor, irreversible-policy diagnostics and publication imports · **Author:** Codex

No broken repository path was established in this scope. Operations already
describes recorded Claude login metadata accurately, and publication knowledge
already names the side-effect-free library. The patch adds the merged invalid
policy behavior to the README and explains its separate inspection diagnostic.

## Coverage and limits

The reference extractor inspected 117 references in `AGENTS.md`, `CLAUDE.md`,
`README.md`, `docs/operations.md`, `docs/repository-policy.md`, the gates and
policy-resolution concepts, and the mirror-and-publish concept. Its inventory:
99 exact resolutions, 6 generated/example references, 10 unverifiable
references, 2 ambiguous references and 0 broken references.

The two ambiguous `docs/briefs/README.md` mentions describe the optional tree
convention for consuming projects; they do not claim that this tracker-only
repository contains that file. Other non-exact results were checked in context: the WorkStation audit script
names another repository and remains unverified here; the local link with a
heading fragment resolves. Marker filenames and hook examples match their
source or enclosing examples. Provider-home paths and placeholders remain
unverifiable here. External URLs, historical ADRs, vendor content and the rest of
`docs/` were not audited. Cross-repository command portability is in PR #268.

Behavioral checks read `doctor`, the policy resolver and inspection commands,
the publication entry points, and existing regression assertions. No documented
authentication or publication command was executed. These checks establish what
the source says; live provider authentication and installed-runtime freshness
were not verified.

## Observations and patch

- **D1 — The overview lacked the new invalid-policy fallback.** Observation;
  basis: observed in the README against the gate/resolver. The added paragraph
  names ask behavior, configuration-source diagnostics and retained branch
  protection, with a link to the policy reference.
- **D2 — The resolution concept omitted invalid-value inspection.** Observation;
  basis: observed in the concept against `explain`, `repo diff` and the resolver.
  The addition explains the error/conflict and separate diagnostic; its source
  citation pins the merged implementation.

These are focused clarifications, not evidence of additional runtime defects.
No unrelated path, command or process change is proposed. Version/calibration
work remains on #224 and its scoped issues; browser root-cause work remains on
#266.

## Verification

Re-run the staged reference resolver over the eight named docs and inspect any
non-exact result in context. Run `just check` for the resulting patch. Report
any skipped test as a skip, rather than a pass.
