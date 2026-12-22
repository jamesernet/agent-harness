# Written deliverables standard

**STATUS: proposed.** Version 1.2.

How an agent makes a document someone else will read: an audit or review report,
a diligence write-up, a decision memo or proposal, an internal review note. The
aim is a document that is accurate first, quick to act on second and polished
third, and that comes out the same shape whichever agent wrote it.

To start: settle the tier (section 2), copy the template in
[`templates/deliverables/`](../templates/deliverables/), and follow the working
order in section 12.

**Task entry:** For an ordinary review note, read sections 1–5, 7, 9–11. Read
section 6 when choosing the document structure, section 8 when exporting, and
sections 12–13 for the working order and evidence behind the standard. A
working or deliverable review still follows the applicable tier obligations
and hard failures in the sections above.

Findings inside the document follow [findings and evidence](findings-and-evidence.md).
Visuals inside it follow the [visualization standard](visualization.md). Briefs
and handoffs are not covered: they live on the tracker, as the handoff rules say.
"The owner" means what it means there: whoever owns the thing the document is
about.

## 1. Scope and what wins

When sources disagree, the order is:

1. An explicit requirement from the person asking.
2. A clause the organization or client marks as binding.
3. A structure or format a skill or a formal method prescribes. A skill with its
   own report template or folder shape, such as `website-audit-package`, keeps
   all of it; this standard governs what the template leaves open. The rules in
   section 3 still hold inside the skill's format: where a skill fixes a heading,
   keep its word and add the claim after it ("Verdict: the install line points
   at a private package").
4. The project's stated differences.
5. The organization's or client's stated differences.
6. This standard.
7. A tool's defaults.

After reading this standard, read `docs/standards/written-deliverables.md` at
the root of the project, if it exists, and the file it inherits from.
[Project and org differences](README.md#project-and-org-differences) says what
such a file holds.

Never overridden, at any level: factual accuracy, saying what was not verified,
never giving a claim a basis or certainty it does not have, and keeping secrets
and sensitive values out.

## 2. Tiers

Effort follows the furthest audience the document is expected to reach.

| Tier | What it is | What it owes |
|---|---|---|
| Sketch | Exists only in the conversation | Section 3 |
| Working | Saved with the work: a file, a repository, a ticket or an internal document | The same, plus a provenance block (section 4), the working sections (section 6), and no hard failure (section 10) |
| Deliverable | Made for a named audience outside the people doing the work: a client, counsel, an investor, a publication | Every section, including an independent check (section 11) |

- The moment a sketch is saved to a file, a ticket or a document, it is at the
  working tier.
- If the tier is unclear and you can ask, ask who will read it. If you cannot
  ask, treat it as working.

## 3. Rules that hold at every tier

1. **Answer first.** The verdict, the answer or the recommendation comes before
   the reasoning, in the first screen. A reader who stops there must still have
   the point.
2. **Say what was checked and what was not.** An unchecked area is stated as
   such, never left for the reader to assume.
3. **Say how each claim is known** where it is not observed, in the words of
   [findings and evidence](findings-and-evidence.md), sections 2 and 3. A
   summary never states a claim more strongly than the body does.
4. **Every number traces to a source,** and a figure in the summary matches the
   same figure in the body.
5. **Where a decision is asked for,** give the options with their tradeoffs,
   then one recommendation, then the assumptions it rests on.
6. **Write plainly.**
   - Active voice.
   - Sentence case for headings.
   - Expand an abbreviation the first time it is used, unless the reader uses it
     every day (PDF, URL).
   - Introduce every list with a line saying what it is.
   - Look again at any sentence over about 25 words.
   - No capitalized MUST or SHALL. Those mark a specification, and a report is
     not one.
   - No hype, no filler, no decoration.
7. **Headings that carry a conclusion read as a claim:** "Checkout loses the
   discount on refresh", not "Checkout".
8. **No placeholders in anything handed over.** No `[...]`, "TBD" or "TODO",
   and no template instructions left in.
9. **Keep sensitive values out.** No secrets. Truncate account numbers and
   other identifiers. In an example, or in anything that will be published, do
   not name real people, clients or counterparties unless the person asking has
   said they may be named.
10. **Never report a check that was not run.** This includes a check that a
    subagent or a tool said it ran and that you did not see the output of.

## 4. Provenance block

At the working tier and above, the document opens with a provenance block
directly under the title. It answers: what is this, how current is it, what was
it checked against, who made it, and can it be relied on yet.

| Field | Holds | Tier |
|---|---|---|
| Status | Section 5, with the draft number or revision letter | Working |
| As of | The date the content is true of, in ISO 8601. Add a time and an IANA time zone name when a capture time matters | Working |
| Baseline | What it was checked against: a commit, a site and capture time, a document set, a build or engine version | Working |
| Scope | One line on what was covered. The detail goes in the coverage section | Working |
| Author | The person, or the agent and model, that wrote it | Working |
| Checked by | Who ran the checklist in section 11, or "not yet" | Deliverable |
| Approved by | Who approved it, and which revision | Deliverable, and any tier whose status is approved |
| Supersedes | The revision this one replaces | Where there is one |
| Changed during the work | Anything the work itself changed, so a reader does not mistake it for the starting state | Where there is any |

Written form, one line or a short list:

```markdown
**Status:** for review, draft 2 · **As of:** 2026-12-12 ·
**Baseline:** main @ 69a052e, live site captured 2026-12-12 14:05 America/Los_Angeles ·
**Scope:** checkout and account pages · **Author:** Claude Code (claude-opus-5-5) for the owner ·
**Checked by:** not yet · **Approved by:** not yet
```

Where a skill prescribes its own header line, the provenance block takes its
place: keep the skill's fields and add the ones it lacks.

Where the document has YAML frontmatter, or a generator produces it from data,
use the same fields as keys: `status`, `revision`, `as_of`, `baseline`, `scope`,
`author`, `checked_by`, `approved_by`, `supersedes`, `changed`.
Knowledge-library files keep the frontmatter that `repo-knowledge` defines.

## 5. Status and revisions

A document's status is one of:

| Status | Meaning |
|---|---|
| Draft | Being written. Not to be relied on |
| For review | Complete in the author's view, waiting for the check or for approval |
| Approved | Approved by the person named in "Approved by", at the revision named |
| Superseded | Replaced. Name the revision or document that replaces it |
| Withdrawn | No longer to be relied on, and nothing replaces it. Say why |

- **Do not use "final".** Every final document gets a revision.
- **Drafts are numbered; approved releases are lettered.** Each time a changed
  document goes out before its first approval, it is the next draft: "draft 1",
  "draft 2". The first approved release is revision A, and each later approved
  release takes the next letter, skipping I, O, Q, S, X and Z, which read as
  digits. Work towards the next release is a draft of that letter: "revision
  B, draft 1". Changes among the authors before anything goes out stay in the
  same draft.
- **At the deliverable tier the path is:** draft, then for review once someone
  other than the author has run the checklist, then approved. The approver is
  whoever owns the engagement, unless the project's differences name someone
  else; ask if it is unclear. Send the reader the approved revision.
- A finding's state, a knowledge-library concept, an architecture decision and a
  deliverable standard each have their own status words, owned elsewhere. Do not
  mix them with these.

## 6. Structure

A document has the sections its tier requires, in this order. Leave out a
section that would be empty, except coverage. Coverage is never left out.

| Section | Holds | Tier |
|---|---|---|
| Answer | The verdict, answer or recommendation, in a few sentences, headed by the claim itself. At the deliverable tier it is the executive summary: it stands alone for a reader who reads nothing else | All |
| Question and scope | What was asked, and what was in and out of scope | Working |
| Coverage and limits | What was checked, how and against what; what was not checked and why; who ran the checklist; anything handed over "not rendered" | Working |
| Findings | Defects, most severe first, then observations. One record each ([findings and evidence](findings-and-evidence.md), section 7) | Working |
| Decisions for the owner | Each with its options, tradeoffs, a recommendation and who decides. Same ID series as the findings | Working |
| Worklist | The fixes in the order to do them, with who takes each on, where known | Working |
| Corrections | What changed since an earlier revision, including retracted findings | Working, when there are any |
| Method | How the work was done, enough for someone else to repeat it | Deliverable |
| Verification | How the reader can check each fix landed | Deliverable |
| What works | What was checked and found sound, so it is not re-examined | Deliverable |
| Owner's response | The owner's view and any action already taken, where the format is an audit | Deliverable, when given |
| Appendix | Evidence index, abbreviations, raw data | Deliverable, when needed |

A decision memo or proposal uses the same frame with different middle sections:
answer, question, coverage, the options with their tradeoffs, the
recommendation, the assumptions and risks, and what would change the
recommendation.

Templates:
[`report.md`](../templates/deliverables/report.md),
[`decision-memo.md`](../templates/deliverables/decision-memo.md) and
[`finding.md`](../templates/deliverables/finding.md). Worked examples on
invented data are in [`examples/`](../templates/deliverables/examples/).

## 7. File names

- **Lowercase and hyphenated.** A dated deliverable starts with the ISO date it
  first went out: `2026-12-12-checkout-audit.md`. Later revisions keep the name.
  A document kept current over time, such as a runbook, has no date in its name.
- **Inside version control, the name carries no revision.** The provenance
  block carries it, and history keeps the earlier ones.
- **An export that leaves version control carries its date and its draft or
  revision:** `2026-12-12-checkout-audit-d2.pdf` for draft 2,
  `2026-12-12-checkout-audit-rA.pdf` for revision A. It will be forwarded, renamed and
  attached, and the name is all that travels with it. Keep each delivered
  export; do not overwrite it.
- **Never** "final", "new", "latest" or "v2-final" in a name.
- A skill that fixes a folder shape or a naming scheme keeps it (section 1).
- Approved brand assets, such as logos, decks and templates, are not documents
  in this sense. They follow the naming and release tags in
  [materials flow](../rules/materials-flow.md) (`-v<NN>` files, tagged
  releases). A document built from them still follows this section.

## 8. Export and inspection

- **Markdown is the source.** HTML and PDF are exports of it. Keep the source
  with every export.
- **Look at the rendered export, not the source,** at the size it will be read.
  Check headings, tables, links, page breaks and every embedded visual.
- **A PDF keeps its text layer:** the text can be selected and searched. Where
  accessibility is promised, export tagged PDF and validate it, for example with
  veraPDF, and say which check was run.
- **Where you cannot render it yourself,** say so in the coverage section, mark
  it "not rendered" and say who needs to look. Never report it as checked.

## 9. Dates, numbers and money

These are a floor. A project may fix a house style on top (section 1).

**Dates and times**

- ISO 8601 (`2026-12-12`) in provenance, file names, tables and anything a
  machine reads.
- In running prose, the day, the month in three letters and the year: "12 Dec
  2026", with no comma and no ordinal. It reads the same in every English-
  speaking country. Never an all-numeric date other than ISO, because 03/04
  reads two ways.
- A time carries its zone: an IANA name such as `America/Los_Angeles`, or UTC.
  Never a bare abbreviation such as PST, which is ambiguous and often wrong half
  the year. Within one paragraph or one table column, naming the zone once is
  enough; a time in another zone names its own. Machine timestamps follow RFC
  3339: `2026-12-12T22:05:00Z`.
- Replace relative words, such as "yesterday" or "last quarter", with the date
  or period they mean.

**Numbers and units**

- Numerals for numbers in findings and tables.
- One digit-grouping style per document. A leading zero before a decimal point
  (0.5, not .5).
- A quantity carries its unit: 120 ms, 4.5 MB.
- Say how figures were rounded where it could matter, and round once, at the
  end.
- A change between two percentages is in percentage points: "from 40% to 45%
  is 5 percentage points".

**Money**

- Every amount has a currency. In a document with one currency, state it once
  in the scope or a table heading. With more than one, put the ISO 4217 code on
  each amount: `USD 12,500.00`. Do not mix major and minor units in one table.

**Missing values**

- Zero is written as 0. Never leave a cell blank.
- Not measured, not applicable and withheld are three different things. Write
  the words, or use symbols defined in a key under the table. Never a bare "NA".

## 10. Hard failures

Breaking any rule in section 3 is a hard failure, except rule 6: plain language
is judged in the checklist (section 11). So is any of these:

- Decisions for the owner mixed into the list of defects.
- A correction made silently: a changed finding or figure with no note in the
  corrections section of a revision.
- Any hard failure of [findings and evidence](findings-and-evidence.md),
  section 8.
- At the working tier or above, a missing provenance block, or one without
  status, as-of date or baseline.
- A status of approved with no one named as approver.
- An ambiguous date, a time with no zone, or an amount with no currency.
- An export reported as checked when nobody has looked at it.

## 11. Quality check

Prose has no validated numeric score, so this standard uses a checklist that
passes or fails.

At the deliverable tier, someone other than the author runs it before approval:
a second agent or a person. Record who, in "Checked by" and in the coverage
section. The author's own run is an estimate. The visualization standard's score
still applies to each visual in the document.

1. **Answer.** Does the first screen give the point, and would the reader act
   correctly on it alone?
2. **Accuracy.** Pick three claims from the summary and trace each to its
   evidence. Do they hold, at the stated basis and certainty?
3. **Coverage.** Is everything left unchecked named?
4. **Findings.** Does each have the fields its tier asks for?
5. **Decisions.** Kept apart from defects, each with options and a
   recommendation?
6. **Plain language.** Could the named reader follow it without asking the
   author?
7. **Provenance and format.** Complete, and do dates, numbers and money pass
   section 9?
8. **Export.** Was the rendered output looked at?

- A "no" on any item is a revision, not a lower mark. Never mark an item as
  passed that was not checked. After the fixes, the items that failed are
  checked again before approval; until then, "Checked by" says the fixes are
  not yet re-checked.
- Revise at most three rounds. Then change the approach, or hand it over as
  "for review", not approved, with each failed item listed in the coverage
  section. Only the approver can approve it with exceptions, and the exceptions
  stay listed in the document.

## 12. Working order

1. Settle the tier, the reader, the question, the source of truth, where the
   document will be read and who approves it.
2. Do the work. Record findings as you go, with evidence and basis.
3. Write the answer first. Then coverage, findings, decisions and worklist.
4. Add the provenance block. Name the file.
5. Working tier and above: check the hard failures.
6. Deliverable tier: export, look at the rendered output, and have someone else
   run the checklist. Revise within three rounds.
7. Hand over the source and the export, with the assumptions, what was not
   verified and any open issue.

## 13. What is measured and what is not

- **Sourced:**
  - Answer first follows US Army writing standards (AR 25-50, "bottom line up
    front"). One Navy study found such documents were read faster and
    understood better. Neither shows better decisions.
  - The plain-language rules follow ISO 24495-1:2023 and the GOV.UK style
    guide.
  - The structure draws on the Institute of Internal Auditors' Global Internal
    Audit Standards (2024) and the US Government Accountability Office's
    findings elements, which add objectives and the owner's response.
  - Revisions with a superseded state follow Nygard's decision records and W3C
    maturity levels; neither uses "final".
  - Dates follow ISO 8601, RFC 3339 and the Google and Microsoft style guides.
  - Missing-value practice follows statistical agencies: define every symbol,
    and never leave zero blank.
  - A pass-or-fail check rather than a score follows the finding that no
    readability score measures meaning.
- **House choices:**
  - the three tiers (no source defines tiers by audience);
  - the provenance fields;
  - "12 Dec 2026" as the prose date form;
  - numbered drafts and lettered releases, which follow engineering drawing
    practice (ASME Y14.35), and the draft or revision suffix on exports;
  - the checklist items.
- **Tried on internal work:** On 12 Dec 2026, an agent wrote a working-tier
  audit to both standards. A second agent ran the checklist and hard-failure
  checks on that report. See the [public trial record][written-trial].
- **Still unverified:** a client deliverable and its rendered export, and
  out-of-sample owner calibration. The [initial owner ratings][owner-calibration]
  informed findings and evidence 1.1; they were not an independent test of that
  revision.
- **Not built:** automated checks such as a style linter, and the migration of
  existing skill templates onto this structure. Skill templates keep their own
  shape until each is changed on its own.

[written-trial]: https://github.com/jamesernet/agent-harness/issues/224#issuecomment-7664250721
[owner-calibration]: https://github.com/jamesernet/agent-harness/pull/246
