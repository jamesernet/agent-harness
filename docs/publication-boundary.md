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

```text
Public source -- tested-tag install --> Local agent configuration
                                                ^
                                                | local inputs
                                  Private overlay + project rules

Public text ---- publish sync ------> Configured website files
                       ^
                       | target map: llmctx.publish
                Private Git config
                       | registry: llmctx.repo
                       v
Public hook code -- hook refresh ---> Registered repository hooks
```

*Data flow as designed; draft, for review, 29 Dec 2026. Baseline: `b025e6fdfb516399c3771c9523467f724560b088`;
sources: `bin/bootstrap.sh`, `bin/build-adapters.sh`, `bin/lib/publish.sh`,
`bin/publish-sync.sh` and `bin/install-git-hooks.sh`. The figure describes
ownership and explicit operations, not an observed installation or publication.*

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
