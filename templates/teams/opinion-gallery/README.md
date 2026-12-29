# Opinion gallery

Four or five AI personas read a news feed on an org's behalf. They stay quiet
by default, write a draft in their own voice when one has a strong opinion,
debate once when two or more flag the same story, and hand everything to a
person. It never posts to the org's own channels — but note that opening a
GitHub Issue is itself a write to a third party, and it happens automatically
with no human gate, so on a public repo an unreviewed draft is visible to
anyone the moment it is written. Set `output.github.repo` to `""` or leave its
YAML value empty to disable issues even when the workflow supplies a
repository, or pass `--report-only` to avoid all writes.

The shape borrows from two places: the human-written reviewer contracts in
[agent-review-crew](https://github.com/kbennett2000/agent-review-crew) and the
persona files in [brickfeed-news](https://github.com/kbennett2000/brickfeed-news).
The difference is the register. Brickfeed is satire; this is professional
commentary an org puts its name to after a person has read it.

**STATUS: private pilot.** A persona written before a week of real feed is a
guess. Keep the queue private and review a week of actual inputs before
enabling external delivery.

## Vocabulary

A **skill** (`skills/`) is a procedure: load it and follow the steps. An
**agent template** (`templates/agents/`) is a reviewer's point of view aimed at
code; it runs inside Claude Code and inherits the house rules from `rules/`. A
**persona** is a public voice aimed at the news; it runs in its own runtime
and inherits nothing but `guardrails.md`. The word "profile" names a
repository setting elsewhere in this repo, so the gallery does not use it.

A **contract** is everything the gallery reads about one org. People write
all of it. **Stance** is a persona's 0 to 5 judgement of one story: 0 silent
or declined, 1 to 2 noticed, 3 relevant without a settled opinion, 4 a
well-founded opinion, and 5 an exceptional reason to speak now. New contracts
set `draft_threshold: 5`. Existing contracts explicitly set to 4 still draft
at 4; copying the new code does not change that setting.
New contracts also set `editorial_gate: true`: a separate model call must
confirm lane, materiality, factual support and added value before a candidate
can become a draft. A failed or negative check prevents drafting. Existing
contracts that omit this key retain their previous single-call triage.

**Direction** is which way a stance of 4 or 5 points: `agrees` when the
persona is for the action, decision or claim the item is about, `objects` when
it is against it, and `mixed` when both. It is not for or against the report:
a persona that sides with a sceptical write-up of a vendor's claim `objects`.
Stance alone does not say, because strong agreement earns a
5 as readily as strong objection. It appears in the stance table, in the
`bench` lines, in `triage --json`, in each triage row of the AWS worker's run
report and in a draft's frontmatter (`direction`, or `directions` by persona
on a two-views piece). A dash in the table and the
`bench` lines, or `null` elsewhere, means unknown: the stance is below 4, the
model left the word out or wrote something other than the three words, or the
row was cached before the gallery asked. The direction is the model's label
for its own triage reason; nothing checks the finished draft against it.
A same-day rerun that selects a story the earlier run did not have triages
again and keeps the drafts already written, so the table can then show a stance, reason or
direction that differs from the one in a draft's frontmatter.

**Flagged** means the stance reached the threshold; **admitted** means gets a
draft after the cap and editorial check.

## A contract

```text
contracts/<org>/
  config.yml            feeds, provider, thresholds, delivery, who reviews
  shared.md             the org brief every persona reads
  guardrails.md         fixed; prepended to every prompt; hashed by the runtime
  personas/<name>/
    persona.md          who is speaking, what it cares about, what it never does
    knowledge/*.md      optional material only this persona reads, as data
                        fenced under its file name; rules go in persona.md
```

The pattern lives here; the instances live in the org's own repo. Two
contracts ship: `starter`, with every blank written `<< like this >>` and an
italic note under each, and `emergentlabs`, a worked example built only from
facts already public in `brand/`. See `docs/publication-boundary.md`: a real
org's feed URLs, reviewers and private knowledge never go in this repository.
This pack's `.gitignore` excludes `*.local.md`, including
`knowledge/notes.local.md`, while the knowledge loader still reads these files.
The rule travels with the pack when you copy it into your own repository.

## The five personas

Each is a question the org's readers ask, not a job title. An org fills in
who, in its world, asks it.

| persona | the question | primary beat |
|---|---|---|
| operator | What does this change on Monday? | BUSINESS |
| skeptic | What is the claim, and what is the evidence? | SCIENCE |
| builder | Is this actually shippable, and by whom? | TECHNOLOGY |
| advocate | Who benefits, and who was not in the room? | CULTURE, LOCAL |
| strategist | Will this matter in five years? | POLICY |

Every persona file has the same sections, in the same order: who is speaking,
what it cares about, what makes it write, how it argues, what it does in a
debate, what it never lets through, and what is not its business. The last
one is the section that keeps a persona quiet, and in a good persona file it
is the longest. Personas do not restate the guardrails or the brief; a second
copy is free to drift.

## Quick start

1. Copy this directory into your repo, for example as `opinion-gallery/`.
2. Copy `contracts/starter` to `contracts/<org>`. Fill `shared.md` first,
   `config.yml` second, then one persona. Leave the others `enabled: false`.
3. Put the key in your environment under the name `provider.api_key_env`
   gives. `.env.example` lists the usual names; copy it to `.env` and fill it.
4. Check, then run without writing anything:

```sh
uv run opinion-gallery check --contract contracts/<org>
uv run opinion-gallery run   --contract contracts/<org> --report-only
```

5. Read a week of flags. Adjust section weights and `draft_threshold`. Then
   drop `--report-only`. Add the second persona only once the first is quiet
   on the right days.

Drafts go to `drafts/` and the run state to `.state.json`, both relative to
the directory the gallery runs in. Before 2026-11-30 both paths were prefixed
with `opinion-gallery/`, which nested them one level deeper when run from
inside `opinion-gallery/`.

An existing deployment's paths move in either of two cases:
- you change a contract that still names the old paths;
- its contract omits `run.state_file` or `output.drafts_dir`, because the
  defaults moved too, so upgrading the code is enough.

Before the first run under the new paths:

- Move the old `.state.json` to the new path, with `git mv` if it is
  committed. On Actions that is
  `git mv opinion-gallery/opinion-gallery/.state.json opinion-gallery/.state.json`.
  The state is what stops a rerun repeating the day's paid calls. A run that
  cannot find it judges and drafts the day again, and re-selects stories it
  already judged within `skip_seen_days`.
- On GitHub Actions, change the `for staged in …` line in your copied
  workflow in the same commit, so that it names the contract's
  `run.state_file` and `output.drafts_dir`. Under the defaults that is
  `.state.json drafts`. If that line and the contract disagree, the commit
  step skips what it cannot find and still passes, losing the state or the
  drafts.

`opinion-gallery bench --persona skeptic --stories fixtures/stories.json` triages one
persona against a fixed story set and prints its stances, directions and reasons, for
tuning a persona file without a live feed.

## Calibrate the silence before scheduling

Treat each persona's values, professional principles and exclusions as the
source of its judgement. A 5 needs a material event in its lane, strong
alignment or disagreement with a specific principle, evidence in the supplied
item, and a useful consequence or insight beyond a recap. Both agreement and
disagreement qualify. Importance alone does not. No persona owes the feed a
comment, and an entire quiet day is a successful result.

`evaluate` measures that gate against human labels. It calls the same triage
code as a real run, before the daily draft cap, without fetching feeds,
drafting, debating, touching state or opening issues:

```sh
uv run --locked --extra anthropic opinion-gallery evaluate \
  --contract contracts/<org> --cases fixtures/strong-opinion-cases.json --json
```

The included twelve calibration stories and eight held-back stories
(`fixtures/strong-opinion-holdout.json`) are **synthetic**, with proposed labels for
Emergent Labs' operator, builder and skeptic. They are a starting rubric to
review, not observations of real news or owner-approved positions. Each case
contains a `story` in the same shape as `fetch --json`, an `expected` mapping
from persona name to a boolean (qualifies to speak or stays silent), and a
human `rationale`. Every case must label the same enabled personas. Labels and
rationales are never sent to the model.

The result distinguishes unnecessary comments, missed important stories,
correct comments, correct silences and errors. Exit 1 means a mismatch or an
unrated story; exit 2 means invalid setup. No comments gives undefined
precision, not a perfect score. A fake provider only tests the plumbing.
Passing a fixed case set does not establish the quality of a live model.
An omitted story is a triage failure, not a silent judgement. The same call asks
once more for a complete answer, and only a second incomplete answer fails that
persona's triage; older cached "not rated" rows are rejected and rejudged.
When the editorial gate is enabled, evaluation checks every threshold-reaching
candidate, before the daily cap. A real run checks only its capped candidates;
a veto does not cause it to hunt for a replacement to fill a quota. This is
a separate prompt, not an independent model or a fact-verification service.

For the first pilot, enable operator, builder and skeptic, set the threshold
to 5 and the draft cap to one per persona, and leave debate off until their
independent selections are useful. Keep `output.github.repo` empty and run
`run --no-issues` into a private drafts directory. This saves state and lets a
reviewer inspect qualifying pieces without opening third-party issues.
`--report-only` is for an attended preview: it saves no state and repeats paid
calls on rerun. Neither mode sends an announcement to a team or public channel.

For seven mornings, save the feed snapshot and label a sample before reading
the model's choices. Include quiet days, borderline relevance, insufficient
evidence, strong agreement, strong disagreement and hostile feed instructions.
Hold back some labelled stories while tuning. Re-run the held-back set after
changing a persona or model, and review live false positives individually.
Precision matters most for this use case; missed strong stories still need
tracking so permanent silence cannot win by default.

## What a rerun repeats

A same-input rerun on the same day reuses completed steps. A local run that
selects new stories rejudges triage; a scheduler that freezes the morning's
stories (see below) reuses them on retry. Every step is recorded against a key.
`--force` discards today's recorded work so the gallery judges and writes again.
A story counts as seen once every enabled persona has judged it, or once a piece
about it is published. After a failed triage, the day's other stories are offered
again on the next run rather than skipped unjudged.
Use `bench` or `evaluate` for same-day tuning, or explicitly use `--force`:
editing a persona or threshold does not invalidate work already recorded today.

It never discards an issue it already opened. A model call costs tokens and can
be repeated; an issue on someone's tracker cannot, because a second one is a
duplicate for everyone but us. So a forced run rewrites the draft on disk and
leaves the existing issue pointing at the story, rather than filing it twice.
Each record says which kind it is, so this does not depend on how a key is
spelled.

The same holds across days. A story with an issue from an earlier day is not
selected again, even after its seen date expires, so it costs no model call and
cannot be filed twice. Only a filed issue does this: a piece written to disk with
issues off leaves the story under the ordinary `skip_seen_days` window.

## Model providers

The same personas, prompts, threshold and local JSON validation apply to all
providers. Choose a model by its measured behaviour on the labelled cases and
live mornings. A larger model is not automatically more selective, and a
smaller one is not useful if it only achieves silence by missing everything.

`provider.kind: bedrock` uses AWS Converse (`uv sync --extra bedrock`). It can
run open-weight models without a separate model API key. For example:

```yaml
provider:
  kind: bedrock
  model: qwen.qwen3-32b-v1:0
  region: us-west-2
  profile: org-sandbox          # your explicit local AWS profile
  api_key_env: ""              # Converse uses AWS identity, not a model key
  timeout_s: 120
  max_tokens:
    triage: 12000
    qualify: 12000
    draft: 12000
    debate: 12000
```

On AWS, remove `profile` and give the worker an IAM role with access to the
chosen model. Locally, name the intended org's profile: preflight refuses an
empty `profile` unless `AWS_EXECUTION_ENV` says the run is on AWS compute, so an
absent setting cannot silently route to a personal login. Model and regional availability do
not prove invocation access; test a call with that identity. Converse models
can differ in system-prompt support and output limits. The adapter reports
blocked or truncated output as a failure, and `evaluate --json` includes
Bedrock token usage, elapsed time and prompt/case hashes. Native structured
output is not assumed: the same schema is requested in text and validated
locally, with one retry on malformed JSON.

AWS also offers an
[OpenAI-compatible Chat Completions endpoint](https://docs.aws.amazon.com/bedrock/latest/userguide/inference-chat-completions.html).
That can use `kind: openai` with a Bedrock API key; the native adapter above
lets an AWS worker use its IAM role instead.

`provider.kind: openai` speaks the OpenAI chat-completions shape, which is what
Ollama, LM Studio, vLLM, OpenRouter, Groq and xAI also serve. Point `base_url`
at the endpoint and `model` at the model. For a local Ollama:

```yaml
provider:
  kind: openai
  base_url: http://localhost:11434/v1
  model: llama3.1
  api_key_env: ""               # a local endpoint needs no key
```

`provider.kind: anthropic` uses the Anthropic SDK (`uv sync --extra
anthropic`). Leave `api_key_env` empty there and the SDK resolves credentials
itself, so an `ant auth login` profile works and no key file is needed. Name a
variable instead and it must be set, or the run stops before any call.
`provider.kind: fake` replays `fixtures/fake_replies.json` and is what the
tests use.

Small local models sometimes fail the triage JSON. Lower `feed.max_stories`
first. A failed persona is logged and skipped; the run continues.

## Adapting it

Three deltas, each a change to `config.yml` and `shared.md` plus which
personas flip `enabled`. The code does not change.

**A pet-supplement shop.** Enable operator, skeptic, advocate. Disable builder;
leave strategist off until there is a reason. Weight SCIENCE up for skeptic and
operator (ingredient studies, regulatory notices). "Topics the org never
comments on" gains the health of any named animal and specific competitor
products; a recall the org is party to goes under "already being dealt with".
The skeptic's org-specific hard line: never evaluate a product in the org's
own category. The advocate's readers are pet owners, so its "who pays" is
pricing, subscription terms and returns.

**A VC firm.** Enable strategist, skeptic, builder, operator (its readers are
founders). Disable advocate. Weight BUSINESS and TECHNOLOGY up, LOCAL to 0.
"Never comments on" gains portfolio companies, any named company's fundraise
or valuation, and market direction. Fill "how the org makes money" carefully:
every story about a sector the firm invests in is a possible commercial
interest, and the personas need to say so in their reason.

**A city-level org.** Enable advocate (residents), operator (service
delivery), strategist (planning horizon), skeptic (cost projections). Disable
builder. LOCAL 3 for every enabled persona. "Never comments on" gains
elections and candidates, individual residents, active legal matters and
personnel. "Words it uses and does not": residents, not citizens or users.
Point "Voice" at the city's plain-language guide if it has one.

## Running it on a schedule

`scheduling/github-actions.yml` runs weekday mornings on a GitHub runner,
commits the drafts and state, and opens issues with the runner's own token.
`scheduling/crontab.example` is the same for a machine you own. Both are
copies to adapt, not files the runtime reads.

The Actions workflow sets `OPINION_GALLERY_GITHUB_REPO` to its repository.
An explicit `repo: ""` or bare `repo:` (YAML null) in the contract disables
issues even with that variable set. The starter placeholder or an omitted
setting lets the environment supply the repository; the variable also
overrides a named repository.

The package depends on no cloud. A scheduler for a particular platform lives
under `scheduling/<platform>/` and calls `run_cycle` with what that platform
can guarantee:

- `state_store`: a `State` whose `save()` writes where the scheduler keeps
  durable state. The default is the local `run.state_file`, replaced atomically.
- `input_stories`: the morning's stories, fetched and selected once and kept,
  so a retry judges the same inputs rather than whatever the feeds say an hour
  later. The run cycle keeps their order and does not apply the lookback or
  the cap again, so the scheduler owes those. It drops only a story the state
  records as judged on an earlier day, or as having an issue filed on an
  earlier day. A scheduler that caps with `feeds.select` passes it `filed`,
  the set `Ledger.filed_on_an_earlier_day()` returns, so a filed story does not
  take a slot. That holds for one that never files too: a state seeded from a
  gallery that did can hold issue records (#655).
- one writer at a time. Atomic replacement of a local state file is not a
  process lock, so a scheduler that can overlap runs brings its own lease.

`scheduling/aws/` is one such scheduler, and optional: the
[AWS deployment](scheduling/aws/README.md) uses EventBridge Scheduler, Lambda
and private S3 snapshots, checkpoints and drafts, with a DynamoDB lease. It
starts disabled and verifies a real cycle and zero-call replay before
activation. It requires an explicitly approved AWS profile; the deployed
worker uses its task role. Its worker module lives in `scheduling/aws/`, and
the package never imports it.
For a cycle that outgrows Lambda's invocation limit, consider a scheduled ECS
task. An existing EC2 host can use the cron example, with persistent local
state and a single writer.

A cycle uses one triage call per enabled persona, one editorial check per
capped candidate when enabled, one draft per admitted candidate, and for
each debated story one call per participant plus at most one merge call.
Provider retries and malformed-JSON retries can add calls. Any feed or step
failure makes the CLI exit 1, including a failed check on a day with no drafts.

## What it never does

Posts to the org's own channels. Fetches a link. Writes about a tragedy.
Names a private individual.
Gives medical, veterinary, legal or financial advice. Claims the org's
position. Writes about the org's own live problem. Runs without a reviewer
named in `config.yml`. Runs with an edited `guardrails.md` unless
`guardrails.modified: true` says so out loud. Ships a real org's contract in
this repository.

## Known limits

A story is identified by its canonical link, so the same event from two
outlets is two stories and two personas only debate when they flag the same
link. Section labels come from the model, against the closed list in
`config.yml`. One debate round, by design. A score of 5 is a model judgement,
not an independent fact check. Feed summaries alone may be insufficient;
missing evidence should keep a story below the threshold. There is no
semantic event deduplication or published-position history. Local runs have
no process lock, and a corrupt local state file is treated as absent, which
can repeat work. The AWS scheduler uses a duration-bounded lease and conditional
durable checkpoints; corrupt cloud state stops the run instead of resetting it.
