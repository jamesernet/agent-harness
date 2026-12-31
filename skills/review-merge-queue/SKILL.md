---
name: review-merge-queue
description: Take the open pull requests, triage them into what can be reviewed and what is waiting on something else, dispatch one fresh adversarial reviewer per reviewable PR briefed to falsify that PR's own claims, and post a verdict on each. User-invoked as /review-merge-queue [number|limit].
argument-hint: "[PR number, or a limit like 3]"
disable-model-invocation: true
---

# Review the merge queue

A pull request is not reviewed because somebody wandered past it. This takes
the queue, decides which PRs are actually reviewable, and dispatches one fresh
reviewer per PR with that PR's own claims as the thing to falsify.

Why it exists: on 2026-11-10 three open PRs each held a defect that an
adversarial reviewer found and the author had not — including a branch whose
first three fixes were each correct for the location they were written against
and wrong one door over. In every case the review that mattered was an
independent agent briefed to attack a specific claim. In no case was that
review a standing step.

**It reports. Merging is decided by `mergePolicy`, not by this skill** — see
step 4.

## Procedure

### 1. Survey, and triage before spending anything

```sh
gh pr list --state open --limit 100 \
  --json number,title,headRefOid,baseRefName,mergeStateStatus,reviewDecision,isDraft,author,body
```

Run the read-only overlap report and print it beside the triage below:

```sh
agent-harness queue overlap
```

It prints shared-file pairs and paths, marking declared same-repository direct
and transitive stacks separately. Overlap is a review risk, not a merge verdict.
If it fails or reports incomplete data, show that diagnostic; do not describe
the queue as having no overlaps. This report covers open PRs only.

Before a multi-PR plan's parent closes, the main session dispatches a fresh
`integration-reviewer` on the session
model with the parent's outcome and criteria, the complete child PR set with
current heads and per-PR verdict references, and this overlap report. Include
merged children in that set. Record its verdict on the parent; `DO-NOT-CLOSE`
or insufficient coverage leaves the parent open. This gates parent closure,
not any individual merge, and leaves the per-PR gates below in force. A subagent
reports the need back instead of launching a gating reviewer itself.

Sort each PR into the first bucket, top to bottom, whose signal it matches.
Only the last is reviewable, and saying why the others are not is most of
this skill's value:

| bucket | signal | what it needs instead of a review |
|---|---|---|
| draft | `isDraft` | nothing; the author is still working |
| author reviewing | opened by the account this queue posts as (`gh api user --jq .login`), the body carries the line `Review: by the authoring session`, and no verdict comment names the current `headRefOid` | nothing, not even a branch update: its author's fresh reviewer has this head, and a second reviewer or a moved head races it. Report it as held by its author, naming the author's session from the body's `Agent:` line where it has one, the current head, when it was pushed, and the head the last verdict named, if any, so a stalled review shows, and say that naming the PR sends a reviewer. If the user named this PR, keep sorting it down the table as if it carried no marker |
| held | the newest review comment states a blocking finding and no commit has landed since | the fix, by its author; re-reviewing an unaddressed finding says nothing new. It sits above the three buckets that act on the branch, so nothing is done to it until the fix lands: a merge-forward or a branch update moves the head, and a moved head would let the unanswered finding go to a fresh review. An owner's ask to run fix rounds reaches a PR that is already held when the run starts only where the ask names that PR; then step 5's claim applies |
| conflicted | `mergeStateStatus` is `CONFLICTING`/`DIRTY` | a merge-forward or rebase first, by the PR's author, never by the queue: resolving a conflict is a change to the diff. A review of a diff that cannot land is wasted |
| stacked child | its base branch is merged or gone | retarget with `gh pr edit <n> --base <trunk>` — nothing does this automatically, and the child's diff shows only its own commits, so nothing in it signals the dependency |
| behind | `BEHIND`; or no verdict names the head yet and, after `git fetch origin` and `git fetch origin "pull/<n>/head"`, `git merge-base --is-ancestor origin/<base> <headRefOid>` exits 1 (any other status is an error, not "behind") | `gh pr update-branch <n>`, so the reviewer judges the diff against the current base. GitHub reports `BEHIND` only where the base branch's protection requires an up-to-date branch; there a judged head is updated too, and step 5 carries its verdict. Where protection does not require it, a PR behind its base shows as `CLEAN`, so the ancestry test is what finds it, and a judged head that has fallen behind is not updated: step 4's merged-tree check tests what will land before the PR is called ready or merged |
| already judged | a verdict comment on this PR names the current `headRefOid` | nothing; the verdict stands until the head moves |
| **reviewable** | green, unblocked, head not yet judged | one fresh reviewer, step 2; a head that moved after a verdict only by a fix, a tests-only commit, a comment-only commit the owner asked for or a merge of the base branch is judged by step 5 instead |

A step 5 comment that carries a verdict to a head counts, in every bucket
above and in step 4, as that verdict naming that head.

`already judged` is what makes this safe to re-run: the pass is keyed on the
head SHA, so running it twice in a row costs nothing and a new commit is what
earns a new review.

The marker only makes the queue wait for the author's verdict instead of
racing it. It is a line in a PR body, so it counts only on a PR opened by the
account this queue posts as; on anyone else's PR it is ignored. Once a verdict
names the head, the PR is `already judged` like any other, and the queue does
not merge on that verdict. A marked PR is merged by its author
([grab](../grab/) step 6) or by the owner, never by the queue: a marked PR the
user named is reviewed, and step 4 stops at reporting it ready whatever
`mergePolicy` says.

**A merge hold** is a comment in the pull request's conversation with a line
starting `Merge hold:`. The same line in a review's body or an inline review
comment is not a hold, and a release line there lifts nothing.
Any session, or the owner, can post one, whether or not a queue is running.
Like the marker, hold and release lines count only in comments by the account
this queue posts as or by the repository owner's account; on anyone else's
comment they are ignored, so an outside commenter can neither place nor lift
one. Each hold stands until a later comment with a line starting
`Merge hold released:` lifts it, matched by signature: a release that ends with
an `Agent:` line lifts only the holds that ended with that same line, and an
unsigned release lifts only unsigned holds, so one session cannot lift
another's, even by forgetting to sign. Only a line reading exactly
`Merge hold released: all` lifts every hold, and it is the owner's to post, so
it lifts every hold only in a comment with no `Agent:` line. Agents often post
as the owner's account, and a signed one is an agent's: it lifts only that
agent's own holds, like any other signed release.

A line counts only where it starts the line, with nothing in front of it. A
hold line inside a code fence still holds, but a release line inside one lifts
nothing, so a comment can show the release line as an example without
releasing anything. The two differ on purpose: a hold too many makes a merge
ask, while a release too many lets one through.

**A `DO-NOT-MERGE` verdict places a merge hold.** Its comment carries the line
`Merge hold: DO-NOT-MERGE at <head>`, with the full SHA of the head it judged
(step 4). That hold is not matched by signature. Two things lift it, and
nothing else does. One is the owner's `Merge hold released: all`, as above.
The other is a `CLEAN` verdict comment that marks each of that verdict's
findings answered (step 5) and carries the line
`Merge hold released: DO-NOT-MERGE at <head>`, naming the same head. That
`CLEAN` lifts it whoever posted it and whatever `Agent:` line it ends with:
the `CLEAN` answers the verdict, not the session that posted it, so a queue
session that has ended does not leave its verdict's hold standing. A release
for any other reason does not lift a verdict's hold, even when it is signed
like the verdict. And a release line naming a verdict lifts that verdict's
hold only, never another hold its poster signed. A verdict comment that carries
its hold line more than once is still one verdict, and one release line lifts
it.

A PR under a merge hold keeps its bucket, and one that is reviewable is still
reviewed, but step 4 does not merge it: its merge check stops and shows the
owner the hold.
Report it as held, with each standing hold's reason and its `Agent:` line.

**The author's session** is the one named on the `Agent:` line in the PR body
(global handoff-and-briefs rules). It counts only on a PR opened by the
account this queue posts as, as the marker does. Both agents often post as
one account, so that line, not the account, says which session wrote the PR
and where step 4 rings. A body without one, or one naming `unnamed`, has no
session to ring.

### 2. Cap it, and say what you capped

A reviewer run per PR is real time and real tokens. Default to **three**
reviewable PRs, ordered by closeness to mergeable (green and unblocked first,
then those that were `BEHIND` and have since been updated), and name the ones you did not take. `/review-merge-queue 6`
raises the cap; `/review-merge-queue 113` reviews exactly that PR.

### 3. One fresh reviewer per PR

The reviewer is fresh, read-only and has no authoring context, in one of two
forms: the managed `reviewer` agent where it is installed, or this tool's
nearest independent equivalent; or a run of the other coding agent (Codex from
Claude Code, Claude Code from Codex) on the model the subagent-model rule pairs
with the session model's tier, launched without asking through
[get-second-opinion](../get-second-opinion/)'s read-only commands and briefed
per BRIEF. A run of any other family is advisory, never the verdict.
`/code-review` in the authoring session is the
author's own pre-publication pass ([grab](../grab/) step 5); it comes before
this verdict and does not replace it.

Resolve branch updates before dispatching the reviewer, then record the exact
head being reviewed. If that head changes at any later step, including during a
merge-forward, invalidate the old verdict and obtain a fresh independent review
and required CI for the new head. A green build does not renew an old verdict.
Step 5 names the only four exceptions: two for commits that answer a verdict,
one for comment-only commits the owner asked for, and one for clean merges of
the base branch.

The brief is the PR's own claims, not its diff summary. Write it per
[BRIEF](BRIEF.md), which is the part that decides whether a verdict is worth
anything, and size it as that file says: about
25 tool calls, verdict-bearing steps first, and "mark anything unreached
*insufficient coverage*".

Never the authoring session's own context. If this session wrote the PR, that
is exactly why the reviewer is a subagent: the author's verification is a claim
to falsify, not evidence.

### 4. Post the verdict, then let the policy decide the ending

One comment per verdict: the verdict, the head it judged, each finding with its
evidence, each finding of every open `DO-NOT-MERGE` marked answered or not
(step 5), what the reviewer did not reach, and this session's `Agent:` line.
A `DO-NOT-MERGE` comment also carries the line
`Merge hold: DO-NOT-MERGE at <head>`, with the full SHA, which makes the
verdict a merge hold (step 1) from the moment it is posted. A `CLEAN` that
closes one carries the matching release line (step 5).
Then, if the PR names its author's session (step 1), tell it, in a command of
its own with the agent-harness command. After a `DO-NOT-MERGE`, send
`msg <session> hold <n> "DO-NOT-MERGE at <head>"`: a doorbell only says
"look", and this verdict means "do not merge". After any other verdict, send
`msg <session> doorbell <n> <head>`. A `CLEAN` that closes a `DO-NOT-MERGE`
needs no `release` message: the comment the doorbell points at carries the
release line.
The comment is the record. If the message is not delivered, say so and go on.
Then resolve `mergePolicy` once
(`explain mergePolicy` with the agent-harness command named in your tool
adapter, or the key in `.llmctx.json`, default `hold`) and act on it as
[grab](../grab/) does, except that no grant is written (below). Under every
policy, a `CLEAN` PR whose head does not contain the base's tip is called ready
or merged only after the merged-tree check below passes, and whatever calls it
ready, a report or a comment, says that the check ran and passed.

- **`hold`** — stop. Say which PRs are ready and which have findings.
- **`review-and-merge`** — for a `CLEAN` verdict: confirm it names the current
  head, or a step 5 comment carries it there, wait for required CI on that same head and for the merged-tree check where it applies, run the merge check below, merge pinned to that head, then clean up by the global guidelines' §5
  rules. A finding goes back to its author through fix → re-review, never a
  quiet patch. The queue makes the fix itself only when the owner asked it to
  run fix rounds; step 5 says how it claims the PR first, and bounds that loop. If `gh pr merge` is refused by a permission rule, say so and
  fall back to `hold` out loud; a refusal is not a verdict on the work.
- **`queue`** — say which are ready, with verdicts, and stop.

**Merged-tree check.** Where protection does not require an up-to-date
branch, a head's CI ran against an older base, so before a PR is called ready
or merged, test what will land. After `git fetch origin` and
`git fetch origin "pull/<n>/head"`, if
`git merge-base --is-ancestor origin/<base> <head>` exits 1:

```sh
test -s "$(git rev-parse --git-path info/attributes)" && echo "info/attributes is set"
git config --get merge.default >/dev/null && echo "merge.default is set"
E=$(git hash-object -t tree /dev/null)   # an empty tree, so no attributes
if t=$(GIT_ATTR_NOSYSTEM=1 git -c core.attributesFile=/dev/null --attr-source="$E" \
    merge-tree --write-tree origin/<base> <head>); then
  c=$(git commit-tree "$t" -p origin/<base> -p <head> -m "merged-tree check")
  git worktree add --detach <scratch-dir> "$c"
  # in <scratch-dir>, run the checks the repository's instructions name for a complete change
  git worktree remove --force <scratch-dir>
else
  printf 'no merged tree, a conflict or an error:\n%s\n' "$t"
fi
```

Its first two lines must print nothing, as in step 5's proof, and
`--attr-source` needs git 2.41 or later. If either line prints, or git is
older, clear that setting or update git and run the check again: that is this
machine's problem, not a failure of the PR. The tree is the one a
squash merge lands, with merge drivers and attributes switched off; a rebase
merge can, rarely, land a different one. If the checks pass, the PR is ready,
and under `review-and-merge` it merges: nothing moved the head, so its verdict
and CI stand. If the base conflicts or a check fails, it is neither ready nor
merged. Post a comment naming the head, the base tip and what failed, and leave
the fix to the PR's author: a merge of the base followed by a fix commit is a
commit after a merge, so step 5 sends it to a full review. If the base moves
again before the merge, run the check again. It tests the code; the merge
check below, which reads the PR's comments, still comes after it.

**The merge check comes immediately before every `gh pr merge`**, whoever runs
it and why: this queue under any policy, [grab](../grab/) under any policy, and
any session that merges because the owner said to. Re-read the PR's comments
then, not only at the survey, because a verdict or a hold can arrive while a
reviewer runs or while CI is waited for. If a `DO-NOT-MERGE` is open, which
is one no `CLEAN` has closed (step 5), whichever head it named, or a merge
hold stands (step 1), do not merge. Show the owner the
verdict with each finding still open, or the hold with its reason and its
`Agent:` line, name the current head, and wait. Merge only on the owner's yes
given after seeing it. A "merge it" or a "merge on green" said earlier does
not count, and neither does a policy or a grant. This does not refuse the
owner; it makes sure the owner has seen what stands against the merge.

Every merge is pinned to the head read at that check:
`gh pr merge <n> --match-head-commit <head>`, with the full SHA that
`gh pr view <n> --json headRefOid` prints, never one expanded by hand from a
short SHA in a comment. Where a `CLEAN` decides the merge, that head must be
the one the `CLEAN` names, or the one a step 5 comment carried it to. Where
the owner says yes over a `DO-NOT-MERGE` or a hold, it is the head the owner
was shown. If the head has moved since the showing, show the owner again; do
not merge a head the owner was not shown. A head that moves after the check
is then refused by GitHub, not merged.

On 2026-12-18 an authoring session merged two PRs on the owner's earlier
"merge once CI is green", each within a minute of a `DO-NOT-MERGE`. It had
checked CI and `mergeStateStatus`, and not the comments.

Under Claude Code the outward gate asks before each verdict comment, merged-tree failure comment, PR edit,
branch update, merge and follow-up issue, and before a push no grant covers. Write no grant
for any of them, whichever tool is running this, not even the `merge:<N>` that
[grab](../grab/) step 6 writes under `review-and-merge`: the queue is normally
reviewed from `main`, no grant counts on a protected branch, and the merge's
own prompt is the yes. Run each `gh` write as a command of its own; if one is
declined or refused, say so and stop.

### 5. Fix rounds, and where they stop

"Every fix is re-reviewed" has no end of its own. On 2026-11-14 two branches
ran five and six full re-review rounds; severity fell each round and the
finding count did not, because a full review of a changed diff always finds
another edge case. The rule stays. What is bounded is the scope and budget of
each re-review, and the stop is said out loud before the first one runs.

A **round** is one fix commit and one narrow re-review of that commit. The
fix commit answers every defect in the verdict before it, so a verdict with
three defects still starts one round, not three. There are at most three
rounds.

**The queue fixes only when the owner asked it to run fix rounds.** Without
that ask, under every policy, the queue posts the verdict (step 4) and makes
no commit of its own on the PR's branch, tests-only commits included (item 4):
the finding goes back to the PR's author. Step 1's branch update is not such a
commit. The same holds where the irreversible gate
refuses the leased push outright (below), and where the PR comes from a fork
the queue cannot push to: before claiming a PR whose `isCrossRepository` is
true, read `gh pr view <n> --json maintainerCanModify`, and where it is false
make no claim. A queue that cannot push a fix has none to claim: say so in the
report.

The ask reaches every PR this run judges, except one that was already `held`
(step 1) when the run started: only an ask that names that PR reaches it, and
a general ask leaves it to its author. Where the ask reaches a PR, the queue
claims it before its first fix commit there:

- Post one comment that says the queue is fixing this PR, carries the line
  `Merge hold: fix round by <session>`, with this session's name, and ends
  with this session's `Agent:` line.
- Then, if the PR names its author's session (step 1), send
  `msg <author's session> hold <n> "fix round by <session>"`, in a command of
  its own.
- Do not check whether the author's session is live. A session list shows one
  machine, a Codex thread between turns has no process to see, and a busy
  session may be busy with something else. The hold tells a live author to
  stand down, and the lease below catches one who pushes anyway.

That hold is an ordinary one, lifted by signature (step 1), not a verdict's
hold. Lift it once the queue has nothing more to push to this PR, whatever the
reason, with the line `Merge hold released: fix round by <session>` in a
comment that ends with the same `Agent:` line:

- where the rounds end at `CLEAN`, the `CLEAN` comment, or after item 4's
  tests-only commit, or a comment-only commit the owner asked for, the comment
  that carries that `CLEAN` to its head;
- where item 5 stops the loop, round three's verdict comment;
- for any other stop, such as a refused push (below), the owner calling the
  rounds off or no reviewer for a re-review, a comment of its own. Then, if
  the PR names its author's session, send
  `msg <author's session> doorbell <n> <head>`.

It does not lift the verdict's hold, which only that verdict's `CLEAN` or the
owner lifts. If the session ends without lifting its own, only the owner's
`Merge hold released: all` does (step 1).

An agent launched to make a fix commit runs on `sonnet`, or under Codex a
model of that tier, named at launch. The `implementer` agent pins that model,
so it launches unasked, whoever the launching session is. Any other agent for
the fix is work no role covers: where `sonnet` is not smaller than the
launching session's model, the subagent model rule's ask comes first.

1. **Say the stop condition before starting**: defects are fixed, in at most
   three rounds; anything else is recorded and not fixed in this PR. A defect
   is wrong behaviour, a claim the change makes that is false, or a step two
   readers would act on differently. A preference about wording, style or
   structure is not one.
2. **A fix gets a narrow re-review, not a new full review.** A fresh `reviewer`
   is briefed with the fix commit's own claims and only that commit's diff, and
   told to look one door over from the fix. The brief also lists every finding
   of each open `DO-NOT-MERGE`, not only those the fix claims to answer, and
   the reviewer says of each whether it is answered.
   Budget 15 tool calls in the first round and fewer in each later one.
3. **Stop at `CLEAN`.** A preference, or a finding that belongs to another
   slice, is recorded by name as an accepted note or as a follow-up issue. It
   does not start a round. Every verdict, full or narrow, is posted as its own
   comment naming the head it judged, and the note goes in that comment; it
   goes in the PR body only where this session authored the PR.
4. **A test gap found by a narrow re-review is a tests-only commit.** It is not
   a round and gets no re-review. The PR's author makes it on its own branch.
   The queue makes it only where the owner's ask to run fix rounds reaches
   this PR (above), under the claim and the lease below, as a fix commit is. Where the queue
   finds the gap without that ask, the gap is a blocking finding: the verdict
   is `DO-NOT-MERGE`, the author writes the test, and that commit is judged as
   a fix is, by a narrow re-review.
5. **If the third round's re-review still finds a defect, stop and tell the
   user who ran this skill, naming the PR's author.** No fourth fix is made
   and the PR stays `DO-NOT-MERGE`. The change is not converging, and whether
   to continue, split it or rethink it is the user's decision.

**Before the queue pushes a commit to a PR's branch, check that the PR can
still take it.** This covers its fix commits and item 4's tests-only commit,
which go to a branch another session opened, and which the queue makes only
where the owner's ask to run fix rounds reaches the PR, and a comment-only
commit the owner asks the queue for (the table below). It does not change how an
authoring session pushes a fix to its own branch ([grab](../grab/) step 6).
Immediately before the push, read the PR again:

```sh
gh pr view <n> --json state,headRefOid,headRefName,isCrossRepository,headRepositoryOwner
```

Push only when `state` is `OPEN` and `headRefOid` is the commit's parent, the
head the commit was made on. For a fix commit that is the head the round
started from: the head the verdict it answers named, or the head a comment
carried that verdict to (the table below). For a tests-only commit it is the
head the narrow re-review judged. Then push under a lease on that head, with
the full SHA and the full ref name, so that a branch deleted or moved after
the read is refused at the remote:

```sh
git push --force-with-lease=<branch>:<head> <remote> <commit>:refs/heads/<branch>
```

`<branch>` is the `headRefName` just read, and `<remote>` is the remote that
holds it: `origin`, or where `isCrossRepository` is true the fork that
`headRepositoryOwner` names.
The lease refuses a branch that was deleted or has moved, with
`! [rejected] ... (stale info)`.
A plain push does not: to a deleted branch it prints `* [new branch]` and
creates the branch again. On 2026-12-18 a fix round did that to a PR that had
merged a minute earlier.

If the check refuses, the queue stops fixing this PR. If the remote refuses
with `(stale info)`, read the PR once more, and the queue stops fixing on what
that read shows. Either way, do not push, do not retry, and do not push
another way: never force past the lease, and never lease again on the head
the branch moved to. Report what the read found: the PR merged, the PR was
closed, its head moved to `<sha>`, which most often means its author pushed,
or it is still open at `<head>`, in which case name the remote and ref the
push went to. The commit stays local, and the finding it answered stays
unfixed on the PR and goes back to the PR's author. Lift the fix-round hold
(above), tell the user who ran this skill, naming the author, and sort a PR
that is still open again by step 1: a moved head is a new head, judged by the
table below.
The queue does not claim that PR again in this run: a later `DO-NOT-MERGE`
there goes to its author, unless the owner asks again.
A push the remote refuses for lack of access, such as to a fork that does not
allow maintainer edits, is a refusal too: stop in the same way, and do not
retry it. Lack of access shows as `Permission to <repository> denied to <user>`
or an HTTP 403. A push that fails for another reason, such as the network or a
credential (`Authentication failed`, `Permission denied (publickey)` or an HTTP
401), is not a refusal. Nothing on the PR has changed, and the push can
be run again after a new check.

The leased push is spelled as a force push, so the irreversible gate judges
it. Under Claude Code that gate asks, and its prompt is the owner's yes for
this one push. Under Codex, and under `irreversiblePolicy` `deny`, the gate
refuses it outright, so a queue there makes no fix and no claim (above).
Where the prompt is declined, or a refusal was not foreseen, the queue stops
fixing in the same way as after a refused check: the commit stays local, the
fix-round hold is lifted and the finding goes back to the author. Say that the
gate refused the push, and do not fall back to a plain one.

Every one of these commits moves the head. Once a PR has a verdict, what the
new head needs depends on what was pushed since that verdict:

| commits since the last verdict | how the new head is judged |
|---|---|
| only the fix answering a `DO-NOT-MERGE` | the narrow re-review above, not a full review, though step 1 would call the PR reviewable |
| only a tests-only commit from item 4, after a narrow re-review that was `CLEAN` | no review: required CI on the new head, then a comment naming that head and the `CLEAN` it carries forward |
| only commits the owner asked for after a `CLEAN`, which change only shell comments and READMEs, by the comment-only check | no review: required CI on the new head, then a comment naming the `CLEAN`, the new head, the head it carries from, where the owner asked, and the check's output (the queue posts it, or, on a marked PR the user did not name, its author). The owner can still ask for a review. If the check prints anything, a full review |
| one or more merges of the base branch, none resolving a conflict, last, on top of the verdict's head or of commits one of the three rows above covers | judge the commits before the merges by their own row first, at the head just before them; required CI on the new head stands in for CI on a tests-only or comment-only head pushed together with the merges. Then the verdict carries to the new head if the base-merge proof below holds and required CI passes on the new head: post a comment naming the verdict, the new head, the head it carries from, and the proof's output (the queue posts it, or, on a marked PR the user did not name, its author). If the proof fails, a full review |
| anything else, including a merge that resolved a conflict, a merge amended afterwards, a commit after a merge, or a fix pushed with unrelated work | a full review, by step 3's head rule |

The base-merge proof uses `J`, the head just before the merges (the verdict's
head, or the last commit one of the three rows above covers, which is also the
head the comment names as the one it carries from), `N` the new head, `<n>` the
PR and `<base>` its base branch. Run it after `git fetch origin`, with git 2.41
or later for `--attr-source`. The whole block must print nothing:

```sh
git merge-base --is-ancestor J N || echo "J is not in N's history"
test -s "$(git rev-parse --git-path info/attributes)" && echo "info/attributes is set"
git config --get merge.default >/dev/null && echo "merge.default is set"
E=$(git hash-object -t tree /dev/null)   # an empty tree, so no attributes
for m in $(git rev-list --first-parent J..N); do
  ! git rev-parse -q --verify "$m^3" >/dev/null &&
    git merge-base --is-ancestor "$m^2" origin/<base> 2>/dev/null &&
    test "$(GIT_ATTR_NOSYSTEM=1 git -c core.attributesFile=/dev/null --attr-source="$E" \
      merge-tree --write-tree "$m^1" "$m^2" 2>/dev/null)" = "$(git rev-parse "$m^{tree}")" ||
    echo "not a clean merge of the base: $m"
done
```

Then the base must be the one the diff was judged against: the PR's timeline
must show no retarget after the last full review's verdict, the one that judged
the whole diff (a narrow or carried verdict judged only part of it).

```sh
gh api "repos/{owner}/{repo}/issues/<n>/timeline" --paginate \
  --jq '.[] | select(.event == "base_ref_changed" or .event == "automatic_base_change_succeeded") | .created_at'
```

Every time it prints must be earlier than that verdict.

Each commit on the first-parent path from `J` to `N` must be a two-parent merge
whose second parent is on the base branch and whose tree is exactly what git
makes of those two parents with no conflict, no attributes and no
`merge.default`. That rules out a resolved conflict, including one a merge
driver such as `merge=union` settled, since the merge is recomputed with nothing that names a driver; a
merge amended afterwards (a mode change, an added, deleted or renamed file, a
changed binary, a moved line); a merge of a branch not on the base; and any
commit after a merge. A merge that GitHub computed differently from local
git fails the proof, which errs toward a full review. What the proof cannot see
is a base change that merges cleanly and still breaks the PR, in its own files
or elsewhere; required CI on `N` is the check for that. A carried verdict keeps
its kind: a carried `DO-NOT-MERGE` is still one.

The comment-only check, and what it passes, is in [COMMENT-ONLY](COMMENT-ONLY.md).

The first four rows are the only exceptions to step 3's head rule. A narrow
`CLEAN` whose comment marks each finding answered closes the verdict its fix
answered, as below; a fix that left one unanswered is not `CLEAN`, whatever the
re-review of its diff says. Stopping the loop is not a decision to merge: that
is still `mergePolicy`, in step 4.

A `DO-NOT-MERGE` stays open, whatever lands on the branch, until a `CLEAN`
closes it, and a `CLEAN` closes it only when its comment marks each of that
verdict's findings answered. A `CLEAN` that does not name them closes nothing.
The `CLEAN` that closes one carries the line
`Merge hold released: DO-NOT-MERGE at <head>`, naming the head that verdict
judged, once for each verdict it closes. That lifts the hold the verdict
placed (step 1), whoever posts the `CLEAN`. A `CLEAN` that closes nothing
carries no such line.
So every review after an open `DO-NOT-MERGE`, narrow or full, whatever was
pushed since, is briefed with the findings of every open one, quoted, and the
reviewer says of each whether it is answered, with evidence. Its verdict is
not `CLEAN` while any of them is unanswered. [BRIEF](BRIEF.md) carries the
line.

## Rules

- Triage before reviewing. A review of a conflicted or held PR is waste.
- One PR, one brief, one reviewer. Never one brief covering two PRs.
- Keyed on the head SHA: an unchanged head is not re-reviewed.
- The reviewer reports; it never edits, pushes, merges or comments itself.
- Never merge a `DO-NOT-MERGE` or a PR under a merge hold, except on the
  owner's yes given after seeing it (step 4), and never merge on your own
  verification.
- A fix is re-reviewed narrowly, every time; the loop stops at `CLEAN` (step 5).
- The queue fixes only when the owner asked for fix rounds, and claims the PR
  with a merge hold before its first fix commit (step 5).
- The queue pushes a commit only to an open PR still at the head the commit
  was made on, under a lease on that head, and never forces past a refusal
  (step 5).
- If an independent reviewer is unavailable, report insufficient coverage and
  hold the PR. Do not substitute the authoring session or install a tool merely
  to satisfy the named workflow.

## Related

- [start-a-session](../start-a-session/) names the merge queue as a seam and
  dispatches here.
- [grab](../grab/) owns the same `mergePolicy` ending for a single branch.
- [triage](../triage/) is the issue-side equivalent; its "argue the other side"
  step is where the case-against discipline comes from.
