---
name: get-second-opinion
description: Ask the other coding agent on this machine (Codex from Claude Code, Claude Code from Codex, or Grok when the user names it) for an independent, read-only second opinion on a diff, a design or a diagnosis, then report where the two agree and disagree. Use when the user asks for a second opinion or a cross-check, says "ask Codex", "ask Claude", "ask Grok", or "what would Codex/Claude/Grok say", or wants another model to review a change before it ships. Not for handing work to another agent (delegate-to-other-agent hands it one slice; a whole ticket is a handoff on the ticket), and never a way to make changes through the other agent.
---

# Get a second opinion

The other agent reads and answers; it never writes. Everything below keeps it that way.

## 1. Which agent is the other one

From Claude Code, ask Codex. From Codex, ask Claude Code. Ask Grok only when the user names it. If the CLI is not on `PATH` (`command -v codex`, `command -v claude`, `command -v grok`), say so and stop. Do not install it.

Before asking Grok, run `git config --get llmctx.contextProfile` in the repository. If it names a work context, ask the user before sending this repository's content to xAI: a work context says where the work's data may go, and it may not name xAI.

## 2. Write the brief

The brief is all the other agent knows. Include:

- **The question**, in one sentence.
- **What to read:** paths, a base branch or commit, the issue URL.
- **What is already ruled out**, and where the repository's rules live (its `AGENTS.md` or `CLAUDE.md`). Grok in a one-shot run does not load them itself, so tell it to read them.

Grok in plan mode cannot run shell commands in a one-shot run: each needs an approval it cannot ask for, so it gets no `git diff` or `git log`. Write what it needs to a file outside the repository (`diff="$(mktemp)"; git diff main > "$diff"`), name that file in the brief, and tell it to read files only.

Leave out your own conclusion. An agent handed a hypothesis tends to return it confirmed. Ask for findings with `file:line` evidence, each marked verified or inferred, and a one-line verdict.

## 3. Run it read-only

Run from the repository root. Where the repository's login is routed by direnv, prefix the command with `direnv exec .` so the call uses the same account as this session.

Name the other agent's model, never its account default. Pick the smallest model that can judge this question, in a lower tier than yours: the global Subagent models rule pairs the two tools' models by tier. From an `opus` session the largest you may pick without asking is a gpt-6.1 model such as `gpt-6.1-sol`; from a gpt-6.2 session, `sonnet`. Ask the user before a model in your tier or above. The rule pairs no Grok model with a tier, so none can be shown smaller than yours: name the Grok model to the user (`grok models` lists them) and ask before running it.

**From Claude Code, ask Codex:**

```sh
# a question, a design, a diagnosis
out="$(mktemp)"
codex exec -m <model> --sandbox read-only --ephemeral -o "$out" "<brief>"
cat "$out"

# a review of changes: --base <branch>, --commit <sha>, or --uncommitted
codex exec review -m <model> -c 'sandbox_mode="read-only"' --base main "<brief>"
```

**From Codex, ask Claude Code:**

```sh
claude -p --model <model> --permission-mode plan "<brief>"
```

In plan mode, Claude can read files and run read-only commands such as `git log`, but it refuses edits and writes. Inside Codex's sandbox, `claude` cannot reach its sign-in and answers "Not logged in". So run this one command outside the sandbox and approve it when Codex asks; plan mode is what keeps it read-only.

**Ask Grok:**

```sh
grok --version
before="$(git status --porcelain)"
out="$(mktemp)"; err="$(mktemp)"
grok -p --sandbox read-only --permission-mode plan --disable-web-search \
  --no-memory --no-subagents -m <model> "<brief>" >"$out" 2>"$err"
cat "$err"                                  # read this first
[ "$(git status --porcelain)" = "$before" ] && cat "$out"
```

The `read-only` sandbox is what keeps Grok read-only; plan mode only asks the model not to write. Its limits:

- It does not stop writes under `/tmp`, which is `/private/tmp` on macOS. If the repository is under either, stop.
- xAI documents that Grok warns and runs without the sandbox when it cannot apply one. Read the error output before the answer: a warning that the sandbox was not applied voids the run. Report it and stop. If `git status` changed, report what changed and do not use the answer.
- On macOS it limits a command's network through proxy settings, not at the system level.

These were checked on Grok 1.0.122 on macOS (#687). If `grok --version` names another release, tell the user they are unchecked for it.

`grok inspect --json` also lists Claude Code's user configuration as Grok's: `~/.claude/CLAUDE.md`, its hooks and its permission rules. It reports each of those hooks as waiting for folder trust, and a one-shot run trusts no folder, so do not count on the harness gates there.

Any of these calls can take minutes. Run it in the background where your tools allow.

Never pass `--dangerously-skip-permissions`, `--dangerously-bypass-approvals-and-sandbox`, `--always-approve`, a writable sandbox or another sandbox profile, or another permission mode. If the answer says the other agent needed to change something to check it, report that as a finding rather than widening its access.

## 4. Report

The reply is a peer's opinion, not a result. Check each finding against the code before you repeat it. Then tell the user:

- where the two of you agree;
- where you disagree, with both reasons;
- what it found that you had missed, once you have verified it.

Name which agent said what. Do not drop a disagreement to make the answer tidier.

Ask once. If the user wants another round, write a new brief for the new question rather than passing the two agents' replies back and forth.
