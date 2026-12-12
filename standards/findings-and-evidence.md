# Findings and evidence standard

**STATUS: proposed.** Version 1.0.

How an agent records a finding and says how it knows: what a claim rests on, how
settled it is, how much it matters and where it stands. It applies wherever a
claim or a finding is written down: an audit, a review, a diligence write-up, a
report, a ticket or a diagram label. The aim is that a reader of two reports,
from two skills or two agents, reads the same words the same way.

[Written deliverables](written-deliverables.md) says how the document around the
findings is made. The [visualization standard](visualization.md) says how a
diagram shows certainty with line style; the words it uses are the ones below.

## 1. Scope and what wins

When sources disagree, the order is:

1. An explicit requirement from the person asking.
2. A format, scale or label set that a skill or a formal method prescribes. A
   skill that rates findings P0 to P3, or a method such as CVSS, keeps its own
   scale; section 5 maps it onto this one.
3. A clause the organization or client marks as binding.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. This standard.
7. A tool's defaults.

After reading this standard, read `docs/standards/findings-and-evidence.md` at
the root of the project, if it exists, and any file it inherits from.
[Project and org differences](README.md#project-and-org-differences) says what
such a file holds.

Four things are never overridden, at any level:

- Factual accuracy.
- Saying what was not verified.
- Never stating a claim on a stronger basis than it has (section 2).
- Keeping secrets and sensitive values out.

## 2. Basis: what a claim rests on

Every claim rests on one of five bases. Name the basis wherever it is not
"observed", and wherever a reader could assume a stronger one.

| Basis | Meaning | How to write it |
|---|---|---|
| Observed | The author saw, measured or reproduced it, and can say how | "Observed in the browser on 12 Dec", "Reproduced with the request below", "Measured at the 390 px viewport" |
| Documented | A document records it | "Per the signed agreement", "The runbook says" |
| Reported | A person or a third party said it | "Reported by the support lead", "Recalled by a participant", "Alleged by the counterparty" |
| Inferred | Reasoned from other evidence | "Inferred from the build config", "Inferred: the two accounts share a controller, because…" |
| Assumed | Taken as given so the work can go on | "Assumed: the staging data matches production. If not, finding 4 falls away" |

Three distinctions to keep:

- **A document that records a statement shows the statement was made, not that
  it is true.** An invoice shows that an invoice was issued.
- **A documented procedure shows what was intended.** Call it "as designed"
  until something shows it was followed.
- **A firsthand recollection is not an allegation.** Write "recalled by". Use
  "alleged" only for an accusation, and always name who makes it: "alleged by
  the counterparty", never a bare "alleged". Never use "alleged" for your own
  doubt; that is "unverified".

How it was observed is detail inside a basis, not a basis of its own:
browser-observed, code-inspected and screenshot-only are all "observed", and the
method goes in the sentence. A claim that another agent, a subagent or a tool
reported, and that you did not check, is "reported", with the reporter named.

State an assumption the argument depends on, with what changes if it is wrong.

## 3. Certainty: how settled it is

Certainty is separate from basis. Three words, and no others:

| Certainty | When to use it | In prose |
|---|---|---|
| Established | Observed or reproduced; or a primary record shows it; or two independent sources agree | No qualifier needed |
| Probable | Inferred from evidence that points one way, and nothing contrary was found | "Probably", with what it is inferred from |
| Unverified | Nothing yet establishes it: a single report, a recollection, an assumption, or a check not run | "Unverified", with what would settle it |

- **Never upgrade in retelling.** A claim keeps its certainty when it is
  summarized, quoted into an executive summary or passed between agents.
- **A claim about a design or a proposal is not a claim about what happened.**
  "Intended", "as designed" and "proposed" say what a claim is about, not how
  sure it is. "The control is designed to hold the payment" can be established;
  "the control held the payment" needs its own basis.
- **Likelihood is not certainty.** For a chance that something will happen, give
  a number or a range ("about 1 in 10", "60 to 80 percent"). If a word is used,
  print the number beside it. Readers spread a bare "likely" across most of the
  scale.
- **Do not add a separate high, medium or low confidence label.** Writers move
  it in step with certainty, and the words collide with severity. Where a skill
  has one, map it: high to established, medium to probable, low to unverified.

## 4. Kind: defect, decision or observation

Before a finding gets a severity, say what kind it is.

- **Defect**: something is wrong against a stated criterion. It gets a severity
  (section 5).
- **Decision**: the owner has to choose, and either choice can be right. It gets
  no severity. State the question, the options with their tradeoffs, a
  recommendation and who decides.
- **Observation**: worth knowing, with no action asked. It gets no severity.

A missing opportunity is a decision, not a low-severity defect. A choice the
owner has already made and confirmed is not a finding at all; say so once in the
coverage section, so the next reviewer does not raise it again.

## 5. Severity

Severity says how much a defect matters, judged by its consequence for the
people who rely on the thing reviewed. It applies to defects only.

| Severity | Consequence |
|---|---|
| Blocking | The thing cannot do its main job for its main audience, or causes harm that is hard to undo: data lost, a security or privacy exposure, money charged or promised wrongly, a page removed from search, instructions that break the system, a deliverable materially wrong. Not ready until fixed. |
| Major | The main job works, but a case that matters gets a wrong result, or needs a workaround people would not find unaided. |
| Minor | The right outcome is reachable, with avoidable friction, a gap or a wrong detail. |
| Polish | Cosmetic. No effect on any outcome. |

- **Judge by consequence, not by how visible the defect is or how easy the fix
  is.** Effort goes in the worklist, not in the severity.
- **Likelihood times impact is a method, not a level.** Where a skill reaches a
  rating that way (threat modelling, diligence), state the likelihood with a
  number or range (section 3), and give the impact if it occurs as the severity.
  A low likelihood never quietly lowers a Blocking impact: the owner accepts the
  risk or not (section 6).
- **Urgency is a flag, not a fifth level.** Add "Urgent" where waiting causes
  harm: an exposed credential, a live payment error, an active exploit.
- **A technical score is not a severity.** A CVSS score or a performance band
  ("poor" LCP) is cited as evidence, with its own name ("CVSS-B 9.1"). The
  severity is still the consequence.
- **Use the words, not numbers.** P-numbers and SEV-numbers run in opposite
  directions from one scale to the next, and P1 means a different level in
  three skills here.

### Mapping from the scales skills use

Skills keep their own scales (section 1). A deliverable that combines findings
from more than one scale uses this table and carries it, or a link to it. Map a
level by what it means, not by where it sits: P1 is the second level in one
skill and the first in another. The table has not yet been tried against real
findings.

| Source | Blocking | Major | Minor | Polish | Not a defect |
|---|---|---|---|---|---|
| `audit-metadata` | P0 | P1 | P2 when a required element is missing | P3 | P2 "missing opportunity": a decision |
| `audit-docs-drift` | P0 where a reader would act wrongly with no way to notice | P0 otherwise, P1 | P2 | P3 | "Decisions, not defects" |
| `review-shopify-storefront` | P1 or an invariant tagged critical, where money is wrong | P1 otherwise; invariant tagged high | P2; invariant tagged medium | P3 | "Decisions" |
| `review-product-ux` | Critical | High | Medium | Low | "What works" |
| `threat-model`, `tech-due-diligence` | Impact level, judged by the table above, with likelihood stated beside it | | | | Accepted risks: a state, section 6 |

The `review-product-ux` confidence label maps as section 3 says. Its evidence
labels map onto bases: browser-observed, source-confirmed and
screenshot-observed are observed; code-inferred is inferred; "potential" is
unverified.

## 6. State: where a finding stands

| State | Meaning | Required |
|---|---|---|
| Open | Not yet addressed | |
| Fixed | Changed in source, not yet released or not yet checked | Where the fix is |
| Verified | Fixed, and the fix was checked where the reader meets it | How it was checked, and when |
| Accepted | The owner keeps the risk | Who accepted, why, when, and a date to look again |
| Not a defect | On inspection, nothing is wrong | Why: a false positive, out of scope, not applicable, or a duplicate of another ID |
| Retracted | The finding was wrong | What was actually true. It stays in the deliverable |

- Any closed state can reopen. Say why.
- State a finding as of a date and a baseline: "Open as of 12 Dec against main @
  69a052e". A finding is true of the baseline it was checked against.
- Never delete a retracted finding. Show it struck through or in a corrections
  section, with what was true.

`website-audit-package`'s three labels map directly: "Live" and "Open" are both
open, and "Fixed in source, awaiting publish" is fixed.

## 7. The finding record

| Field | Holds | Tier |
|---|---|---|
| ID | Stable within the deliverable, never reused | Working |
| Title | A claim, as a sentence: "Checkout drops the discount code on refresh" | All |
| Kind | Defect, decision or observation (section 4) | All |
| Severity | Defects only (section 5), plus "Urgent" where it applies | Working |
| Condition | What is the case, with an evidence pointer a reader can follow: a path and line, a URL and capture time, a screenshot, a document reference | All |
| Criterion | What it should be, and where that expectation comes from | Working |
| Effect | Why it matters, and to whom | Working |
| Basis and certainty | Sections 2 and 3, where not observed and established | All |
| Cause | Why it happened, where known | Deliverable |
| Recommendation | The fix, and the owner where known | Working |
| Verify | How someone will tell it is fixed | Working |
| Wrong if | What would show the finding is wrong | Deliverable |
| State | Section 6, with its date and baseline | Working |

At the sketch tier a finding is a sentence that carries its basis where it is
not observed. A template is in
[`templates/deliverables/finding.md`](../templates/deliverables/finding.md).

## 8. Hard failures

Any one of these means the work is not ready.

- A claim stated as established with no evidence a reader can find.
- A claim stated on a stronger basis than it has: a report or a document stated
  as observed, an inference stated as fact, another agent's claim passed on as
  checked.
- "Alleged" with no one named, or used for the author's own doubt.
- A severity on a decision or an observation.
- A severity word used with another scale's meaning, or two scales in one
  deliverable with no mapping.
- A finding closed as accepted or not a defect with no reason, or a retraction
  removed.
- At the working tier or above, a defect with no condition, criterion, effect or
  evidence pointer.
- A likelihood given only as a word.

## 9. Working order

1. Record what you saw as you see it, with the evidence pointer and the basis.
2. Decide the kind (section 4) before the severity.
3. Rate defects by consequence (section 5). Flag urgency separately.
4. Write the title as a claim, then the rest of the record (section 7).
5. Before handing over, read every claim in the summary against its finding:
   the basis and certainty must not have grown on the way up.
6. Check the hard failures. State what was not checked.

## 10. What is measured and what is not

- **Sourced:**
  - The separation of basis from certainty follows intelligence analytic
    standards (ICD 203) and the Admiralty code, which rate source and
    information separately.
  - "A record of a statement is not proof of it" is the hearsay rule (US Federal
    Rule of Evidence 801).
  - Naming who alleges follows AP and Reuters practice.
  - The finding record follows the IIA Global Internal Audit Standards (2024)
    and GAO's findings elements: criteria, condition, cause, effect.
  - Recorded reasons for accepted risk and for closure without a fix follow IIA
    Standard 11.5, VEX justifications and code-scanning dismissal reasons.
  - Numbers beside likelihood words follow reader studies of the ICD 203 terms
    (Wintle et al., 2019).
  - Four consequence levels follow Nielsen's severity ratings.
- **House choices, not yet tried on real work:**
  - the three certainty words;
  - dropping a separate confidence label;
  - the four severity names;
  - "Urgent" as a flag;
  - the mapping table.

  The research found no study comparing named with numbered severity levels.
  The case for names rests on the collisions in section 5.
- **Not built:** automated checks, and the migration of each skill onto these
  words. Skills keep their scales until each is changed on its own.
