<!--
Template: one finding, per standards/findings-and-evidence.md, section 7.
Copy the block below once per finding. Fields marked (deliverable) may be left
out at the working tier. Delete this comment and every <angle-bracket>
placeholder before handing anything over.

Kind decides what follows (section 4: criterion first, then choice, then
observation):
- defect: every field below, with a severity.
- decision: no severity. Replace Criterion, Effect, Recommendation and Verify
  with the question, the options and their tradeoffs, a recommendation, and who
  decides. State is open or decided.
- observation: no severity and no state. Title, Condition, and Basis and
  certainty are enough.

IDs: defects, decisions and observations share one series, and an ID is never
reused. As-of date and baseline come from the provenance block; add them to a
finding only where they differ.
-->

### <ID>. <Title, written as one claim: what is wrong, in one sentence>

**Kind:** <defect | decision | observation> · **Severity:** <Blocking | Major | Minor | Polish> <, Urgent> <(the skill's own label, if kept)> · **State:** <Open | Fixed | Verified | Accepted | Not a defect | Retracted>

**Condition.** <What is the case. Specific, with the evidence pointer a reader can follow: path:line, URL and capture time, screenshot file, document and page.>

**Criterion.** <What it should be, and where that expectation comes from: a spec, a standard, a contract, the owner's stated goal.>

**Effect.** <Why it matters, and to whom. This is what justifies the severity.>

**Basis:** <Observed | Documented | Reported by … | Inferred from … | Assumed> · **Certainty:** <Established | Probable | Unverified><, and what would settle it, if not established>

**Recommendation.** <The fix. Who takes it on, where known.>

**Verify.** <How someone will tell it is fixed, where the reader meets it.>

**Cause** (deliverable). <Why it happened, where known, with its own basis if it differs from the title's. "Not established" is an answer.>

**Wrong if** (deliverable). <What would show this finding is wrong.>

<!--
For a closed finding, add one line under State:
- Verified: how the fix was checked, and when.
- Accepted: who accepted it, why, on what date, and when to look again.
- Not a defect: the condition is real but breaks no criterion, or is out of
  scope. Say which.
- Retracted: what was actually true. Move it to the corrections section; it
  keeps its ID.
-->
