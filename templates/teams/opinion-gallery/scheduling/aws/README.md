# Private AWS morning pilot

EventBridge Scheduler invokes one Lambda worker daily at **06:00
America/Los_Angeles**, including weekends. The worker uses its IAM role for
Bedrock. It has no model API key, website publishing permission or GitHub token.
Drafts are unreviewed objects in a private S3 bucket.

The template defaults to a disabled schedule. Stage and verify the worker
before activating it. An enabled schedule is configuration evidence; the
first genuinely observed morning invocation is a separate verification.

## What persists

- `state.json`: the existing ledger, checkpointed after each completed step.
  Conditional S3 writes reject a stale writer. Corrupt or unknown state stops
  the worker; it never becomes an empty cache.
- `snapshots/YYYY-MM-DD.json`: the selected stories on the first complete
  fetch that morning. Retries reuse those inputs. Failed or unreadable feeds
  stop the run before model work.
- `snapshots/cycle-status.json`: unfinished cycle days, saved with conditional
  writes before model work. A day is cleared only after its drafts and both run
  reports are stored successfully. An unreadable status file stops the worker.
- `drafts/YYYY-MM-DD/*.md`: qualifying private drafts. Stable keys keep a
  replay from creating a second queue item.
- `runs/YYYY-MM-DD/<request-id>.json` and `.md`: decisions, counts, failures
  and token usage, including healthy mornings with no drafts. A day that was
  given up has a JSON report with status `abandoned` and no `.md`.

The store and release buckets are encrypted, versioned, block public access,
and survive stack removal. A DynamoDB lease serializes complete cycles; the worker cannot read
another bucket or invoke another configured model. A failed invocation is
visible in CloudWatch; exhausted worker or scheduler retries go to the private
failure queue. No email, Slack or public notifications are configured.

## Build and inspect

From the gallery root, with `uv` installed:

```sh
uv run --locked --extra bedrock python scheduling/aws/package.py \
  --contract contracts/<org> --output /tmp/gallery-release/worker.zip
```

Use a fresh output path for each build. The packager uses lockfile hashes and
Linux x86-64 Python 3.12 wheels even when built on a Mac. Only runtime code,
dependencies and the declared contract are bundled. Environment files and
local AWS profile settings are omitted. Knowledge Markdown is part of the
contract, so review it as part of the private release. Symlinked contract
files are refused.

The contract must use Bedrock, threshold 5, the editorial gate and an empty
GitHub destination. Its reviewer and personas must be filled. The deployed
worker always uses the task role and the stack's region and model selection.

## Stage, then activate

Use an approved, named AWS SSO or assume-role profile. Preserve workstation
credential guards; these commands never enable a legacy credential file or
fall back to a personal account. The expected account is required and checked
before any cloud changes.

```sh
uv run --locked --extra bedrock python scheduling/aws/deploy.py \
  --profile <approved-profile> --expected-account <account-id> \
  --region us-west-2 --stack <org>-news-pilot stage \
  --bundle /tmp/gallery-release/worker.zip \
  --seed-state .state.json --evidence reports/aws-staging
```

Omit `--seed-state` only for a genuinely new gallery. An existing cloud
checkpoint is retained. Staging saves the CloudFormation change sets, refuses
resource replacements, deploys with the schedule disabled, checks the release
hash and active lease table, invokes a private cycle and replays it. If the cycle
needed no model calls, a bounded connectivity probe verifies the worker's
Bedrock access. The replay must produce the same queue keys with zero new
model responses.

After reviewing that evidence:

```sh
uv run --locked --extra bedrock python scheduling/aws/deploy.py \
  --profile <approved-profile> --expected-account <account-id> \
  --region us-west-2 --stack <org>-news-pilot activate \
  --verification reports/aws-staging/verification.json
```

Activation requires verification less than a day old and a successful Lambda
update. It refuses a changed template, code, role, environment or concurrency
setting, and its change set must modify only the morning schedule. It reads
the resulting schedule back.
The output includes the authenticated S3 review-console address. Inspect the
first real scheduled run's report and CloudWatch logs before calling the
morning path observed.

Pause by updating the stack's `ScheduleState` parameter to `DISABLED`, using
the previous template and other parameter values. This stops new scheduled
invocations; an already-running cycle may finish. Do not rely on it to cancel
a retry already queued for a morning that failed: such a retry can arrive
until an hour after that morning's scheduled time, when the worker starts
refusing the event as stale. No recovery procedure should delete or reset
state to make a failed run appear healthy.

## Recovery and release changes

The lease lasts through the invocation’s remaining hard timeout plus sixty
seconds. Normal exceptions release it. A hard process crash can leave it held
until that expiry; a busy retry fails visibly and may reach the failure queue.
Replay that event after the lease expires, within an hour of its scheduled
time: the worker refuses a daily event older than that as stale. After the
hour, run the day with a manual event that carries no scheduled time,
`{"kind": "manual"}`, while it is still that day in the contract's timezone.
On a later day, recover it with `resume_day` if the listing below shows it
unfinished. Never remove an unexpired lease to start a second worker. This
works on accounts whose low Lambda concurrency quota cannot support reserved
concurrency.

Send every manual event in this section as a synchronous invocation, from a
client that waits longer than the function's timeout and makes one attempt,
as `deploy.py` does. Lambda delivers a failed asynchronous invocation again,
and a client that times out can send the event again. The manual events here
carry no scheduled time, so the worker cannot refuse a second delivery as
stale: one that arrives after the day was abandoned can run that day.

If a normal cycle finds any other unfinished day, it fails visibly and names
that day before fetching new inputs or starting model work. This also blocks
a delayed invocation whose clock falls before an unfinished cycle. It does
not drain older work automatically. Same-day retries still use the saved
inputs and paid-step checkpoints.

The worker records its latest started cycle day in
`snapshots/cycle-status.json`. Ordinary runs for an older day are refused
before reading that day's snapshot or doing feed/model work. A manual
`resume_day` can still recover an older saved snapshot after newer unfinished
work is resolved, and does not move the recorded day backwards. Existing
status files without `latest_day` remain readable: unfinished days provide a
lower bound, while an empty legacy status has unknown completed-day history.
The worker does not reconstruct that history from story seen dates or saved
snapshots, so an old completed day cannot be ordered until new bookkeeping
records a day.

To recover a named day, invoke the worker manually with this event, replacing
the date with the saved cycle day in the contract's timezone:

```json
{"kind": "manual", "resume_day": "2026-11-03"}
```

Recovery holds the same lease and requires that day's existing snapshot to
match the deployed contract and release. It uses the original capture time and
ledger, reuses saved paid results, and stores drafts and reports under the
original day. Repeating recovery is safe: draft keys remain stable, and each
attempt gets its own run report. Missing or malformed snapshots, a missing
ledger for a nonempty snapshot, and incompatible contract or release hashes
stop before model work. Saved publication dates must be null or ISO timestamps
with a timezone. Daily and probe events cannot set `resume_day`.

A stopped cycle names only the first unfinished day. To see every one, and
what each holds, before recovering or giving one up, invoke the worker
manually with:

```json
{"kind": "manual", "list_unfinished": true}
```

For each unfinished day the listing gives the number of saved stories, the
model steps the ledger holds for that day, the drafts already stored, and how
the day's snapshot stands: `current` when it matches the deployed contract and
release, `other contract or release`, `missing`, or `unreadable` when recovery
would refuse it for its shape, such as a damaged story row or a capture time
on another day. The listing reads a snapshot with the same checks recovery
uses. Recovery requires `current`, and can still refuse such a day for changed
seen dates, for a saved story that has since gained an issue record from an
earlier day, for a missing `state.json`, or while a newer day is unfinished.
The worker files no issue, so such a record comes only from a `state.json`
restored or edited after the day was saved; the run would drop that story and
report the day as done. A
snapshot that is missing or
unreadable is reported for its day and does not stop the listing; a read the
store fails does stop it, so try again. The listing writes nothing and makes
no model call. It holds the lease, so it fails while a cycle is running rather
than showing that cycle's day as unfinished.

When a day cannot be recovered, or is not worth recovering, give it up with:

```json
{"kind": "manual", "abandon_day": "2026-11-03"}
```

The worker accepts this only for a day the listing shows as unfinished. It
holds the lease, fetches nothing and makes no model call. It stores a run
report under that day with status `abandoned`, the request id and the same
summary the listing gives, then clears the day's marker so later cycles run.
If the report cannot be stored, the day stays unfinished. The day's saved
stories are recorded as seen under that day, so the seen rule keeps them out
of the following days for as long as the contract's `skip_seen_days` keeps any
seen story out. A story whose earlier seen date had expired has that date
moved up to the abandoned day. A later date is kept, and so is an earlier date
that has not expired: recovery refuses the day for such a date, and abandoning
does not change that. The day's ledger,
snapshot and stored drafts are left as they are. Where the snapshot is
missing, or its stories' ids cannot be read, the stories cannot be recorded as
seen, and the report shows the snapshot's state. Where `state.json` is missing
they are not recorded either: abandoning does not create one, so recovery
still refuses that day for its missing ledger. With several unfinished days,
abandon the newest first, the same order recovery takes.

A day may be abandoned while it could still be recovered, so read the listing
first. Abandoning removes the block and nothing else: what the listing shows
as paid and not delivered stays in the store, undelivered. While the day's
snapshot still matches the deployed contract and release, `resume_day` for
that day can undo the abandon and deliver it. Recovery can still refuse the
day for changed seen dates, for an issue record a saved story has since
gained from an earlier day, for a missing `state.json`, or while a newer day
is unfinished. Once the release has changed, recovery refuses the day, and
that work is lost unless the earlier release is deployed again. That is the
usual case: a day left unfinished by a release that has since been replaced,
where abandoning it is the supported way past.

An abandoned day can run again while its saved snapshot still matches the
deployed contract and release. Besides `resume_day`, a normal cycle that
starts later on that same day can run it, and so can a retry of that
morning's scheduled event, which can arrive up to an hour after it. A seen
date abandoning kept because it had not expired stops them: each is refused
for changed seen dates, as recovery was. An issue record a saved story has
since gained from an earlier day stops them the same way. Where a day can
still run, abandon it only once none of its retries can still start, an hour
after its scheduled time. Pausing the schedule first does not replace that
wait: it stops later mornings, and is not known to cancel a retry already
queued. Once the contract or release has changed, a cycle on that same day
does not run the saved day: it stops, naming the snapshot as belonging to a
different contract or release, and the next day's cycle runs as usual. A day
whose snapshot is missing is tied to no release: a cycle later on that same
day fetches the feeds and runs it again, under either release. An older day
that is still unfinished stops each of these normal cycles first, as it stops
any other.

Daily and probe events can neither list nor abandon, and one event carries
only one of `resume_day`, `abandon_day` and `list_unfinished`.

Complete any newer unfinished day before replaying an earlier saved day. If
changed seen dates would exclude stories from a saved snapshot, the worker
stops before model work and leaves durable data unchanged. This check also
applies to legacy checkpoints with no status marker. Inspect the saved ledger,
snapshot and state versions to restore consistent seen dates before recovery,
or abandon the day as above; do not clear a status marker by hand.

Existing `state.json` files keep their schema and remain loadable. The new
status object cannot identify unfinished work that began before this status
bookkeeping was installed. For that work, inspect the saved snapshots, ledger,
run reports and draft queue; absence of a new status marker does not prove
completion. A known saved day can still be recovered explicitly.

Restore a known-good version of `state.json` only after pausing the schedule,
waiting until an hour after the failed run's scheduled time so that none of
its retries can still start, and inspecting the failed run. A retry that
started just inside the hour can run past it, for up to the function's
timeout. Retain the current version as recovery evidence, validate the
restored JSON, and use its current ETag when replacing it. Re-run staging
before reactivation.

A day's snapshot is tied to its contract and release hashes. Changing a
persona, threshold, model or release after it ran that day stops the worker
instead of silently reusing stale decisions or repeating paid work. Deploy a
new version after completing or abandoning unfinished days and before the
next morning, or test it in a separate staging stack. The standard Lambda
invocation limit is 15 minutes; completed steps persist, and the worker
declines to start a model request when its remaining time is insufficient for
the configured request/retry budget.

There is no exactly-once billing guarantee: a provider may complete a request
just before a process or network failure prevents its checkpoint. Previously
saved results are reused. Cross-publisher event grouping and published-position
history are still absent; retain human review during the pilot.

## Trust boundaries

```mermaid
flowchart LR
  accTitle: Opinion gallery trust boundaries on AWS
  accDescr: RSS publishers on the internet send untrusted story text to a Lambda worker in AWS. A morning schedule starts the worker. The worker calls the configured Bedrock model, whose output is also untrusted, and writes to private snapshots and checkpoints, a DynamoDB worker lease, a private draft queue, and logs with a failure queue. An authenticated human reviewer reads the draft queue.
  subgraph Internet
    Feeds[RSS publishers]
  end
  subgraph AWS
    Clock[Morning schedule] --> Worker[Lambda worker]
    Worker --> Model[Configured Bedrock model]
    Worker --> Store[(Private snapshots and checkpoints)]
    Worker --> Lease[(DynamoDB worker lease)]
    Worker --> Queue[(Private draft queue)]
    Worker --> Errors[Logs and failure queue]
  end
  subgraph Human
    Reviewer[Authenticated reviewer]
  end
  Feeds -->|untrusted story text| Worker
  Model -->|untrusted model output| Worker
  Queue --> Reviewer
```

| Threat | Boundary / class | Impact | Mitigation and remaining limit | Owner |
|---|---|---|---|---|
| Feed or model text forges instructions | Internet/model to worker; spoofing, tampering | Reputation | Existing fences, JSON validation, editorial check and private human review. A model check is not an independent fact check. | Reviewer |
| Wrong account or ambient personal credentials | Operator to AWS; privilege escalation | Cross-org access | Explicit approved profile and expected-account check. Missing credentials stop execution. | Deployer |
| State loss or overlapping runs repeat work | Worker to store; tampering, denial of service | Cost and duplicate output | Versioned checkpoints, conditional writes, a duration-bounded worker lease, stable queue keys. A completed but uncheckpointed model call may be repeated. | Operator |
| Retry sees different news or stale policy | Release/feed to worker; tampering, repudiation | Missed or inconsistent decisions | Frozen morning snapshot and contract/release hashes. Same-day changes require an explicit release plan. | Deployer |
| Draft or context becomes public | Worker to storage; information disclosure | Confidentiality | Private encrypted buckets, public-access blocks, narrow role. No automatic publishing or messaging path. | Deployer |
| Failed processing looks like silence | Worker to reviewer; repudiation | Missed monitoring | Failure status, CloudWatch error alarm and private failure queue. Healthy quiet runs have a report. | Operator |

The tests cover the worker's refusals (stale state, corrupt state, the lease, a
changed release, an unfinishable model call), its recovery when a retry
completes the work, its listing and abandoning of unfinished days, the
packager's contract filter, its refusal of symlinks and
its hash-pinned install, and the deploy account and profile checks.

Two things only a staging run under the approved account proves:
- `stage`'s readback of the release bucket's privacy;
- cloud permissions and the deployed runtime.
