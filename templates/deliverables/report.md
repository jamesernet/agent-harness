<!--
Template: an audit, review or diligence report, per
standards/written-deliverables.md. Copy it to the project, named
yyyy-mm-dd-<slug>.md with the date it first goes out. Sections marked
(deliverable) may be left out at the working tier. Leave out any section that
would be empty, except Coverage and limits, which is never left out.

Each finding follows templates/deliverables/finding.md.

Delete this comment, every other comment and every <angle-bracket> placeholder
before handing it over. A placeholder left in is a hard failure.
-->

# <Title: what was reviewed, and the verdict if it fits in a few words>

**Status:** <draft | for review | approved>, <draft N | revision A> · **As of:** <yyyy-mm-dd> ·
**Baseline:** <what it was checked against: commit, site and capture time, document set, version> ·
**Scope:** <one line> · **Author:** <person, or agent and model> ·
**Checked by:** <who ran the checklist; or "not yet"> · **Approved by:** <name, revision; or "not yet"> <· **Supersedes:** <the draft or revision this replaces>>

<If the work itself changed anything, say so here: "Changed during the work: …".>

## <The answer, written as a claim>

<!-- At the deliverable tier this section is the executive summary: it stands
alone for a reader who reads nothing else. Keep the claim as its heading. -->

<Two to five sentences. The verdict, the one or two things that matter most,
and what the reader should do. Counts by severity if there are findings.>

## Question and scope

<What was asked, by whom, and what it was for. What was in scope and what was
deliberately left out.>

## Coverage and limits

<What was checked, how, and against what. Then, as a list, what was not
checked and why: no access, out of scope, not enough time, a tool that could not
run. Name any assumption a finding rests on. Say who ran the checklist, and mark
anything handed over "not rendered".>

## Findings

<!-- Defects, most severe first, then observations. Each one per
templates/deliverables/finding.md. Decisions go in the next section, in the same
ID series. If findings come from a skill with its own scale, follow
standards/findings-and-evidence.md, section 9, and print the skill's label in
brackets: "Major (P1)". -->

## Decisions for the owner

<!-- Each: the question, the options with their tradeoffs, our recommendation,
and who decides. No severity. State: open or decided. -->

## Worklist

<!-- The fixes in the order to do them. -->

| Order | Finding | Fix | Owner |
|---|---|---|---|
| 1 | <ID> | <what to do> | <who, where known> |

## Corrections

<!-- Only when this revision changes an earlier one. What changed, and why.
Retracted findings are listed here with their IDs and what was actually true.
A merged duplicate is noted here too. -->

## Method (deliverable)

<How the work was done, enough for someone else to repeat it: tools and their
versions, samples, viewports, accounts used.>

## Verification (deliverable)

<How the reader can check each fix landed, finding by finding.>

## What works (deliverable)

<What was checked and found sound, so it is not re-examined next time.>

## Owner's response (deliverable, when given)

<The owner's view of the findings, and any action already taken.>

## Appendix (deliverable, when needed)

<Evidence index, abbreviations, raw data.>
