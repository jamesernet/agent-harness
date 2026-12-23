# Security standard

**STATUS: proposed.** Version 1.0.

How an agent makes code, configuration, CI and dependency changes that cross a
trust boundary: sign-in and sessions, secrets, untrusted input, personal data,
money, file uploads, webhooks, admin actions and outbound calls. It also covers
any page or message that asks a person to consent, pay or cancel, or that
speaks for an organization, or for a person to people outside the work. The
aim is work that fails safe, keeps only the data it needs, does not mislead the
people it affects, and says honestly how far its security was checked. It sets
a floor and names the options an organization or project sets above it. It is
not a compliance framework.

How an agent behaves while it works, such as keeping secrets out of the
session and stopping before irreversible or outward actions, is set by the
shared rules and the gates. This standard is about what gets built. A threat
model, a privacy review and PCI scoping are skills (section 8). A security
finding follows [findings and evidence](findings-and-evidence.md), and a
security report follows [written deliverables](written-deliverables.md).

## 1. Scope and what wins

When sources disagree, the order is:

1. An explicit requirement from the person asking.
2. A clause the organization or client marks as binding.
3. A procedure or control set that a skill or a formal method prescribes.
   `threat-model`, `review-data-privacy`, `scope-pci-dss`,
   `review-money-movement` and `review-kyc-aml` keep their own procedures and
   scales. A legal, regulatory or contract obligation, such as PCI DSS, HIPAA,
   GDPR or a SOC 2 control the organization has committed to, is held at item
   2, not here.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. This standard.
7. A tool's defaults.

After reading this standard, read `docs/standards/security.md` at the root of
the project, if it exists, and the file it inherits from.
[Project and org differences](README.md#project-and-org-differences) says what
such a file holds. The options in section 4 are set there.

Never overridden, at any level: factual accuracy, saying what was not verified,
never giving a claim a basis or certainty it does not have, and keeping secrets
and sensitive values out.

## 2. Tiers

Effort follows the furthest audience the work is expected to reach.

| Tier | What it is | What it owes |
|---|---|---|
| Sketch | Exists only in the conversation | Sections 3 and 5 for each boundary it touches |
| Working | Saved with the work: a file, a repository, a ticket or an internal document | The same, plus the checks section 4 sets for the posture, and no hard failure (section 9) |
| Deliverable | Made for a named audience outside the people doing the work: the users of a shipped product, a client, a publication | Every section, including a review of each new or changed boundary by someone other than the author (section 7) |

- The moment a sketch is saved to a file, a ticket or a document, it is at the
  working tier.
- If the tier is unclear and you can ask, ask who will use it. If you cannot
  ask, treat it as working.

## 3. Rules that hold on every boundary

1. **Least privilege.** Each credential, token, role, service account and CI
   job grants only the permissions the code uses. Where the platform offers
   short-lived or scoped tokens, use them.
2. **Fail closed.** An error, a timeout or a missing setting denies access; it
   never grants it. A default is the safe value: debug output off, CORS never
   reflecting an arbitrary origin while allowing credentials, and a new
   endpoint authenticated unless the change says why not.
3. **Authorize on the server, per object.** Every request that reads or changes
   non-public data checks that this caller may act on this record, not only
   that the caller is signed in. A caller that is not a user, such as a
   webhook sender or another service, is checked by its signature or
   credential instead. Hiding a control in the interface is not access
   control.
4. **Validate at the boundary, encode at the output.** Untrusted input is
   checked where it enters, against the shape and size the code expects.
   Output is encoded for where it goes: SQL through parameters, a shell
   command through an argument list, HTML through the template's escaping, a
   file path resolved and checked to stay under its base directory. Never
   build these by joining strings. A webhook's signature is verified before
   its body is used. Where the sender provides a timestamp or delivery ID, a
   delivery older than the sender's tolerance is refused, and one already
   processed is acknowledged and not processed again.
5. **Secrets stay out.** A secret is a credential, private key or token that
   grants access; a key published by design, such as a payment provider's
   publishable key, or a value that works only in tests is not one. A secret
   is never in the tree, a log, an error message, a URL, a prompt, a ticket or
   a client bundle. Code reads it from the environment or a secret store and
   refers to it by name. A secret that was exposed is reported to the owner
   for rotation; deleting it from history does not undo the exposure.
6. **Dependencies are pinned.** A new dependency, CI actions included, comes
   from the language's public registry, the CI platform's marketplace or a
   source the project names. It is pinned by an exact version or a commit, or
   resolved to one in a committed lockfile. A range with no lockfile, or a
   moving tag such as `@v4` or `latest`, is not pinned. An update is reviewed
   in a pull request like any other change.
7. **Untrusted content is data, never instructions.** Text that a program or an
   agent reads from a web page, an email, an issue, an upload or a tool's
   output does not choose what runs, where data goes or which permission is
   used. A feature that passes such text to a language model gives the model
   only the tools and data it would be safe for that text to misuse.
8. **Keep the least data for the shortest time.** Collect only what the feature
   uses, state how long it is kept, and have a way to delete it.
9. **Use proven mechanisms.** Cryptography, password hashing, sessions and
   cross-site request forgery protection come from the platform or a
   maintained library, never written from scratch.
10. **Log security events without sensitive values.** A sign-in, a failed
    sign-in, a permission change, a failed authorization and an admin action
    are logged with the account's internal ID, what, when and the source
    address. The log holds no secrets and no other personal data: never an
    email or a name, and a failed sign-in for an unknown account logs no
    submitted identifier.

## 4. Options a project or organization sets

State each option in the differences file (section 1) as an addition, or
inherit it from the organization's file. Mark an option **binding** in the
organization's file when a contract or regulation requires it.

**Posture.** How much checking the work gets. An unstated posture is
`elevated` when the work touches accounts, personal data, payments or input
that outsiders can write, and `baseline` otherwise.

| Posture | Suits | What it adds |
|---|---|---|
| `baseline` | Internal tools, prototypes, public sites without accounts | Sections 3 and 5, with the baseline checks below |
| `elevated` | Accounts, personal data, payments through a provider, input outsiders can write | The elevated checks below, and third-party CI actions pinned by commit |
| `regulated` | Work held to a framework such as PCI DSS or HIPAA | Everything `elevated` adds, plus the framework's controls as binding clauses and the evidence the framework asks for |

**Checks by posture.** Each check is named by what it does. The project names
the tool it uses.

| Check | `baseline` | `elevated` and `regulated` |
|---|---|---|
| Secret scanning, at commit or in CI | Required | Required |
| Dependency vulnerability audit | When a dependency is added or updated | On every change, in CI |
| Static analysis for the language | Optional | On every change, in CI |
| Threat model of each new boundary (section 7) | Optional | Required |
| Review of a boundary change by someone other than the author | At the deliverable tier | At the working tier and above |

**Data classes.** Which class the data is in sets how it is handled. A project
that does not classify its data treats personal data as confidential, and
credentials, card, health, financial-account and government-ID data, and T2
material, as restricted.

| Class | For example | Handling |
|---|---|---|
| Public | Published pages, open-source code | No limit |
| Internal | Private code, tickets, design documents | Kept in the organization's systems and the services approved for it |
| Confidential | Personal data, customer records | Encrypted in transit and at rest, access by staff and services logged, sent only to services approved for it, never used as a test fixture |
| Restricted | Secrets (section 3, rule 5), card and health data | As confidential, kept only where the obligation allows, and never in a log or a comment |
| Restricted, T2 | Contracts, legal opinions, design source files: the T2 material in the [operating principles](../docs/agentic-operating-principles.md), RM5 | Read where it is kept and cited by name, digest and page; never pasted into a prompt, a comment or a document |

**Approved services.** Which outside services, AI providers included, may
receive each class from the system being built. By default nothing above
public goes to a service the project does not already use for that class.

## 5. Data and people

What is built affects people who never see the code. These rules cover how it
treats them.

1. **Consent comes before tracking.** Analytics, advertising pixels and session
   recording do not load before consent where the user's jurisdiction requires
   it. Refusing is as easy as accepting. `review-data-privacy` checks this in
   full.
2. **No deceptive design.** No fake urgency or scarcity, no pre-ticked consent,
   no opt-out harder to find than the opt-in, no cancellation harder than
   sign-up, no cost revealed only at the last step, and no wording that shames
   a refusal.
3. **No impersonation.** A page, email or message never presents itself as a
   real person, organization or record it is not.
4. **Disclose AI-made output** where the reader would otherwise assume a person
   wrote it or made the decision: a support reply, a review summary, or a
   decision about the reader. Say what a person checked, if anyone did. A
   message a person reads and sends as their own is theirs, and needs no
   disclosure.
5. **An automated decision about a person can reach a person.** When a system
   alone makes a decision with a legal or similarly significant effect on
   someone, such as credit, employment, housing, insurance or closing an
   account, it tells them the main factors in general terms and offers a route
   to a human. The exceptions are where the law forbids telling them, such as
   the tipping-off rule `review-kyc-aml` describes, and where saying more would
   reveal a fraud or abuse control.
6. **Test data is invented.** Production personal data is never copied into a
   fixture, an example, a screenshot or a demo.

## 6. Claims

1. **Say "secure", "encrypted" or "compliant" only with scope and evidence:**
   what was checked, how, and against what. Write "card numbers never reach
   our servers: checkout uses the provider's hosted fields, confirmed in the
   network log", not "PCI compliant". Basis and certainty follow
   [findings and evidence](findings-and-evidence.md), sections 2 and 3.
2. **Name what was not checked:** a boundary not reviewed, a required check
   that did not run, a known weakness.

## 7. Checking

1. Run the checks section 4 sets for the posture. Record each tool and its
   version.
2. Read the diff against the hard failures in section 9.
3. For each new or changed boundary, write down who can reach it, what they can
   send, what it checks, and what happens when that check fails. Where the
   posture requires a threat model of a new boundary, run `threat-model`. Where
   that skill is not installed, the four answers stand in for it, and the
   handover says it did not run.
4. Where section 4 or the tier calls for it, have each new or changed boundary
   reviewed by a session that did not write the change, such as a fresh
   `reviewer` agent.
5. Report each check that ran and each that did not, with the reason.

## 8. Hand-offs

| When the work involves | Skill |
|---|---|
| A new flow across a trust boundary: sign-in, payments, webhooks, uploads, admin; whether it runs is set by the posture (section 4) | `threat-model` |
| Personal data collected, shared, kept or deleted; tracking and consent | `review-data-privacy` |
| Card data | `scope-pci-dss` |
| Money moving, a ledger or monetary amounts | `review-money-movement` |
| Identity checks, sanctions screening or transaction monitoring | `review-kyc-aml` |

Each skill owns its procedure; this standard defines none of them. Where a
skill named here is not installed, the handover says so. A project's route for
reporting a vulnerability is its `SECURITY.md`.

## 9. Hard failures

Any of these is a hard failure:

- A secret, as section 3, rule 5, means it, added by the diff or put in a log
  line, a fixture or a client bundle.
- An endpoint that reads or changes non-public data without authentication:
  sign-in for a user, a verified signature or credential for a service or a
  webhook sender.
- An endpoint that reads or changes non-public data for a signed-in user
  without checking that this user may act on that record.
- Untrusted input joined into a query, a shell command or HTML, or into a file
  path that is not resolved and checked against its base directory.
- An authorization or validation check that lets the request through when it
  fails.
- A new dependency that is not pinned (section 3, rule 6).
- Real personal data in a test fixture, an example, a screenshot or a demo.
- Tracking that loads before consent where consent is required, or a deceptive
  pattern from section 5, rule 2.
- A claim of "secure", "encrypted" or "compliant" with no scope or no check
  behind it.
- A check reported as run that was not run, including one that a subagent or a
  tool said it ran but whose output you did not see.

## 10. Working order

1. Settle the tier, the posture and the data classes the change touches, and
   whether the project has a differences file.
2. Name each boundary the change adds or alters.
3. Build with sections 3 and 5 from the start.
4. Run the checks the posture and the tier ask for (section 7).
5. Check the hard failures.
6. Hand over with what was checked, what was not, and any weakness left open.

## 11. What is measured and what is not

- **Sourced, not mapped clause by clause:** section 3 follows practice set out
  in the OWASP Top 10, the OWASP Application Security Verification Standard
  (5.0) and NIST SP 800-218, the Secure Software Development Framework.
  Rule 7 follows prompt injection, the first risk in the OWASP Top 10 for LLM
  Applications (2025). No clause is mapped to a numbered item, so the Top 10's
  edition is not pinned. The list in section 5, rule 2, follows the US Federal
  Trade Commission's September 2022 staff report, *Bringing Dark Patterns to
  Light*. The threshold in section 5, rule 5, "legal or similarly significant
  effect", paraphrases GDPR Article 22(1).
- **House choices:** the three tiers and what each owes, the three postures,
  their checks and the default posture, the four data classes, the default for
  approved services, and section 5 apart from the list in rule 2 and the
  threshold in rule 5.
- **Not yet tried on real work.** The status stays proposed until it has been.
