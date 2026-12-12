# Written deliverables standard

**STATUS: proposed.** Version 1.0.

How an agent makes a document someone else will read: an audit or review report,
a diligence write-up, a decision memo or proposal, an internal review note. It
covers what the document says first, where it came from, how it is structured,
named, exported and formatted, and what makes it not ready. The aim is a document
that is accurate first, quick to act on second and polished third, and that
comes out the same shape whichever agent wrote it.

Findings inside the document follow [findings and evidence](findings-and-evidence.md).
Visuals inside it follow the [visualization standard](visualization.md). Briefs
and handoffs are not covered: they live on the tracker, as the handoff rules say.

## 1. Scope and what wins

When sources disagree, the order is:

1. An explicit requirement from the person asking.
2. A structure or format a skill or a formal method prescribes. A skill with
   its own report template or folder shape, such as `website-audit-package`,
   keeps all of it; this standard governs what the template leaves open.
3. A clause the organization or client marks as binding.
4. The project's stated differences.
5. The organization's or client's stated differences.
6. This standard.
7. A tool's defaults.

After reading this standard, read `docs/standards/written-deliverables.md` at
the root of the project, if it exists, and any file it inherits from.
[Project and org differences](README.md#project-and-org-differences) says what
such a file holds.

Four things are never overridden, at any level:

- Factual accuracy.
- Saying what was not verified.
- Never stating a claim on a stronger basis than it has.
- Keeping secrets and sensitive values out.

## 2. Tiers

Effort follows the furthest audience the document is expected to reach.

| Tier | What it is | What it owes |
|---|---|---|
| Sketch | Exists only in the conversation | Section 3 |
| Working | Saved with the work: a file, a repository, a ticket or an internal document | The same, plus a provenance block (section 4), the working sections (section 6), and no hard failure (section 10) |
| Deliverable | Made for a named audience outside the people doing the work: a client, counsel, an investor, a publication | Every section, including an independent review (section 11) |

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
3. **Say how each claim is known** wherever it is not observed, in the words of
   [findings and evidence](findings-and-evidence.md), sections 2 and 3. A
   summary never states a claim more strongly than the body does.
4. **Every number traces to a source,** and a figure in the summary matches the
   same figure in the body.
5. **Where a decision is asked for,** give the options with their tradeoffs,
   then one recommendation, then the assumptions it rests on.
6. **Write plainly.**
   - Active voice.
   - Sentence case for headings.
   - Expand an abbreviation the first time it is used.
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
it measured against, who made it, and can it be relied on yet.

| Field | Holds | Tier |
|---|---|---|
| Status | Section 5, with the revision number | Working |
| As of | The date the content is true of, in ISO 8601. Add a time and an IANA time zone when a capture time matters | Working |
| Basis | What it was checked against: a commit, a site and capture time, a document set, a build or engine version | Working |
| Scope | One line on what was covered. The detail goes in the coverage section | Working |
| Author | The person, or the agent and model, that wrote it | Working |
| Approved by | Who approved it, and which revision | Deliverable |
| Supersedes | The revision this one replaces | Where there is one |
| Changed during the work | Anything the work itself changed, so a reader does not mistake it for the starting state | Where there is any |

Written form, one line or a short list:

```markdown
**Status:** for review, revision 2 · **As of:** 2026-12-12 ·
**Basis:** main @ 69a052e, live site captured 2026-12-12 14:05 America/Los_Angeles ·
**Scope:** checkout and account pages · **Author:** Claude Code (claude-opus-5-5) for the owner ·
**Approved by:** not yet
```

Where the document has YAML frontmatter, or a generator produces it from data,
use the same fields as keys: `status`, `revision`, `as_of`, `basis`, `scope`,
`author`, `approved_by`, `supersedes`, `changed`. Knowledge-library files keep
the frontmatter that `repo-knowledge` defines.

## 5. Status and revisions

A document's status is one of:

| Status | Meaning |
|---|---|
| Draft | Being written. Not to be relied on |
| For review | Complete in the author's view, waiting for review or approval |
| Approved | Reviewed and approved by the person named in "Approved by" |
| Superseded | Replaced. Name the revision or document that replaces it |
| Withdrawn | No longer to be relied on, and nothing replaces it. Say why |

- **Do not use "final".** Every final document gets a revision.
- **Approval belongs to a revision.** A change after approval makes a new
  revision, back at draft or for review.
- **The revision number goes up** each time the document is handed to someone
  outside its authors. Write it in the provenance block: "revision 2".
- Other things have their own status words, owned elsewhere:
  - a finding's state: [findings and evidence](findings-and-evidence.md), section 6;
  - a knowledge-library concept: draft, stable, deprecated;
  - an architecture decision: proposed, accepted, superseded;
  - a deliverable standard: proposed, adopted.

  Do not mix these with document status.

## 6. Structure

A document has the sections its tier requires, in this order. Leave out a
section that would be empty, except coverage. Coverage is never left out.

| Section | Holds | Tier |
|---|---|---|
| Answer | The verdict, answer or recommendation, in a few sentences | All |
| Question and scope | What was asked, and what was in and out of scope | Working |
| Coverage and limits | What was checked, how, against what, and what was not checked and why | Working |
| Findings | One record per finding ([findings and evidence](findings-and-evidence.md), section 7), most severe first | Working |
| Decisions for the owner | Each with its options, tradeoffs, a recommendation and who decides | Working |
| Worklist | The fixes in the order to do them, with an owner where known | Working |
| Corrections | Anything that changed since an earlier revision, including retracted findings | Working, when there are any |
| Executive summary | Stands alone for a reader who reads nothing else. Replaces the short answer | Deliverable |
| Method | How the work was done, enough for someone else to repeat it | Deliverable |
| Verification | How the reader can check each fix landed | Deliverable |
| What works | What was checked and found sound, so it is not re-examined | Deliverable |
| Owner's response | The owner's view and any action already taken, where the format is an audit | Deliverable, when given |
| Appendix | Evidence index, abbreviations, raw data | Deliverable, when needed |

A decision memo or proposal uses the same frame with different middle sections:
answer, question, the options with their tradeoffs, the recommendation, the
assumptions and risks, and what would change the recommendation.

A template is in [`templates/deliverables/report.md`](../templates/deliverables/report.md),
and a decision memo in [`templates/deliverables/decision-memo.md`](../templates/deliverables/decision-memo.md).

## 7. Naming and revisions

- **File names** are lowercase and hyphenated. A dated deliverable starts with
  its ISO date: `2026-12-12-checkout-audit.md`. A document kept current over
  time, such as a runbook, has no date in its name.
- **Inside version control, the name carries no revision.** The provenance
  block carries it, and history keeps the earlier ones.
- **An export that leaves version control carries its date and revision:**
  `2026-12-12-checkout-audit-r2.pdf`. It will be forwarded, renamed and
  attached, and the name is all that travels with it.
- **Never** "final", "new", "latest" or "v2-final" in a name.
- **Keep the original when revising a delivered document.** The new revision
  says what changed in its corrections section.
- A skill that fixes a folder shape or a naming scheme keeps it (section 1).

## 8. Export and inspection

- **Markdown is the source.** HTML and PDF are exports of it. Keep the source
  with every export.
- **Look at the rendered export, not the source,** at the size it will be read.
  Check headings, tables, links, page breaks and every embedded visual.
- **A PDF keeps its text layer:** the text can be selected and searched. Where
  accessibility is promised, export tagged PDF and validate it, for example with
  veraPDF, and say which check was run.
- **Where you cannot render it yourself,** hand it over marked "not rendered"
  and say who needs to look. Never report it as checked.

## 9. Dates, numbers and money

These are a floor. A project may fix a house style on top (section 1).

**Dates and times**

- ISO 8601 (`2026-12-12`) in provenance, file names, tables and anything a
  machine reads.
- In prose, either ISO or a date with the month in letters: "12 Dec 2026" or
  "Dec 12, 2026". Use one form per document. Never an all-numeric date other
  than ISO, because 03/04 reads two ways.
- A time carries its zone: an IANA name such as `America/Los_Angeles`, or UTC.
  Never a bare abbreviation such as PST, which is ambiguous and often wrong half
  the year. Machine timestamps follow RFC 3339: `2026-12-12T22:05:00Z`.
- Replace relative words, such as "yesterday" or "last quarter", with the date
  or period they mean.

**Numbers and units**

- Numerals for all numbers in findings and tables.
- One digit-grouping style per document. Give every decimal below one a leading
  zero (0.5, not .5).
- A quantity carries its unit: 120 ms, 4.5 MB.
- Say how figures were rounded where it could matter, and round once, at the
  end.
- A change between two percentages is in percentage points: "from 40% to 45%
  is 5 percentage points".

**Money**

- Every amount has a currency. In a document with one currency, state it once
  in the scope or a table heading. With more than one, put the ISO 4217 code on
  each amount: `USD 12,500.00`.
- Do not mix major and minor units in one table.

**Missing values**

- Zero is written as 0. Never leave a cell blank.
- Not measured, not applicable and withheld are three different things. Write
  the words, or use symbols defined in a key under the table. Never a bare "NA".

## 10. Hard failures

Any one of these means the document is not ready, whatever else is true.

- No answer in the first screen.
- A claim stated as established with no evidence a reader can find, or stated
  on a stronger basis than it has.
- No coverage section, or an unchecked area presented as checked.
- Decisions for the owner mixed into the list of defects.
- A figure in the summary that differs from the body.
- A correction made silently: a changed finding or figure with no note in the
  corrections section of a revision.
- Any hard failure of [findings and evidence](findings-and-evidence.md),
  section 8.
- At the working tier or above, a missing provenance block, or one without
  status, as-of date or basis.
- A placeholder or template instruction left in.
- An ambiguous date (all-numeric and not ISO), a time with no zone, or an amount
  with no currency.
- A secret, a full account identifier, or a real name that was not cleared.
- An export reported as checked when nobody has looked at it.

## 11. Quality check

Prose has no validated numeric score. So this standard uses a checklist that
passes or fails, not a weighted score.

At the deliverable tier, before approval, someone other than the author runs the
checklist below: a second agent or a person. The author's own run is an estimate;
say who ran it. The visualization standard's score still applies to each visual
in the document.

1. **Answer.** Does the first screen give the point, and would the reader act
   correctly on it alone?
2. **Accuracy.** Pick three claims from the summary and trace each to its
   evidence. Do they hold, at the stated basis?
3. **Coverage.** Is everything left unchecked named?
4. **Findings.** Does each finding have its kind, severity, evidence and state,
   per its tier?
5. **Decisions.** Are decisions kept apart from defects, each with its options
   and a recommendation?
6. **Plain language.** Could the named reader follow it without asking the
   author?
7. **Provenance and format.** Is the provenance block complete? Do dates,
   numbers and money pass section 9?
8. **Export.** Was the rendered output looked at?

- A "no" on any item is a revision, not a lower mark.
- Never mark an item as passed that was not checked.
- Revise at most three rounds. Then change the approach, or deliver with the
  open issues listed in the coverage section.

## 12. Working order

1. Settle the tier, the reader, the question, the source of truth and where the
   document will be read.
2. Do the work. Record findings as you go, with evidence and basis (findings and
   evidence, section 9).
3. Write the answer first. Then the coverage, then the findings, decisions and
   worklist.
4. Add the provenance block. Name the file.
5. Working tier and above: check the hard failures.
6. Deliverable tier: export, look at the rendered output, and have someone else
   run the checklist. Revise within three rounds.
7. Hand over the source and the export. State the assumptions, what was not
   verified, and any open issue.

## 13. What is measured and what is not

- **Sourced:**
  - Answer first follows US Army writing standards (AR 25-50, "bottom line up
    front"). One Navy study found such documents were read faster and
    understood better. Neither shows better decisions.
  - The plain-language rules follow ISO 24495-1:2023 and the GOV.UK style
    guide.
  - The structure draws on the IIA Global Internal Audit Standards (2024) and
    the GAO findings elements, which add objectives and the owner's response.
  - Revisions with a superseded state follow Nygard's decision records and W3C
    maturity levels; neither uses "final".
  - Dates follow ISO 8601, RFC 3339 and the Google and Microsoft style guides.
  - Missing-value practice follows statistical agencies: define every symbol,
    and never leave zero blank.
  - A pass/fail check over a score follows the finding that no readability score
    measures meaning.
- **House choices:**
  - the three tiers (no source defines tiers by audience);
  - the field set of the provenance block;
  - the revision suffix on exports;
  - the checklist items.
- **Not yet tried on real work:** all of it. The first real deliverable written
  to this standard should be recorded in the open-questions issue for this
  standard, as the visualization standard's first was.
- **Not built:** automated checks such as a style linter, and the migration of
  existing skill templates onto this structure. Skill templates keep their own
  shape until each is changed on its own.
