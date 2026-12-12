<!-- Example on invented data, written to written-deliverables version 1.0 and findings-and-evidence version 1.0. -->

# ledger-api dependency review: upgrade httpwire before the next release

**Status:** for review, revision 1 · **As of:** 2026-12-10 ·
**Baseline:** ledger-api main @ 4c1e9b2 (`pyproject.toml`, `requirements.lock`, `.updatebot.yml`, `src/`); egress proxy logs from 2026-11-10 to 2026-12-09 ·
**Scope:** the Python packages ledger-api declares and locks ·
**Author:** Claude Code (claude-opus-5-5) for the platform team lead

Changed during the work: a branch, `review/httpwire-redirect`, holds one new test file for R1. It is not merged.

## Upgrade httpwire to 2.4.2 before the next release; the rest can wait

ledger-api locks httpwire 2.4.1, which sends the service's bearer token to a different host when a server redirects there (R1, Blocking). ledger-api's client sets no redirect option, so it probably follows redirects: inferred from the code and httpwire's documented default. No redirect appears in 30 days of logs. Likelihood not estimated: 30 days is too short a record for a number. The other 2 findings are Minor and can go in the normal update cycle. The tech lead has 1 decision: we recommend moving the settings to TOML (Tom's Obvious Minimal Language) and dropping yamlette, which is no longer maintained (R4).

## Question and scope

The platform team lead asked whether ledger-api's dependencies are safe to ship in the release planned for 2026-12-17. In scope: the packages in `pyproject.toml` and `requirements.lock`, and the update bot's settings. Out of scope: operating system packages in the container image, licences, and the deployment repositories that hold ledger-api's settings files.

## Coverage and limits

Each locked package was checked against the package index's advisory feed and its own changelog. Direct imports were compared with the declared packages by searching `src/`. The egress proxy logs were searched for redirects from the rates provider. The client's redirect setting was checked by reading `src/ledger/rates.py`.

These were not checked, for the reasons given:

- **Redirect behaviour at run time.** The redirect setting was read in the code, not exercised against the live rates provider. Calling the provider from a test would need a production token.
- **Operating system packages in the container image.** Out of scope.
- **Licences.** Not asked for.
- **Advisories the feed does not carry.** The feed's coverage of small packages is unknown.
- **Dynamic imports.** The import search was a text search. Assumed: ledger-api imports no package by a computed name. If it does, R2 may undercount.
- **Who else reads the settings file.** The deployment repositories are out of scope, so R4's recommendation rests on an assumption, stated there.

## Findings

The 3 defects, most severe first.

### R1. httpwire 2.4.1 forwards the bearer token when a server redirects to another host

**Kind:** defect · **Severity:** Blocking · **State:** Open

**Condition.** `requirements.lock`, line 41, pins httpwire 2.4.1. `src/ledger/rates.py`, line 18, creates the client as `httpwire.Client(timeout=5)`, with no redirect option, and line 22 sends the bearer token in the `Authorization` header. A local test, `tests/repro/test_redirect_header.py` on branch `review/httpwire-redirect`, redirected a request from one test host to a second. The second host received the `Authorization` header. Output: `evidence/r1-repro.txt`.

**Criterion.** RFC 9110 (HTTP Semantics), section 15.4, says a client following a redirect should consider removing the `Authorization` header where there are security implications. httpwire's changelog for 2.4.2 removes it on every redirect to another host.

**Effect.** If the rates provider, or anything between us and it, answers with a redirect to another host, that host receives the service's token. Per the rates provider's key settings page, the token reads all rate data on the account. ledger-api probably follows such a redirect: httpwire's documentation says the client follows redirects unless told not to, and line 18 does not tell it. The egress logs show 0 redirects in 30 days. Likelihood not estimated: 30 days with none is too short a record for a number. The rates provider's statement of its redirect behaviour would narrow it.

**Basis:** Observed, by the local test above · **Certainty:** Established

**Recommendation.** Upgrade httpwire to 2.4.2, and merge the test from `review/httpwire-redirect` so the header stays dropped (ledger-api maintainers).

**Verify.** `requirements.lock` pins httpwire 2.4.2 or later, and `tests/repro/test_redirect_header.py` passes in continuous integration.

### R2. 3 packages that ledger-api imports directly are locked but not declared

**Kind:** defect · **Severity:** Minor · **State:** Open

**Condition.** `src/ledger/amounts.py`, line 3, imports amountkit; `src/ledger/clock.py`, line 5, imports tzshim; `src/ledger/rates.py`, line 7, imports retryable. All 3 are in `requirements.lock` only as dependencies of other packages; none is in `pyproject.toml`.

**Criterion.** The platform handbook's dependency policy, under "Declaring dependencies", says every package the code imports is declared in `pyproject.toml`.

**Effect.** If an upstream package drops one of them, the next lock probably removes it and ledger-api fails at import; that is inferred from how the lock is built, not tried. The failure would show in continuous integration before release, so the right outcome is still reached, with avoidable friction.

**Basis:** Observed, by text search of `src/` and reading `pyproject.toml` · **Certainty:** Established

**Recommendation.** Declare the 3 packages in `pyproject.toml` with their current minimum versions (ledger-api maintainers).

**Verify.** `pyproject.toml` lists amountkit, tzshim and retryable, and a fresh lock still resolves.

### R3. The update bot is set to skip the dev dependency group

**Kind:** defect · **Severity:** Minor · **State:** Open

**Condition.** `.updatebot.yml`, line 9, sets `ignore-groups: [dev]`. `requirements.lock`, line 88, pins the test runner, testbench, at 7.2.0. The package index lists testbench 8.4.1 as its latest release on 2026-12-10.

**Criterion.** The platform handbook's dependency policy, under "Update cadence", says every dependency group gets update proposals at least monthly.

**Effect.** Test tooling drifts, and the eventual upgrade is larger. Nothing fails today. The skip probably explains why testbench is a major version behind: inferred from the setting, because the bot's run history was not read.

**Basis:** Observed in `.updatebot.yml` · **Certainty:** Established

**Recommendation.** Remove `dev` from `ignore-groups` (platform team).

**Verify.** The bot opens a proposal for the dev group in its next monthly run.

## Decisions for the owner

One decision is open. It has no severity.

### R4. Move ledger-api's settings to TOML in the first release of 2027, and drop yamlette

**Kind:** decision · **State:** Open

**Condition.** yamlette reads ledger-api's YAML (YAML Ain't Markup Language) settings file. Its last release on the package index is dated 2024-03-02, and its project page shows the repository archived on 2026-06-01. It is called from 11 places in `src/`.

**Question.** Should ledger-api move off yamlette, or keep it and own any fixes?

The options are these:

- **Move the settings file to TOML and read it with the standard library.** For: no third-party parser to maintain. Against: every deployment's settings file has to change in the same release. Effort: about 2 days for ledger-api itself, inferred from the 11 call sites; the deployment side was not sized.
- **Keep yamlette and vendor a copy.** For: no settings change. Against: the team owns every fix in the parser, security fixes included.

**Recommendation.** Move to TOML in the first release of 2027. Assumed: nothing outside ledger-api's own deployments reads the YAML file. If something does, keeping yamlette for one more quarter is the better choice.

**Who decides.** The ledger-api tech lead, before planning for the first release of 2027.

**Basis:** Observed on the package index, the project page and in `src/` · **Certainty:** Established

## Worklist

The fixes in the order to do them.

| Order | Finding | Fix | Owner |
|---|---|---|---|
| 1 | R1 | Upgrade httpwire to 2.4.2 and merge the redirect test, before 2026-12-17 | ledger-api maintainers |
| 2 | R2 | Declare amountkit, tzshim and retryable in `pyproject.toml` | ledger-api maintainers |
| 3 | R3 | Remove `dev` from `ignore-groups` in the bot settings | Platform team |
