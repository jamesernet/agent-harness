# Findings and evidence standard

**STATUS: proposed.** Version 1.0.

How an agent records a finding and says how it knows. A claim carries two
fields: its **basis**, what it rests on, and its **certainty**, how settled it
is. A finding adds three more: its **kind**, its **severity** and its
**state**. Each field has its own short list of words, and no word belongs to
two fields.

It applies wherever a claim or a finding is written down: an audit, a review, a
diligence write-up, a report, a ticket or a diagram label. The aim is that a
reader of two reports, from two skills or two agents, reads the same words the
same way.

[Written deliverables](written-deliverables.md) says how the document around the
findings is made. The [visualization standard](visualization.md) uses the same
words in diagram labels.

## 1. Scope and what wins

When sources disagree, the order is:

1. An explicit requirement from the person asking.
2. A clause the organization or client marks as binding.
3. A format, scale or label set that a skill or a formal method prescribes. A
   skill that rates findings P0 to P3, or a method such as the Common
   Vulnerability Scoring System (CVSS), keeps its own scale. Section 9 says how
   to read it alongside this one.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. This standard.
7. A tool's defaults.

After reading this standard, read `docs/standards/findings-and-evidence.md` at
the root of the project, if it exists, and the file it inherits from.
[Project and org differences](README.md#project-and-org-differences) says what
such a file holds.

Never overridden, at any level: factual accuracy, saying what was not verified,
never giving a claim a basis or certainty it does not have, and keeping secrets
and sensitive values out.

## 2. Basis: what a claim rests on

Every claim rests on one of five bases.

| Basis | Meaning | How to write it |
|---|---|---|
| Observed | The author saw, measured or reproduced it, and can say how | "Observed in the browser on 2026-12-12", "Reproduced with the request below", "Measured at the 390 px viewport" |
| Documented | A document records it | "Per the signed agreement", "The runbook says" |
| Reported | A person or a third party said it | "Reported by the support lead", "Recalled by a participant", "Alleged by the counterparty" |
| Inferred | Reasoned from other evidence | "Inferred from the build config", "Inferred: the two accounts share a controller, because…" |
| Assumed | Taken as given so the work can go on | "Assumed: the staging data matches production. If not, finding 4 falls away" |

Name the basis wherever it is not "observed", and wherever a reader could assume
a stronger one.

- **Classify one claim at a time.** A finding's title is one claim and gets one
  basis. A cause or an effect that rests on something else says so in its own
  sentence: an observed error with an inferred cause and a reported cost carries
  three bases.
- **A document that records a statement shows the statement was made, not that
  it is true.** An invoice shows that an invoice was issued.
- **A documented procedure shows what was intended.** Call it "as designed"
  until something shows it was followed.
- **A firsthand recollection is not an allegation.** Write "recalled by". Use
  "alleged" only for an accusation, and always name who makes it: "alleged by
  the counterparty", never a bare "alleged". Never use "alleged" for your own
  doubt; that is "unverified".
- **How it was observed is detail, not a basis.** Browser-observed,
  code-inspected and screenshot-only are all "observed"; the method goes in the
  sentence. Reading the code shows what the code says. What it does at run time
  is observed only if it was run, and inferred otherwise.
- **A claim another agent, a subagent or a tool reported,** and that you did not
  check, is "reported", with the reporter named.
- **State an assumption the argument depends on,** with what changes if it is
  wrong.

## 3. Certainty: how settled it is

Three words, and no others:

| Certainty | When to use it | In prose |
|---|---|---|
| Established | The basis meets the test below, and nothing credible contradicts it | No qualifier needed |
| Probable | Evidence points one way, and nothing contrary was found | "Probably", with what it is inferred from |
| Unverified | Nothing yet establishes it | "Unverified", with what would settle it |

Certainty follows from the basis:

| Basis | Certainty |
|---|---|
| Observed | Established |
| Documented | Established for what the document says. For the fact it describes, established only where the document is the primary record of that fact (a log for the event it logs, a signed agreement for its own terms); otherwise probable at most |
| Reported | Unverified, unless a second, independent source or a primary record agrees; then established |
| Inferred | Probable, or unverified where any evidence points the other way |
| Assumed | Unverified, always |

Credible contrary evidence lowers any of these. Say what it is.

- **Never upgrade in retelling.** A claim keeps its basis and certainty when it
  is summarized, quoted into an executive summary or passed between agents.
- **A claim about a design or a proposal is not a claim about what happened.**
  "Intended", "as designed" and "proposed" say what a claim is about, not how
  sure it is. "The control is designed to hold the payment" can be established;
  "the control held the payment" needs its own basis.
- **Likelihood is not certainty.** Certainty is for what is or was. For a chance
  that something will happen, give a number or a range ("about 1 in 10", "60 to
  80 percent"). If a word is used, print the number beside it. Readers spread a
  bare "likely" or "few" across most of the scale. Where there is no basis for a
  number, write "likelihood not estimated".
- **"All" and "every" need evidence for all.** A test of one case establishes
  that case. Saying it holds for every case is an inference, and is written as
  one.
- **Do not add a high, medium or low confidence label.** Writers move it in step
  with certainty, and the words collide with severity. Where a skill supplies
  one, do not convert it: set the certainty from the basis, as above.

## 4. Kind: defect, decision or observation

Before a finding gets a severity, say what kind it is. Ask in this order:

1. **Does it fail a stated criterion?** A specification, a standard, a contract,
   a promise made to users, the owner's stated goal. A general norm counts when
   it is named precisely ("WCAG 2.2 success criterion 1.4.3", "RFC 9110 section
   15.4"); "good practice" does not. Then it is a **defect**, and it gets a
   severity (section 5).
2. **If not, is the owner asked to choose,** where either choice can be right?
   Then it is a **decision**. It gets no severity. State the question, the
   options with their tradeoffs, a recommendation and who decides.
3. **Otherwise it is an observation:** worth knowing, with no action asked. It
   gets no severity.

- A missing opportunity is a decision, not a low-severity defect.
- A choice the owner has confirmed that breaks a criterion is still a defect,
  in state "accepted" (section 6). A confirmed choice that breaks nothing is not
  a finding: say once in the coverage section that it was seen and confirmed, so
  the next reviewer does not raise it again.
- "The owner" is whoever owns the thing reviewed.

## 5. Severity

Severity says how much a defect matters, judged by its consequence for the
people who rely on the thing reviewed. It applies to defects only.

| Severity | Consequence |
|---|---|
| Blocking | The thing cannot do its main job for its main audience, or causes harm that is hard to undo: data lost, a security or privacy exposure, money charged or paid wrongly on every transaction of a path (one way of buying or paying, such as one payment method in one currency) or where it cannot be put right, a page removed from search, instructions that break the system, a deliverable materially wrong. Not ready until fixed. |
| Major | The main job works, but a case that matters gets a wrong result that can be corrected, or needs a workaround people would not find unaided. |
| Minor | The right outcome is still reached, with avoidable friction, a gap or a wrong detail. |
| Polish | Cosmetic. No effect on any outcome. |

At a boundary, ask two questions. Does the main job fail, or is the harm hard
to undo? Then it is Blocking. Do the people relying on it still get the outcome
they were promised? Then it is Minor or Polish. Anything between is Major: a
wrong amount in some cases that a refund puts right, or a promise broken but
recoverable, such as a late delivery.

- **Judge by consequence, not by how visible the defect is or how easy the fix
  is.** Effort goes in the worklist, not in the severity.
- **Rate a defect that is not established by its consequence if true,** and
  print its certainty beside the severity: "Major, probable", "Minor,
  unverified".
- **Likelihood times impact is a method, not a level.** Where a skill reaches a
  rating that way (threat modelling, diligence), keep its rating and state the
  likelihood with a number or a range (section 3). Give the impact if it occurs
  as the severity. A low likelihood never quietly lowers a Blocking impact: the
  owner accepts the risk or not (section 6).
- **Urgency is a flag, not a fifth level.** Add "Urgent" where waiting causes
  harm: an exposed credential, a live payment error, an active exploit.
- **A technical score is not a severity.** A CVSS score or a performance band
  (a "poor" Largest Contentful Paint) is evidence, cited by its own name: "CVSS-B
  9.1". The severity is still the consequence.
- **Print the four words, not numbers.** P-numbers and SEV-numbers run in
  opposite directions from one scale to the next: P1 is the second level in
  `audit-metadata` and the first in `review-shopify-storefront`. Where a skill's
  own label is kept, put it in brackets: "Major (P1)".

## 6. State: where a finding stands

| State | Meaning | Required |
|---|---|---|
| Open | Not yet addressed | Nothing more |
| Fixed | Changed in source, not yet released or not yet checked | Where the fix is |
| Verified | Fixed, and the fix was checked where the reader meets it | How it was checked, and when |
| Accepted | The owner keeps the risk | Who accepted, why, when, and a date to look again |
| Not a defect | The condition is real, but it breaks no criterion, or it is out of scope | Which, and why |
| Retracted | The condition was not true: the finding was wrong, including a false positive | What was actually true |

- Verified, accepted, not a defect and retracted are **closed**. Open and fixed
  are not. A closed finding can reopen; say why.
- A retracted finding keeps its ID and stays in the deliverable, in the
  corrections section, with what was true. Never delete it.
- A duplicate is not a state. Merge it into the first ID and say so in the
  corrections section.
- A decision is "open" or "decided", with who decided, which option and when.
  An observation has no state.
- A finding is true of the baseline it was checked against. The as-of date and
  baseline come from the document's provenance block. Write them on a finding
  only where they differ: "Open as of 2026-12-12 against main @ 69a052e".

## 7. The finding record

At the sketch tier a finding is one sentence that carries its basis where it is
not observed. From the working tier up, it is a record:

| Field | Holds | From tier |
|---|---|---|
| ID | Unique in the deliverable and never reused. Defects, decisions and observations share one series | Working |
| Title | One claim, as a sentence: "Checkout drops the discount code on refresh" | Working |
| Kind | Defect, decision or observation (section 4) | Working |
| Severity | Defects only (section 5), plus "Urgent" where it applies | Working |
| Condition | What is the case, with an evidence pointer a reader can follow: a path and line, a URL and capture time, a screenshot, a document reference | Working |
| Criterion | What it should be, and where that expectation comes from | Working |
| Effect | Why it matters, and to whom | Working |
| Basis and certainty | For the title's claim (sections 2 and 3). Write both on every record | Working |
| Recommendation | The fix, and the owner where known | Working |
| Verify | How someone will tell it is fixed | Working |
| State | Section 6 | Working |
| Cause | Why it happened, where known. "Not established" is an answer | Deliverable |
| Wrong if | What would show the finding is wrong | Deliverable |

A decision replaces criterion, effect, recommendation and verify with its
question, options, recommendation and who decides. Its title is the
recommendation, written as a claim: "Keep the EUR free-shipping threshold until
January, then raise it". The question goes in the body. Its basis and
certainty describe the facts in its condition. An observation needs its
title, condition, and basis and certainty.

An invented example:

> **F2. Checkout drops the discount code when the payment page is refreshed.**
> Kind: defect · Severity: Major · State: open
>
> **Condition.** Applying `WINTER10` and refreshing the payment step removes the
> code; the total returns to GBP 48.00 (`checkout/payment.ts:212` reloads the
> cart without the code). **Criterion.** The order summary promises "your
> discount stays applied until you pay". **Effect.** A customer who refreshes
> pays GBP 4.80 more than promised, and only notices on the receipt.
> **Basis:** observed, reproduced three times in the browser. **Certainty:**
> established. **Recommendation.** Keep the applied code in the session, not in
> the page. **Verify.** Apply the code, refresh, and check the total.

A template is in [`templates/deliverables/finding.md`](../templates/deliverables/finding.md).

## 8. Hard failures

Any one of these means the work is not ready.

- A claim stated as established with no evidence a reader can find.
- A claim given a basis or certainty it does not have: a report or a document
  stated as observed, an inference stated as fact, another agent's claim passed
  on as checked, a skill's confidence label turned into a certainty.
- "Alleged" with no one named, or used for the author's own doubt.
- A severity on a decision or an observation.
- A severity word used with another scale's meaning, or two scales in one
  deliverable with no mapping (section 9).
- A finding closed as accepted or not a defect with no reason, or a retraction
  removed.
- At the working tier or above, a defect with no condition, criterion, effect or
  evidence pointer.
- A likelihood given only as a word.

## 9. Reading the scales skills use

Skills keep their own scales (section 1). Where a deliverable gives one of these
skills' findings the four severity words, it applies the rules below and prints
the skill's own label in brackets. Some levels carry over directly. Others have
to be judged again by consequence, because the skill's level mixes in something
else. Skip this section if none of these skills was used.

- **`audit-metadata`.**
  - P0, "blocks indexing or retrieval outright": Blocking.
  - P1, "present but wrong": Major, or Blocking where it misstates a price or
    removes a page from search.
  - P2: judge again. A missing opportunity is a decision. A broken or wrong
    element is Minor or Major by its consequence.
  - P3: Polish only where it changes no outcome; otherwise Minor.
- **`audit-docs-drift`.** Its levels mix in whether a reader would notice the
  error, so judge each by consequence.
  - P0, "following this today does the wrong thing": Blocking where the wrong
    action breaks something or cannot be undone; otherwise Major.
  - P1: Major or Minor.
  - P2: Minor.
  - P3: Polish.
  - Its "Decisions" section holds both owner choices, which are decisions here,
    and checks that could not be run, which belong in coverage.
- **`review-shopify-storefront`.**
  - P1, "wrong": Blocking where money is charged, promised or paid wrongly on
    every order of a path, or where it cannot be put right; otherwise Major.
  - P2, "missing": Minor, or a decision where the owner has to choose.
  - P3: Polish.
  - Its invariants carry their own tags. Judge the invariant's consequence:
    money outside an agreed limit is Blocking whatever the tag. Where the
    P-level and the invariant disagree, take the higher consequence and say so.
- **`review-product-ux`.**
  - Critical: Blocking where the blocked task is the product's main job;
    otherwise Major.
  - High: Major.
  - Medium: Minor.
  - Low: Minor where any task is affected, Polish where none is.
  - Its evidence labels are bases: browser-observed, source-confirmed and
    screenshot-observed are observed; code-inferred is inferred; "potential" is
    unverified. Its confidence label is not converted (section 3).
- **`threat-model` and `tech-due-diligence`.** No mapping. Keep the
  likelihood-times-impact rating. Where the evidence supports it, give the
  impact if it occurs as the severity, with the likelihood as a number beside
  it.
- **`website-audit-package` states.**
  - "Open" is open.
  - "Fixed in source, awaiting publish" is fixed.
  - "Live" says the defect is still on the published site: open, unless a fix
    exists in source, then fixed. Keep "live as of" and the capture time in the
    condition.

## 10. Working order

1. Record what you see as you see it, with the evidence pointer and the basis.
2. Decide the kind (section 4) before the severity.
3. Before handing over, read every claim in the summary against its finding:
   the basis and certainty must not have grown on the way up.

## 11. What is measured and what is not

- **Sourced:**
  - Separating basis from certainty follows intelligence analytic standards
    (Intelligence Community Directive 203) and the Admiralty code, which rate a
    source and its information separately. Studies of the Admiralty code find
    that analysts move the two grades together, which is why certainty here
    follows from the basis rather than standing as a second judgment.
  - "A record of a statement is not proof of it" is the hearsay rule (US Federal
    Rule of Evidence 801).
  - Naming who alleges follows AP and Reuters practice.
  - The finding record follows the Institute of Internal Auditors' Global
    Internal Audit Standards (2024) and the US Government Accountability
    Office's findings elements: criteria, condition, cause, effect.
  - Recorded reasons for accepted risk and for closure without a fix follow the
    same standards (11.5), vulnerability exploitability exchange (VEX)
    justifications and code-scanning dismissal reasons.
  - Numbers beside likelihood words follow reader studies of the directive's
    terms (Wintle and others, 2019).
  - Four consequence levels follow Nielsen's severity ratings.
- **House choices, not yet tried on real work:**
  - the three certainty words and the table that derives them from the basis;
  - dropping a separate confidence label;
  - the four severity names and the boundary questions;
  - "Urgent" as a flag;
  - the rules in section 9, which were checked against each skill's own
    definitions but not against real findings.

  The research found no study comparing named with numbered severity levels.
  The case for names rests on the collisions in section 5.
- **Not built:** automated checks, and the migration of each skill onto these
  words. Skills keep their scales until each is changed on its own.
