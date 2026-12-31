# Publication boundary

`agent-harness` is designed to be public. It contains portable agent behavior,
reusable skills, safety hooks, policy schemas, and personal-brand content that is
already published to websites. It must not become a convenient aggregation point
for client or workstation secrets.

## Data flow and trust boundaries

Public contributors and upstream projects feed the same portable harness
source. A tested release installs into local agent configuration, alongside
consumer-owned overlays and project instructions. Two separate commands use
private global Git configuration: `publish sync` reads `llmctx.publish` to
select website files, and hook refresh reads `llmctx.repo` to select repository
hooks. Those keys select destinations; their private configuration is not
publication content. With neither list configured, publication writes nothing
and a registry-wide hook refresh visits no repository. Bootstrap still installs
its own checkout's backstop explicitly.

The explicitly invoked setup interview prepares a reviewed fragment and note in
a confirmed private configuration repository. It does not activate an include,
install into an account, publish a mirror or change a work context. Live answers
are private input, never material for this public source or tracker.

```mermaid
flowchart TB
    accTitle: Public mechanisms and private setup have separate owners
    accDescr: Public guidance and private choices feed the interview, which prepares private files. Separate owner activation supplies global configuration to later explicit install, publication and hook-refresh operations.
    S["Public harness source"]
    A["Private owner choices"]
    I["Explicit setup interview"]
    F["Private fragment and note"]
    G["Private global Git config"]
    C["Separate explicit operations"]
    L["Local agent configuration"]
    W["Configured website files"]
    H["Registered repository hooks"]
    S -->|"Supplies guidance"| I
    A -->|"Supplies answers"| I
    I -->|"Prepares after approval"| F
    F -->|"Separate owner activation"| G
    G -->|"Supplies selections"| C
    S -->|"Supplies tested code and text"| C
    C -->|"Install selected accounts and bundles"| L
    C -->|"Publish sync uses llmctx.publish"| W
    C -->|"Hook refresh uses llmctx.repo"| H
```

*Data flow as designed; draft, for review, 29 Dec 2026. Baseline: `661c0d0`;
sources: `bin/bootstrap.sh`, `bin/build-adapters.sh`, `bin/lib/publish.sh`,
`bin/publish-sync.sh`, `bin/install-git-hooks.sh` and
`skills/setup-harness/SKILL.md`. The figure describes
ownership and explicit operations, not an observed installation or publication. Re-checked at `661c0d0`: #755's squash merge left the earlier baseline,
`99f74ddf`, off `main`, and #763's reporting sentences in
`skills/setup-harness/SKILL.md` change no node.*

The important crossings are untrusted contribution to executable guidance,
public source to a privileged local installation, and consumer-owned target
configuration selecting where an explicit command may write. A configured
publisher validates records before consumer writes and checks selected sources
and destinations together. Local path checks do not establish that a consumer
repository or its content is public; the operator owns that publication choice.

## Rules

- Personal permissions, credentials, account identifiers, work-context files, and
  private repository names stay in a private personal overlay, machine-local Git
  configuration or private project-local configuration. Shared workstation machinery
  holds no person's data, as [ADR-006](https://github.com/jamesernet/agent-harness/issues/418) records.
- `rules/`, `standards/`, `brand/`, examples, tests, and documentation are public by design.
- `claude/settings.json` declares only portable safety settings. Its installer
  preserves keys supplied by a private machine overlay.
- Third-party skills are pinned by commit and content hash in
  `vendor.lock.json`; updates are explicit and reviewed as executable guidance.
- Releases are immutable inputs to workstation automation. Consumers install a
  tested tag, never a floating branch.
- `templates/teams/opinion-gallery/` is a starter that an org copies out. It writes only to a
  drafts directory and GitHub Issues; publishing is a human act. The only org
  contract shipped here is the public `emergentlabs` example, built from
  `brand/`; feed lists, reviewers and private knowledge stay in the org's repo.
- `templates/` and examples are generic by construction: placeholder names such
  as `acme` and `example.com`, never the name of a client, a private
  repository, an account or a machine. Public names are fine: the
  `emergentlabs` example above, or a link to a public repository. A filled-in
  instance lives in the private overlay or the project that owns it.
- The issue tracker is public too. Issue, PR and comment text follows the same
  rule as the tree: no client, private repository, account or machine names, and
  no paths that carry them. Describe the shape ("a client account", "the second
  Mac"), not the name. The `Agent:` signature follows it too: a session in a
  checkout whose directory name is private signs with a name that does not
  carry it. The session's own name wins (the name `claude agents --json`
  lists, or the Codex thread's name), so rename a session already named after
  the directory. `llmctx.sessionCode` set there changes only the name a session
  gets when it has none of its own. No
  scanner checks this text for names, so the rule is the control.
- A way around a guardrail that is not yet fixed is reported through private
  vulnerability reporting (see `SECURITY.md`), not a public issue. Publish it
  when the fix lands. A limit the design accepts and already documents in
  `docs/knowledge/guardrails/not-checked.md` is not such a bypass.
- Do not publish material you may want to license on other terms. Apache-2.0
  cannot be withdrawn from a version already pushed; making the repository
  private later protects only what has not been pushed.

## Ranked threats

| Threat | Boundary | Class | Risk | Mitigation | Status |
|---|---|---|---|---|---|
| Credential or client data enters Git history | private to public | Information disclosure | High | pre-commit secret scanning, CI, narrow examples, private workstation overlay | Mitigated |
| Malicious skill or installer change reaches a privileged machine | contributor to install | Tampering / elevation of privilege | High | reviewed changes, pinned releases, tests, vendor hashes; protected `main` with required `ci` | Branch protection enabled |
| A mutable upstream silently changes installed guidance | upstream to vendor | Tampering | High | immutable upstream commit plus verified content digest | Mitigated |
| Public defaults overwrite private local configuration | public to private overlay | Tampering | Medium | recursive merge owns only declared top-level keys; tests preserve private keys | Mitigated |
| Documentation exposes the names or controls of private client systems | private context to public docs | Information disclosure | Medium | generic examples and publication review | Mitigated |
| Issue and PR text exposes client, account or machine names | private context to public tracker | Information disclosure | Medium | the tracker rule above; no scanner checks tracker text for names | Partly mitigated |

As of 15 Dec 2026, this repository is public. Its
[main-branch protection](https://api.github.com/repos/jamesernet/agent-harness/branches/main/protection)
requires the aggregate `ci` check, applies to administrators, and disallows force
pushes and branch deletion. The aggregate includes the portable suite and
quality checks. These controls reduce the risk of a malicious change; they do
not establish that every reviewed change is safe.

Revisit this boundary when a new source can write agent configuration, a new
publication target is added, or a release begins executing code from another
unverified source.

## Setup interview boundary model

**Status:** for review, draft 1 · **As of:** 2026-12-29 ·
**Baseline:** `969bc9e` (interview source, as merged by #755) ·
**Scope:** private fragment/note preparation only · **Author:** Codex

The adopter supplies account names, paths and preferences. Repository files and
forge metadata supply observations, not permission. The executing agent may
prepare only the two reviewed files inside a confirmed private physical worktree.
Public/unverified destinations, symlink escapes, invalid data, conflicts and a
changed reviewed state stop the write. Activation remains a later owner action.

```mermaid
flowchart TB
    accTitle: Setup preparation crosses from guidance to private artifacts only
    accDescr: Public skill guidance reaches a local agent. Private adopter answers and observed repository state feed that agent, which prepares approved fragment and note files in a private worktree. Later activation by the owner is outside this interview.
    subgraph public[Public guidance]
        S["Setup skill"]
    end
    subgraph session[Local execution]
        A["Adopter"]
        I["Interview agent"]
    end
    subgraph private[Private configuration]
        R["Existing files and metadata"]
        F["Reviewed fragment and note"]
    end
    S -->|"Supplies procedure"| I
    A -->|"Supplies choices and exact approval"| I
    R -->|"Supplies observations, not authority"| I
    I -->|"Prepares only approved contained files"| F
```

*Data flow as designed; draft, for review, 29 Dec 2026. Baseline: `661c0d0` plus
`skills/setup-harness/SKILL.md`. The diagram describes a
model-followed procedure, not sandbox enforcement or observed activation. Re-checked at `661c0d0`: #755's squash merge left the earlier baseline,
`99f74ddf`, off `main`, and #763's reporting sentences in
`skills/setup-harness/SKILL.md` change no node.*

Text equivalent: public instructions guide a local agent; private answers and
observed configuration stay private. Only the adopter authorizes the exact two
private artifacts. Existing files cannot grant authority. No edge in this model
activates configuration or writes provider homes.

The following priorities are a qualitative ordering by potential consequence,
not measured probabilities. Likelihood is not estimated, so a numeric
likelihood-times-impact score is not assigned. Controls below are specified in
the skill; their presence is not proof that every model follows them.

| Priority | Threat and crossing | STRIDE | Mitigation and verification | Owner / status |
|---|---|---|---|---|
| 1 | A false private-owner claim or an escaping path sends live answers to public/external files | Spoofing, information disclosure | Verify forge visibility or explicit local-only confirmation; validate physical containment and reject symlink/nonregular output components. Unknown/public/symlink decision cases cover refusals. | Skill author; procedural controls, review required on change |
| 2 | An answer or repository note becomes a command or expands authority | Tampering, elevation of privilege | Treat observed text as data; use Git argument boundaries, no eval/source of drafts. The native-writer fixture round-trips shell syntax without executing it; it does not test arbitrary agent behavior. | Skill author; procedural controls, review required on change |
| 3 | A stale approved diff overwrites owner edits or duplicates registrations | Tampering | Re-read starting bytes and origins before writing; resolve conflicts, retain existing ownership, make unchanged reruns a no-op. Concurrent-edit/conflict/rerun decision cases cover the required decisions. No filesystem transaction guarantee is claimed. | Skill author; procedural controls, review required on change |
| 4 | A setup request becomes installation, login, routing activation or a policy lowering | Elevation of privilege | Prepare only a fragment/note; separate activation instructions. Approved-preparation and workstation-route cases preserve that boundary. Fixture readers create no account homes. | Skill author; procedural controls, review required on change |
| 5 | A transcript, diagnostic or hidden answer store leaks personal setup or consumes unnecessary resources | Information disclosure, repudiation, denial of service | Read scoped nonsecret keys; no credential-store/environment dumps, hidden answer database or automatic model/network login. Keep new artifacts private (0700 directories/0600 files), retain choices rather than a transcript, support cancellation. The client owns chat retention; no tamper-proof audit trail is claimed. | Skill author; procedural controls, review required on change |

An authorized person deliberately publishing their private files, a compromised
agent/client, full disk encryption and provider authentication are outside this
preparation model. Local path/visibility checks do not establish authentication
isolation. Independent review must check this boundary and report its limits;
no security or compliance certification follows from the fixture or decision
scorer. Revisit this model if the interview gains an activation path.

## Visibility-change checklist

- Complete a current-tree and full-history secret scan.
- Confirm the repository license and preserve all third-party notices.
- Enable private vulnerability reporting.
- Enable branch protection or a repository ruleset requiring the portable and
  quality CI jobs on `main`.
- Confirm private consumer configuration stays private and installation is pinned
  to a tested release.
- Change repository visibility, then update the website copy that describes it
  as private.
