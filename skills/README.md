# Skills

Procedures a coding agent follows for a particular kind of work: how to review
a payment flow, how to audit a page's machine-readable layer, how to debug
something that only fails sometimes. Each is a directory with a `SKILL.md`
(the procedure) and sometimes `references/` (templates, checklists) and
`scripts/` (deterministic extraction the agent should not do by eye). They
load into Claude Code and Codex.

They grew out of one engineer's consulting practice — websites and storefronts,
a regulated gaming backend, technical due diligence — and they are opinionated
about method rather than about stack. Where a skill leans on something that
exists only in this practice, the section near the end says so.

## Using one skill without the rest

Copy the directory. Claude Code reads `~/.claude/skills/<name>/SKILL.md`;
Codex reads `~/.codex/skills/<name>/SKILL.md`. Nothing else in this repository
is required, and a skill that names another one works without it — the link
is a suggestion, not an import. A relative link in a `SKILL.md` stays inside
`skills/` and `vendor/`, which is all a skills install copies;
`bin/lint-skills.sh` fails on one that resolves anywhere else, including one
written as an example in a code block or a code span.

```sh
git clone https://github.com/jamesernet/agent-harness.git
cp -R agent-harness/skills/review-money-movement ~/.claude/skills/
```

Then describe the work in a session, or type `/review-money-movement`.

To install the set as versioned copies that survive moving this checkout, with
per-account selection and a drift check, use the harness: `./install.sh`, then
`bin/agent-harness doctor`. [`bundles.conf`](bundles.conf) decides which skills a
class of project gets; see the bundles section below.

## Start here

The five that get used most. The count is a grep over Claude Code's local
session logs for explicit skill loads, late August to early November 2026; the
logs are not published. audit-docs-drift arrived in September, so its count
covers a shorter window than the others.

| skill | invoke | reach for it when |
|---|---|---|
| [codebase-design](codebase-design/) | auto | you are about to design or reshape a module's interface and want the deep-module vocabulary applied consistently |
| [tdd](tdd/) | `/tdd` · auto | you want a feature built test-first without the trap of writing every test before any code |
| [review-product-ux](review-product-ux/) | `/review-product-ux` · auto | a running web product needs an interaction audit whose findings a client cannot wave away |
| [audit-docs-drift](audit-docs-drift/) | `/audit-docs-drift` · auto | the instruction docs an agent obeys may no longer match the tree |
| [improve-codebase-architecture](improve-codebase-architecture/) | `/improve-codebase-architecture` | you suspect shallow modules and want the candidates ranked and argued, not listed |

## How a skill triggers

`/name` means a person types it. "auto" means the agent may load it from the
trigger phrases in the skill's description, so how that description is worded
does most of the work of making a skill fire. Skills marked
`disable-model-invocation` are slash-only on purpose. For `triage`, `to-issues`,
`grab`, `start-a-session`, `review-merge-queue` and `setup-org-profile` the reason is that they write
to a tracker, start a branch or prepare a public page, and that should not happen because a sentence sounded like it;
`setup-skills`, `setup-harness`, `handoff`, `close-out` and `improve-codebase-architecture` are slash-only
because each is a deliberate session-level act rather than a reaction to a
phrase (`start-a-session` is both).

`disable-model-invocation` is a Claude Code key, and Codex does not read it.
Codex keeps a skill out of the model's list only when the skill ships
`agents/openai.yaml` with `policy.allow_implicit_invocation: false`, so every
slash-only skill carries that file beside its `SKILL.md`. `bin/lint-skills.sh`
fails when a skill has one without the other.

A skill directory holds one `SKILL.md`. Codex 0.177.0 listed a second one, a
level further down, as a skill of its own, and the sidecar at the top did not
hide it, so `bin/lint-skills.sh` fails on one at any depth. A skill that ships
a template for another repository gives that file another name.

The lint reads each side in one spelling and compares bytes. The frontmatter
may mention the key on one line only, written exactly
`disable-model-invocation: true` or `disable-model-invocation: false`. A
sidecar that mentions `allow_implicit_invocation` must be exactly the two
lines `policy:` and `  allow_implicit_invocation: false`, with no comment,
blank line or trailing space. Codex drops a sidecar it cannot read without a
message and then offers the skill, and a stray byte inside a comment is
enough, so the lint refuses every other spelling instead of guessing which
ones Codex or Claude Code accepts. It does not see a key spelled with a YAML
escape.

Six skills pin an `effort` level. It is an override, not a floor: the skill
runs at that level whatever the session is set to, up or down. `threat-model`,
`tech-due-diligence`, `review-money-movement`, `review-shopify-storefront`
and `orchestrate` pin `xhigh`; `site-visual-baseline` pins `medium`, deliberately
cheaper than most sessions. Two name a managed subagent for their fan-out work so the model
and turn budget of that work has a default that travels with the skill:
`review-prose` and `improve-codebase-architecture`. The agents live in
[`../agents/`](../agents/README.md).

## The catalogue

Each row says what the skill focuses on and what it adds over asking the model
cold. If the second column reads as nothing, the skill should not exist.

### Design and engineering

For any codebase. The design skills share a vocabulary; repo-knowledge builds
the source-backed library, and audit-docs-drift checks the docs the others read.

| skill | invoke | focus | what it adds |
|---|---|---|---|
| [codebase-design](codebase-design/) | auto | deep modules: module, interface, seam, adapter, depth, leverage, locality | the deletion test and "the interface is the test surface"; one language every other design skill reuses; supporting [DEEPENING](codebase-design/DEEPENING.md), [DESIGN-IT-TWICE](codebase-design/DESIGN-IT-TWICE.md) |
| [tdd](tdd/) | `/tdd` · auto | red/green in vertical slices | forbids writing all tests first; refactor candidates inline; records scenarios where the repo keeps a matrix; supporting [tests](tdd/tests.md), [mocking](tdd/mocking.md) |
| [improve-codebase-architecture](improve-codebase-architecture/) | `/improve-codebase-architecture` | scan for shallow modules, report, interview you on the chosen one | before/after diagrams per candidate, ADR-conflict awareness, a top recommendation rather than a list; supporting [HTML-REPORT](improve-codebase-architecture/HTML-REPORT.md) |
| [domain-modeling](domain-modeling/) | `/domain-modeling` · auto | glossary and ADRs maintained as decisions land | the three-part ADR gate (hard to reverse, surprising, a real trade-off) keeps ADRs rare; flat, multi-context and OKF layouts; supporting [ADR-FORMAT](domain-modeling/ADR-FORMAT.md), [CONTEXT-FORMAT](domain-modeling/CONTEXT-FORMAT.md), [OKF-FORMAT](domain-modeling/OKF-FORMAT.md) |
| [repo-knowledge](repo-knowledge/) | `/repo-knowledge` · auto | source-backed OKF libraries across industry, business, customers, platform and operations | primary-source research, explicit knowledge gaps and source authority, progressive indexes, pinned portable OKF checks; supporting [authoring profile](repo-knowledge/references/authoring-profile.md) |
| [interview-me](interview-me/) | `/interview-me` · auto | one question at a time, each with a recommended answer | the primitive that `grab`, `triage` and the architecture review rely on; "with docs" records the answers as ADRs |
| [diagnose-bugs](diagnose-bugs/) | `/diagnose-bugs` · auto | hard, flaky and performance bugs | no hypothesis until a fast, deterministic, red-capable command exists; then minimise, rank falsifiable hypotheses, instrument with tagged logs, fix with a regression test |
| [audit-docs-drift](audit-docs-drift/) | `/audit-docs-drift` · auto | AGENTS.md, CLAUDE.md, README against the tree | a seven-stage resolver before anything is called broken, so the report is trusted; supporting [reference-taxonomy](audit-docs-drift/references/reference-taxonomy.md), [report-template](audit-docs-drift/references/report-template.md), [extract-refs.py](audit-docs-drift/scripts/extract-refs.py) |
| [get-second-opinion](get-second-opinion/) | `/get-second-opinion` · auto | an independent read of a diff, design or diagnosis from the other coding agent on the machine (Codex from Claude Code, Claude Code from Codex, or Grok or Gemini when the user names it) | read-only by construction for Codex in its read-only sandbox and Claude in plan mode; Grok runs in its read-only sandbox, which still allows writes under `/tmp` and `~/.grok/`, so the skill refuses a repository under `/tmp` and withholds the answer if the checkout changes; those three each checked against a write attempt; Gemini gets one API call with no tools, so it can read only what the brief sends, and the script stops where the work context forbids code egress; a brief without the caller's conclusion, so the answer is not anchored; reports agreement and disagreement by name rather than merging them |
| [delegate-to-other-agent](delegate-to-other-agent/) | `/delegate-to-other-agent` · auto | one slice of a claimed ticket handed to the other coding agent on the machine, or to a Codex child on a local model with `--local`, through `agent-harness delegate` | the child runs in a worktree of its own, sandboxed from the network and the repository's `.git`, with no tools that act outside its sandbox, and may not delegate again; it refuses repositories with submodules; afterwards the helper fails the child if it touched the `.git` pointer or the git config, staged anything or moved the branch, and checks its report against a schema; its work comes back as a patch that you read, apply in your own worktree, and commit and publish under your own gates, running nothing in the child's worktree |

### Intake pipeline

Session start → issue → triage → slices → worktree → implementation → review → handoff.
These skills are slash-only except `orchestrate`, which also loads implicitly.
Run `/setup-skills` once per repo; the others read the `docs/agents/*.md` it
writes, so they never hardcode where a repo keeps its tracker, labels or briefs.

| skill | invoke | focus | what it adds |
|---|---|---|---|
| [setup-skills](setup-skills/) | `/setup-skills` | per-repo config: tracker, label vocabulary, domain-doc layout, where briefs and handoffs go, worktree helper, merge proof | reports what the repo already answers instead of asking cold; refuses to recreate a briefs directory a repo has retired |
| [setup-harness](setup-harness/) | `/setup-harness` | private adopter setup: tools, accounts, routing, bundles and repository profiles | prepares reviewed native configuration and a setup note; activation stays separate |
| [triage](triage/) | `/triage` | issue and PR state machine | verifies the claim before the interview; writes agent-ready briefs; keeps a knowledge base of rejected requests; supporting [AGENT-BRIEF](triage/AGENT-BRIEF.md), [OUT-OF-SCOPE](triage/OUT-OF-SCOPE.md) |
| [to-issues](to-issues/) | `/to-issues` | a plan into tracer-bullet vertical-slice issues | writes the parent PRD issue from the conversation first when none exists, without interviewing |
| [orchestrate](orchestrate/) | `/orchestrate` · auto | plan coordination from a parent issue ledger | one durable comment, active-holder resumption, reports instead of transcripts, and the handoff to a fresh main-session orchestrator; the sole procedure for its duties and limits |
| [grab](grab/) | `/grab` | issue → worktree → brief → implement → handoff in one motion | built for several sessions in parallel; verifies each acceptance criterion with evidence, not claims; signs its claim, PR body and comments with an `Agent:` line; before any merge it re-reads the comments, and under a merge hold or an open DO-NOT-MERGE it shows the owner and waits for a yes |
| [handoff](handoff/) | `/handoff` | compact the session for the next agent | puts the handoff where this repo keeps them, which differs per repo; redacts; points at artifacts rather than copying them |
| [close-out](close-out/) | `/close-out` | inspect worktrees before sessions close | preserves authorized commits and ticket handoffs, lists what the current session learned that is recorded nowhere and proposes one home for each, exposes unknown session state, and leaves worktree/branch cleanup to its own workflow |
| [start-a-session](start-a-session/) | `/start-a-session` | open a session: stranded work, tracker, merge queue → at most three seams → one evidence-built question each, with a recommended answer → the skill each answer picks | the squash-merge-correct stranded-work proof via `worktree.sh status`; the merge queue read through review-merge-queue's own triage; each question names its evidence and its case against; a fan-out is a batch of sessions, never a batch inside one; supporting [SEAMS](start-a-session/SEAMS.md) |
| [review-merge-queue](review-merge-queue/) | `/review-merge-queue` | the open PRs: triage, then one fresh adversarial reviewer per reviewable PR, then the verdict | triages before spending — a conflicted, held or stacked PR needs something other than a review; keyed on the head SHA so a re-run costs nothing; the brief is the PR's own claims, not its diff; `mergePolicy` decides the ending; a DO-NOT-MERGE places a merge hold, and neither it nor any other held PR merges without the owner's yes given after seeing it; tells the author's session after each verdict with `agent-harness msg`; supporting [BRIEF](review-merge-queue/BRIEF.md) |

### Website audit

For anything people look at. Four measure, one compiles, one reviews the
words. `web-perf` (vendored, Cloudflare) is the performance leg and installs
with this bundle.

| skill | invoke | focus | what it adds |
|---|---|---|---|
| [site-visual-baseline](site-visual-baseline/) | `/site-visual-baseline` · auto | reproducible screenshot sets across viewports | URL-derived filenames so a later run lines up file-for-file; the settle sequence and the capture traps that silently produce wrong screenshots |
| [review-product-ux](review-product-ux/) | `/review-product-ux` · auto | browser-driven interaction audit | evidence labels on every finding, so it says whether it was observed, inferred or guessed, and never a silent downgrade from runtime testing; supporting [interaction-checklist](review-product-ux/references/interaction-checklist.md), [report-template](review-product-ux/references/report-template.md) |
| [audit-metadata](audit-metadata/) | `/audit-metadata` · auto | robots, canonical, AI-crawler posture, llms.txt, structured data | gates, not checklists: a noindex page gets no schema advice; supporting [decision-tree](audit-metadata/references/decision-tree.md), [schema-by-page-type](audit-metadata/references/schema-by-page-type.md), [report-template](audit-metadata/references/report-template.md), [inventory.py](audit-metadata/scripts/inventory.py) |
| [review-shopify-storefront](review-shopify-storefront/) | `/review-shopify-storefront` · auto | a store's money and offer logic | builds the discount register the store usually lacks and measures stacking at a real cart, which is how a dead code in a live email gets found; supporting [register-and-invariants](review-shopify-storefront/references/register-and-invariants.md), [report-template](review-shopify-storefront/references/report-template.md), [storefront-prices.sh](review-shopify-storefront/scripts/storefront-prices.sh) |
| [website-audit-package](website-audit-package/) | `/website-audit-package` · auto | one client deliverable from several audits | three-state finding labels (live, fixed awaiting publish, open) and a machine-written evidence layer nobody hand-edits |
| [review-prose](review-prose/) | `/review-prose` · auto | writing meant for an audience | three reviewers run independently — a technical editor, a plain-voice editor, the actual target reader — synthesised by agreement; only the reader notices when a piece is well built and still changes nothing |

### Security and compliance

For anything that holds user data or money, and for the diligence that
precedes an engagement.

| skill | invoke | focus | what it adds |
|---|---|---|---|
| [threat-model](threat-model/) | `/threat-model` · auto | one flow: data-flow diagram, trust boundaries, STRIDE, ranked mitigations | Mermaid with one subgraph per trust zone so the artifact diffs; "unmitigated and unaccepted is not an allowed state" |
| [review-data-privacy](review-data-privacy/) | `/review-data-privacy` · auto | PII inventory, retention and deletion paths, DSAR, processors, consent | "a policy document without a cron job is a finding"; treats prompts to AI vendors as data transfers |
| [tech-due-diligence](tech-due-diligence/) | `/tech-due-diligence` · auto | investor, M&A or situation-review pass | one skeleton, three audiences; findings memo and ranked risk register; separates "expensive to reverse" from "not how I would do it" |

### Payments and fintech

Additive on top of another bundle. Each is a rule set with a review procedure
and a test checklist.

| skill | invoke | focus | what it adds |
|---|---|---|---|
| [review-money-movement](review-money-movement/) | `/review-money-movement` · auto | a payment flow end to end | the state machine drawn first and every failure mode walked; carries two rule sets — [MONEY](review-money-movement/MONEY.md) (minor units, currency, rounding, allocation, FX) and [LEDGER](review-money-movement/LEDGER.md) (double-entry, immutability, derived balances, reconciliation) |
| [scope-pci-dss](scope-pci-dss/) | `/scope-pci-dss` · auto | cardholder-data flow, CDE, SAQ | "the goal is never pass PCI": shrink the environment until compliance is small |
| [review-kyc-aml](review-kyc-aml/) | `/review-kyc-aml` · auto | identity verification, screening, risk rating, monitoring, SAR workflow | traces one customer and one alert end to end; "screening at signup only" as the most common real finding |

### Media

Opt-in only, and the one family kept out of `all` because it bills per use. Needs a Gemini API key, and
the video path has no free tier.

| skill | invoke | focus | what it adds |
|---|---|---|---|
| [create-motion](create-motion/) | `/create-motion` · auto | short rendered video, longer videos storyboarded shot by shot, and code animations that ship inside a page | three paths behind one setup — Omni Flash renders mp4 with audio, a storyboard renders a plan of shots through the same gate and stitches them, Gemini 3.8 Flash writes self-contained HTML/CSS/SVG/Lottie; the effort goes into the brief and the review, and a render refuses until the price it will bill, seconds and resolution both, is confirmed back to it |

### Materials

For an organization that keeps approved files in a materials repo, as
`rules/materials-flow.md` describes.

| skill | invoke | focus | what it adds |
|---|---|---|---|
| [setup-org-profile](setup-org-profile/) | `/setup-org-profile` | a GitHub org's profile page, mastered in its materials repo and published to `.github` | surveys the org before asking, so a hand-published page is adopted as it is rather than rewritten; asks only the decisions the rule leaves open; copies the tested reference publish script and changes only its marked block; a scratch-tag dry run before anything is pushed |

## What depends on things outside this repository

Everything else is self-contained.

- **site-visual-baseline** uses a suitable project-supplied capture tool or
  Playwright for the crawl and contact sheet. Its settle sequence applies to
  either.
- **review-prose** reads the applicable author or organization voice guide
  supplied by the project or task. Keep personal voice and brand voice
  distinct; without the right guide reviewers can propose the wrong register.
- **tech-due-diligence** can use scoping and deliverable playbooks supplied by
  the project or engagement owner. The procedure stands without them.
- **review-shopify-storefront** hands the machine layer to Site Scan, another
  Emergent Labs tool. `audit-metadata` and `web-perf` cover the same ground.
- **setup-org-profile** needs `gh` with access to the org, and works in the
  org's materials repo; where there is none, it asks whether to create a
  minimal one. It also reads `rules/materials-flow.md` and
  `templates/org-profile/` from the harness, or from this repository when
  copied on its own.
- **The intake pipeline** assumes a tracker the `gh` or `glab` CLI can reach, or
  local markdown; `/setup-skills` asks which.
- **get-second-opinion** runs the other coding agent's CLI, or the Grok CLI or
  Google's Gemini API when the user names them. Grok and Gemini receive the
  code, so each stops where the work context forbids code egress and asks the
  user where it does not say; Gemini needs `GEMINI_API_KEY` and is billed per
  token.
- **create-motion** calls Google's Gemini API with `GEMINI_API_KEY`; its video
  path is paid.
- **delegate-to-other-agent** runs the other coding agent's CLI, or with
  `--local` a model server on this machine.
- **review-product-ux** drives a browser with whatever page-driving tool the
  agent has; in Claude Code, the Chrome extension.
- **repo-knowledge**'s optional validation kit needs PyYAML and a Markdown
  parser, installed in the repository's own Python environment.
- **web-perf** checks first for browser and trace tools such as the Chrome
  DevTools MCP server; without them it says which measurements it could not take.

## Bundles

A project should not see every skill. `bundles.conf` names the sets; the
harness resolves a selection for each Claude and Codex account and prunes only
owned skills outside that selection. Unmarked directories outside the selection
are preserved. Selected directories with matching installer hashes can be
adopted as managed copies or development links; see [comparison scope and ownership](../docs/operations.md#skills-and-provenance).
[Configuration and overrides](../docs/operations.md#skill-bundles) explain how
to persist a choice or use `--bundle` for one invocation.

| bundle | a project that is | adds |
|---|---|---|
| `default` | wants a small starting set | repo-knowledge, diagnose-bugs and tdd |
| `core` | any codebase | design and engineering, the intake pipeline, plus audit-metadata because every project here ships a page somewhere and tech-due-diligence because it is the owner's first deliverable on any engagement |
| `website` | something people look at | core + the website audit family + review-data-privacy + setup-org-profile |
| `webapp` | a website that holds user data | website + threat-model |
| `platform` | a backend other things depend on | core + threat-model, review-data-privacy |
| `fintech` | somewhere money moves (additive) | the payments and fintech family |
| `metered` | willing to spend on a third-party API (additive) | the motion family; `all` excludes these, so they arrive only when the bundle is named. Name it persistently — `git config --global llmctx.skillBundle webapp,metered` — because `--bundle` is one-shot and the next plain install returns to the configured selection or `default` |

`orchestrate` belongs to opt-in `core` and is also selected by `all`. The
[orchestrator agent](../agents/README.md#launch-the-orchestrator-as-the-main-session)
is installed independently by `agents install`; explicitly select `core` or
`all` before launching it so its preloaded skill is available. This does not
widen the three-skill `default` bundle.

Every skill in this directory must appear in at least one bundle;
`bin/lint-skills.sh` enforces it.

## Vendored

`../vendor/` holds one of Cloudflare's own skills, `web-perf`, pinned to an
upstream commit in `vendor.lock.json` and never edited here; it keeps its
upstream licence. It is vendored because the `website` bundle installs it into
Codex as well as Claude. The rest of Cloudflare's set was vendored for a
`cloudflare` bundle that nothing activated, and the Cloudflare plugin keeps the
full current set in `~/.claude/skills` on its own, so that bundle is gone
(issue #36).

## Naming a skill

Verb first, and name the outcome: `review-money-movement`, `audit-metadata`,
`create-motion`. No provider or model in the name, because a skill outlives the
provider it calls today; a platform may appear when it is the subject of the
work (`review-shopify-storefront`).

The rule applies to new skills. Ten existing ones were renamed to it in 2026-11
and are listed below. The rest keep the names people already type.

## Renamed

2026-11, to the rule above
([ADR-003](https://github.com/jamesernet/agent-harness/issues/159)). An
installed copy the harness owns is replaced on the next install. A copy made by
hand stays under its old name until you remove it.

| was | now |
|---|---|
| `gemini-motion` | `create-motion` |
| `data-privacy-review` | `review-data-privacy` |
| `kyc-aml-review` | `review-kyc-aml` |
| `money-movement-review` | `review-money-movement` |
| `product-ux-review` | `review-product-ux` |
| `shopify-storefront-review` | `review-shopify-storefront` |
| `docs-drift-audit` | `audit-docs-drift` |
| `metadata-audit` | `audit-metadata` |
| `diagnosing-bugs` | `diagnose-bugs` |
| `pci-dss-scoping` | `scope-pci-dss` |

Two directory names did not follow their skill, on purpose: a project's
`.gemini-motion/` run log, and `evidence/metadata-audit/` inside an audit
package. Each is state that already exists outside this repository.

## Dropped

Everything below lives in git history if ever needed.

- `review` — 2026-07. `grab` uses the built-in `/code-review`. Not to be confused with `review-prose`, which reviews writing and deliberately declines code.
- `to-prd` — 2026-11, folded into `to-issues` as its "no parent issue yet" step.
- `implement` — 2026-11, folded into `grab` as its step 5.
- `money-modeling`, `payment-flow-review`, `ledger-and-reconciliation` — 2026-11, merged into `review-money-movement`.

## Attribution and licence

The design, pipeline, tdd and domain-modeling families include adapted
third-party material under the MIT License; its notice is in
[LICENSE.upstream](LICENSE.upstream). The website-audit, security and fintech
families are original. Original material is Apache-2.0; see [`../LICENSING.md`](../LICENSING.md) for the exact
boundary.
