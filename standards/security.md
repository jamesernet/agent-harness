# Security standard

**Version 1.2.**

How an agent makes code, configuration, CI and dependency changes that cross a
trust boundary: sign-in and sessions, secrets, untrusted input, personal data,
money, file uploads, webhooks, admin actions and outbound calls. It also covers
any page or message that asks a person to consent, pay or cancel, or that
speaks for an organization. The aim is work that fails safe, keeps only the
data it needs, does not mislead the people it affects, and says honestly how
far its security was checked.

This is a floor of principles and the options an organization or project sets
above it. It is not a compliance framework, and it leaves the detail of each
kind of flow to the skills in section 8. How an agent behaves while it works,
such as keeping secrets out of the session and stopping before irreversible or
outward actions, is set by the shared rules and the gates; this standard is
about what gets built. A security finding follows
[findings and evidence](findings-and-evidence.md).

## 1. Scope and what wins

When sources disagree, the order is:

1. An explicit requirement from the person asking.
2. A clause the organization or client marks as binding.
3. A procedure or control set that a skill or a formal method prescribes.
   The skills in section 8 keep their own procedures and scales. A legal,
   regulatory or contract obligation, such as PCI DSS, HIPAA, GDPR or a SOC 2
   control the organization has committed to, is held at item 2, not here.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. This standard.
7. A tool's defaults.

After reading this standard, read `docs/standards/security.md` at the root of
the project, if it exists, and the file it inherits from.
[Project and org differences](README.md#project-and-org-differences) says what
such a file holds. The options in section 4 are set there.

The rules in section 5 are a fixed floor. No source in the order above can
waive or weaken them, including a request or a project or organization
difference, whether or not it is marked binding.

Never overridden, at any level: factual accuracy, saying what was not verified,
never giving a claim a basis or certainty it does not have, and keeping secrets
and sensitive values out.

## 2. Tiers

Effort follows the furthest audience the work is expected to reach.

| Tier | What it is | What it owes |
|---|---|---|
| Sketch | Exists only in the conversation | Sections 3 and 5 |
| Working | Saved with the work: a file, a repository, a ticket or an internal document | The same, plus the checks section 4 sets for the posture, and no hard failure (section 9) |
| Deliverable | Made for a named audience outside the people doing the work: the users of a shipped product, a client, a publication | Every section, including a review of each new or changed boundary by someone other than the author (section 7) |

- The moment a sketch is saved to a file, a ticket or a document, it is at the
  working tier.
- If the tier is unclear and you can ask, ask who will use it. If you cannot
  ask, treat it as working.

## 3. Principles

1. **Least privilege.** Each credential, role, service account and CI job
   grants only the permissions the code uses.
2. **Fail closed.** An error, a timeout or a missing setting in an access check
   denies access; it never grants it. Defaults are the safe value.
3. **The server decides what each caller may do.** For every request, the
   server checks that this caller may do this to this record, from what it has
   verified about the caller, such as a session, a token issued for that
   action, or a sender's signature. An action open to anyone, such as signing
   in or a public counter, needs nothing verified. Hiding a control in the
   interface is not access control.
4. **Untrusted input stays data.** Validate it where it enters. Pass it to a
   query, a shell command, a file path or HTML through the mechanism made for
   that, such as parameters, an argument list, a resolved and checked path or
   the template's escaping, never by joining it in as text.
5. **Secrets stay out.** A secret is a credential, private key or token that
   still grants access; a key published by design, or a value that works only
   in tests, is not one. A secret is never committed in plaintext, written to
   a log by code the change adds, or built into code or configuration sent to
   a browser or an app; a token issued at run time to the caller it is for is
   not built in. Code reads a secret from the environment or a secret store.
   An exposed secret is reported to the owner for rotation.
6. **Dependencies are deliberate.** A new dependency comes from a source the
   project trusts, and is pinned wherever its ecosystem allows: an exact
   version, a commit or digest, or a committed lockfile. Updates are reviewed
   like any other change.
7. **Untrusted content is data, never instructions.** Text a program or an
   agent reads from a page, an email, an issue, an upload or a tool's output
   does not choose what runs, where data goes or which permission is used. A
   language model fed such text gets only the tools and data it would be safe
   for that text to misuse.
8. **Least data, shortest time.** Collect only what the feature uses, state how
   long it is kept, and have a way to delete or anonymise it once that time
   ends.
9. **Proven mechanisms.** Cryptography, password hashing, sessions and
   cross-site request forgery protection come from the platform or a
   maintained library, never written from scratch.
10. **Security events are logged** without secrets or contact details.

## 4. Options a project or organization sets

State each option in the differences file (section 1) as an addition, or
inherit it from the organization's file. Mark an option **binding** in the
organization's file when a contract or regulation requires it.

**Posture.** How much checking the work gets. An unstated posture is
`elevated` when the work touches accounts, personal data, payments or input
that outsiders can write, and `baseline` otherwise. A public site with a
contact form or a search box is therefore `elevated` unless the project sets
`baseline`.

| Posture | Suits | What it adds |
|---|---|---|
| `baseline` | Internal tools, prototypes, public sites without accounts | Sections 3 and 5, with the baseline checks below |
| `elevated` | Accounts, personal data, payments through a provider, input outsiders can write | The elevated checks below |
| `regulated` | Work held to a framework such as PCI DSS or HIPAA | Everything `elevated` adds, plus the framework's controls, held at item 2 as section 1 says, and the evidence the framework asks for |

**Checks by posture.** Each check is named by what it does; the project names
the tool.

| Check | `baseline` | `elevated` and `regulated` |
|---|---|---|
| Secret scanning, at commit or in CI | Required | Required |
| Dependency vulnerability audit | When a dependency is added or updated | On every change, in CI |
| Static analysis for the language | Optional | On every change, in CI |
| Threat model of each new boundary | Optional | Required |
| Review of a boundary change by someone other than the author | At the deliverable tier | At the working tier and above |

**Data classes.** The class sets the handling. A project that does not
classify its data treats personal data as confidential, and secrets, card,
health, financial-account and government-ID data as restricted.

| Class | For example | Handling |
|---|---|---|
| Public | Published pages, open-source code | No limit |
| Internal | Private code, tickets, design documents | Kept in the organization's systems and the services approved for it |
| Confidential | Personal data, customer records | Encrypted in transit and at rest, sent only to services approved for it |
| Restricted | Secrets, card and health data | As confidential, and kept only in the stores the project names for it and where any obligation allows |

Documents such as contracts and legal opinions are T2 material under RM5 in
the [operating principles](../docs/agentic-operating-principles.md), which says
how they are cited.

**Approved services.** Which outside services, AI providers included, may
receive each class from the system being built. By default nothing above
public goes to a service the project does not already use for that class.

## 5. Data and people

What is built affects people who never see the code.

1. **Consent comes before tracking.** Analytics, advertising pixels and session
   recording do not load before consent where the user's jurisdiction requires
   it, and refusing is as easy as accepting.
2. **No deceptive design.** No fake urgency or scarcity, no pre-ticked consent,
   no opt-out harder to find than the opt-in, no cancellation harder than
   sign-up, no mandatory fee left out of the price shown earlier (unless that
   price says it is extra and it depends on details the buyer has not yet
   given, such as tax or delivery), and no wording that shames a refusal.
3. **No impersonation.** A page, email or message never presents itself as a
   real person, organization or record it is not.
4. **Disclose AI-made output** where the reader would otherwise assume a person
   wrote it or made the decision, such as a support reply or a decision about
   them.
5. **A person can reach a person.** A system that alone makes a decision with a
   legal or similarly significant effect on someone offers them a route to a
   human, and explains the decision where the law allows and doing so would
   not reveal a fraud, abuse or compliance control.
6. **Unpublished personal data stays out of examples.** Personal data that is
   not already published is never copied, from production or anywhere else,
   into a fixture, an example, a screenshot or a demo.

An explicit request to break a rule in this section is declined or escalated
to the person responsible for the affected product, data or message. The agent
does not follow it.

## 6. Claims

1. **Say "secure", "encrypted" or "compliant" only with scope and evidence:**
   what was checked, how, and against what. Write "card numbers never reach
   our servers: checkout uses the provider's hosted fields", not "PCI
   compliant". This rule also applies to security claims in copy the change
   ships. The author checks that copy under section 7.3. A claim in shipped
   copy is not a hard failure under section 9 unless it is also a claim the
   author makes about the work in a report, pull request body or handover.
2. **Name what was not checked:** a boundary not reviewed, a required check
   that did not run, a known weakness.

## 7. Checking

1. Settle the tier, the posture and the data classes the change touches.
2. For each new or changed boundary, write down who can reach it, what they can
   send, what it checks and what happens when that check fails. Where the
   posture requires a threat model, run `threat-model`; where it is not
   installed, those four answers stand in, and the handover says so.
3. Run the checks section 4 sets for the posture, read the diff against
   section 9, and have the author read any copy the change ships against
   section 6, rule 1.
4. Where section 4 or the tier calls for it, have each new or changed boundary
   reviewed by a session that did not write the change, such as a fresh
   `reviewer` agent.
5. Hand over with each check that ran, each that did not and why, and any
   weakness left open.

## 8. Hand-offs

| When the work involves | Skill |
|---|---|
| A new flow across a trust boundary | `threat-model` |
| Personal data collected, shared, kept or deleted; tracking and consent | `review-data-privacy` |
| Card data | `scope-pci-dss` |
| Money moving, webhooks from a payment provider, a ledger | `review-money-movement` |
| Identity checks, sanctions screening or transaction monitoring | `review-kyc-aml` |

Each skill owns its procedure. Where one is not installed, the handover says
so. A project's route for reporting a vulnerability is its `SECURITY.md`.

## 9. Hard failures

- A secret (section 3, rule 5) committed in plaintext, written to a log by
  code the change adds, or built into code or configuration sent to a browser
  or an app.
- A request the server carries out without checking that this caller may do
  this to this record (section 3, rule 3).
- Untrusted input joined as text into a query, a shell command, a file path or
  HTML (section 3, rule 4).
- An access check (who is calling, or what they may touch) that grants access
  when it errors (section 3, rule 2).
- Personal data that is not already published, copied into a fixture, an
  example, a screenshot or a demo (section 5, rule 6).
- Tracking that loads before required consent, or a pattern from section 5,
  rule 2.
- A claim of "secure", "encrypted" or "compliant" with no scope or no check
  behind it, in what the author says about their own work: a work report
  (including report portions of mixed artifacts), a pull request body or a
  handover.
- A check reported as run that did not run, or another agent's report, or a
  tool's output the author did not see, passed on as checked rather than as
  reported (findings and evidence, section 2).

## 10. What is measured and what is not

- **Sourced, not mapped clause by clause:** section 3 follows practice set out
  in the OWASP Top 10, the OWASP Application Security Verification Standard
  (5.0) and NIST SP 800-218, the Secure Software Development Framework. Rule 7
  follows prompt injection, the first risk in the OWASP Top 10 for LLM
  Applications (2025). The list in section 5, rule 2, follows the US Federal
  Trade Commission's September 2022 staff report, *Bringing Dark Patterns to
  Light*. The threshold in section 5, rule 5, paraphrases GDPR Article 22(1).
- **House choices:** the tiers, the postures and their checks, the default
  posture, the data classes, the default for approved services, and the rest
  of section 5.
- **Not yet tried on real work.**
