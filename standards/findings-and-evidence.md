# Findings and evidence standard

**Version 1.4.**

How an agent records a finding and says how it knows. A claim carries two
fields: its **basis**, what it rests on, and its **certainty**, how settled it
is. A finding adds three more: its **kind**, its **severity** and its
**state**. Each field has its own short list of words, and no word belongs to
two fields.

It applies wherever a claim or a finding is written down: an audit, a review, a
diligence write-up, a report, a ticket or a diagram label. The aim is that a
reader of two reports, from two skills or two agents, reads the same words the
same way.

**Task entry:** For an ordinary review, read sections 1–8 and 10. Read section
9 when a skill or method supplies a scale; read section 11 for the standard's
research, calibration and limitations. A sketch still follows all applicable
field mappings and hard failures in the sections above.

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

Sections 7 and 8 depend on the tier, the same three tiers that
[written deliverables](written-deliverables.md#2-tiers) defines:

- **Sketch:** exists only in the conversation.
- **Working:** saved with the work, in a file, a repository, a ticket or an
  internal document. A sketch is at the working tier the moment it is saved.
- **Deliverable:** made for a named audience outside the people doing the work,
  such as a client, counsel, an investor or a publication.

If the tier is unclear and you can ask, ask who will read it. If you cannot,
treat it as working.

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
  sentence. Reading code, a manifest, a lockfile, a configuration file or a
  registry entry directly is observed, for what it says. What it does at run
  time is observed only if it was run, and inferred otherwise.
- **A tool you ran is observation; a tool's output you did not see run is a
  report.** The output of a command you ran, in a run you can point to, is
  observed. A result another agent, a subagent or a tool reported, and that you
  did not check, is "reported", with the reporter named.
- **A report with no named source** is "reported, source not recorded", and is
  unverified.
- **A person's statement of their own decision or policy** establishes the
  decision, once it is written down. It does not establish that anything
  follows it: what was published or done needs its own basis.
- **Observing can mean calling an outside service.** Ask before a call that
  would send anything internal outside: a package name, a private URL, a
  customer identifier.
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
  one. An inference from a sample is probable only when the sample covers every
  kind of case the claim is about (each template, each flow, each channel);
  otherwise it is unverified, and the coverage section names what was not
  sampled.
- **One sentence, one certainty.** Where a sentence carries claims on different
  bases, split it, or print the weakest certainty among them.
- **A likelihood claim** gets the basis of its estimate and a number, or
  "likelihood not estimated". It gets no certainty word.
- **Do not add a high, medium or low confidence label.** Writers move it in step
  with certainty, and the words collide with severity. Where a skill supplies
  one, do not convert it: set the certainty from the basis, as above.

## 4. Kind: defect, decision or observation

Before a finding gets a severity, say what kind it is. Ask in this order:

1. **Does it fail a stated criterion?** A specification, a standard, a contract,
   a promise made to users, the owner's stated goal. A general norm counts when
   it is named precisely ("WCAG 2.2 success criterion 1.4.3", "RFC 9110 section
   15.4"); "good practice" does not. A thing also states criteria about itself:
   documentation says it matches what it describes, a link says it resolves, a
   form says its errors can be corrected, a label says it renders as written.
   The owner's evident intent is a criterion too: an outcome the owner would
   plainly not want fails it, written down or not. Money given away with no
   limit, a retired legal claim still published, an instruction that states a
   rule but not where it lives. Then it is a **defect**, and it gets a severity (section 5).
2. **If not, is the owner asked to choose?** Then it is a **decision**: the
   owner's intent is genuinely open, and either answer could be what they want.
   It gets no severity. State the question, the options with their tradeoffs, a
   recommendation and who decides. Where the finding is a defect if the answer
   is one way (a default that is fine if deliberate and wrong if not), ask the
   owner to confirm the intent, and say what severity it takes if the answer is
   no.
3. **Otherwise it is an observation:** worth knowing, with no action asked. It
   gets no severity.

- A missing opportunity is a decision, not a low-severity defect.
- A choice the owner has confirmed that breaks a criterion is still a defect,
  in state "accepted" (section 6). A confirmed choice that breaks nothing is not
  a finding: say once in the coverage section that it was seen and confirmed, so
  the next reviewer does not raise it again. A confirmation counts only for the
  facts as they were when it was given; if they have changed since, ask again or
  record a decision.
- A risk whose control is built and checked where it runs is not a defect: say
  in coverage that it was checked. A control built but not checked where it runs
  is a defect in state "fixed", rated by the impact if it fails.
- "The owner" is whoever owns the thing reviewed, and nothing else in this
  standard. Whoever takes on a fix is named as such.

## 5. Severity

Severity says how much a defect matters, judged by its consequence for the
people who rely on the thing reviewed. It applies to defects only.

| Severity | Consequence |
|---|---|
| Blocking | The thing cannot do its main job for its main audience, or causes harm that is hard to undo: data lost, a security or privacy exposure, legal or regulatory exposure the owner has said to avoid, money charged or paid wrongly on every transaction of a path (one way of buying or paying, such as one payment method in one currency) or where it cannot be put right, money lost with no upper limit, a page removed from search, instructions that break the system, a deliverable materially wrong. Not ready until fixed. |
| Major | The main job works, but a case that matters gets a wrong result that can be corrected, or needs a workaround people would not find unaided. |
| Minor | The right outcome is still reached, with avoidable friction, a gap or a wrong detail. |
| Polish | Cosmetic. No effect on any outcome. |

At a boundary, ask two questions. Does the main job fail, or is the harm hard
to undo? Then it is Blocking. Do the people relying on it still get the outcome
they were promised? Then it is Minor or Polish. Anything between is Major: a
wrong amount in some cases that a refund puts right, or a promise broken but
recoverable, such as a late delivery.

**Hard to undo.** The harms the Blocking row names count as hard to undo as
listed. For any other harm, it means the owner cannot put it right by ordinary
means once it has happened: data gone with no copy, a secret seen by others,
money paid out that cannot be recovered, a statement others have already relied
on. A duplicate that can be closed, a publication that was early but correct,
and a red CI run that a rerun fixes are not hard to undo.

- **"The thing" is what the scope names:** the product, the page or the flow
  reviewed. **Its main job is what the engagement is about:** for a search
  audit, being found and chosen in search; for a checkout review, buying
  correctly; for documentation, leading its reader to the right action.
- **When an uncertain fact leaves a finding between two levels, take the
  higher,** name the fact and say what would lower it: "Blocking unless a
  backup exists". Wording that seems not to settle the level does not count:
  answer the two boundary questions (section 11).
- **Judge by consequence, not by how visible the defect is or how easy the fix
  is.** Effort goes in the worklist, not in the severity.
- **Rate the condition as it stands.** A worse outcome that needs something else
  to happen first (an attacker, a third party's action, a later change) goes in
  the effect with its likelihood. Where that outcome is the point of the
  finding, treat it as a risk: the impact if it occurs is the severity, with the
  likelihood beside it.
- **A control that fails is rated by what it lets through, and how often.** A
  guard or gate that fails on the ordinary path is rated by the harm it exists
  to stop. One that fails only on an unusual form, which an agent or a person
  rarely writes, is Major at most, unless the harm it lets through is happening
  now. An input an attacker can choose is not an unusual form: rate it as a
  risk, by the impact if it occurs.
- **A person who must act before any harm lowers the level by one.** This holds
  where the thing only suggests, and the person sees what they are about to do
  before doing it: a command a tool prints for the owner to run, a draft the
  owner reviews before publishing. It does not hold where the person acts
  without seeing it, such as a default they never review. Nor does it lower
  instructions or a deliverable the Blocking row names when they are the thing
  reviewed, where acting on them is the point. Where the control rule above
  also applies, apply its cap first, then lower by one.
- **Rate a defect that is not established by its consequence if true,** and
  print its certainty beside the severity: "Major, probable", "Minor,
  unverified".
- **Likelihood times impact is a method, not a level.** Where a skill combines
  the two into one rating (threat modelling), keep its rating; where it keeps
  them apart (diligence), keep both. Either way, state the likelihood with a
  number or a range (section 3), and give the impact if it occurs as the
  severity. A low likelihood never quietly lowers a Blocking impact: the
  owner accepts the risk or not (section 6). The one exception is a control
  that fails only on an unusual form, above.
- **Urgency is a flag, not a fifth level.** Add "Urgent" where harm is
  happening now or will before the next planned fix: an exposed credential, a
  live payment error, an active exploit, a published claim the owner is bound
  not to make.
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
| Recommendation | The fix, and who takes it on, where known | Working |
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

- A mapping applies only after section 4 has made the item a defect. Where a
  mapping and the section 5 boundary questions disagree, the boundary questions
  win; say so in the finding.
- A scale not listed here, a rank order, or a label that says how sure a finding
  is (such as "SUSPECT") is not a severity: judge the severity by section 5, and
  read a sureness label as a certainty, usually unverified. A tool whose level
  depends on a count judges the consequence of what was found, not the count.
- Where a report files a finding under one level and tags it with another, use
  the tag on the finding itself and note the conflict.
- Where a skill groups findings its own way, keep its grouping, put the most
  severe first within each group, and give every defect a severity even where
  the skill files it outside its levels.

Each skill's levels read as follows.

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
  - P1: Major where a reader would act wrongly before noticing; Minor where
    they would still reach the right outcome. The reader is whoever the document
    is written for; for an instruction file, an agent that follows it.
  - P2: Minor.
  - P3: Polish where it changes no outcome; otherwise Minor.
  - Its "Decisions" section holds both owner choices, which are decisions here,
    and checks that could not be run, which belong in coverage.
  - Its record fields map onto the finding record: "claims" is the condition,
    "actual" is the criterion's evidence, "fix" is the recommendation. Its
    BROKEN, MOVED and similar labels are kinds of condition, not states.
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
- **`threat-model`.** No mapping. Keep the likelihood-times-impact rating.
  Where the evidence supports it, give the impact if it occurs as the severity,
  with the likelihood as a number beside it.
- **`tech-due-diligence`.** No mapping: its risk register already gives the
  impact if the risk occurs as the severity, in the four words, so it needs no
  label in brackets. Keep both factors: the likelihood sits beside the severity
  as a number, a range or "likelihood not estimated". Order the register most
  severe first, then by likelihood, highest first, with "likelihood not
  estimated" at the top of its severity. A threat carried in from
  `threat-model` keeps its impact and likelihood apart, and every one whose
  impact is Blocking is carried, whatever its combined score.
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
- **Measured once, on 2026-12-12** (issue #224). Two independent agent raters
  applied sections 2 to 5 and 9 to 20 real past findings and 15 real claims,
  drawn from six scales and kept private:
  - kind agreed on 17 of 20, and severity on 10 of the 11 both called defects
    (kind and severity together: 16 of 20, Cohen's kappa about 0.74);
  - basis agreed on 15 of 15, and certainty on 12 of 15;
  - every disagreement fell on a gap both raters had named. The gaps were
    closed in this version, and two fresh raters then agreed on 6 of the 7
    disputed items. Seven items chosen for disagreement is a small sample, and
    agreement between agents is not agreement between people.
- **Checked against a person, on 2026-12-14.** The person who directed the
  original work rated 10 of those findings blind, by judgment and without these rules. The agents' version 1.0
  answers matched on 2 and came close on 2. Of the 6 that differed, 5 had the
  agents lower or calling a decision what that person treats as a defect; the
  sixth had the agents rate a generic regulatory worry higher than that
  person, who would first confirm whether the behaviour was intended. Agreement
  between agents had risen while agreement with that person fell. That is why
  version 1.1 counts the owner's evident intent as a criterion, defines the
  main job by the engagement, names legal exposure and unlimited loss as
  Blocking, and takes the higher level when torn. Two fresh agent raters then
  matched that person on 6 and 5 of the 10, and each other on 8. That re-test
  is in-sample: 1.1 was written after seeing that person's answers on the same
  items. The next ratings by a person, on findings 1.1 has not seen, are the real
  test. Still apart from that person: duplicate page titles in a search audit
  (agents Major, person Blocking) and a third-party label fault that needs the
  client's approval to fix (agents Minor, person a decision, then Major).
- **Checked against a person, out of sample, on 2026-12-24** (#224). The owner
  rated 10 new findings from this repository's tracker blind. One fresh agent
  rated them under version 1.3, with only the findings and this standard. Kind
  agreed on 10 of 10, and severity on 2. In all 8 that differed, the agent was
  one level higher: Blocking where the owner said Major, seven times, and Major
  where the owner said Minor, once. The agent said the wording left six of them
  open, and took the higher level each time. It also read "hard to undo" to
  cover a safety control that fails, a premature but correct publication and a
  duplicate issue. Version 1.4 keeps taking the higher level for an uncertain
  fact only, defines hard to undo for harms the Blocking row does not name,
  rates a failed control by what it lets through and how often (an input an
  attacker chooses excepted), and lowers by one where a person must act before
  any harm (not for instructions or deliverables the row names when they are
  the thing reviewed). It was written after seeing these answers, so these ten
  are in sample now. A new set is the next test.
- **House choices, tried only as above:**
  - the three certainty words and the table that derives them from the basis;
  - dropping a separate confidence label;
  - the four severity names and the boundary questions;
  - "Urgent" as a flag;
  - the rules in section 9, checked against each skill's own definitions and
    on the findings above, but not yet against a scale's full range: no real
    report used the report engine's "critical" or "info" levels.

  The research found no study comparing named with numbered severity levels.
  The case for names rests on the collisions in section 5.
- **Not built:** automated checks, and the migration of each skill onto these
  words. Skills keep their scales until each is changed on its own.
