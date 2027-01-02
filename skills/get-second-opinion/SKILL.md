---
name: get-second-opinion
description: Ask the other coding agent on this machine (Codex from Claude Code, Claude Code from Codex, or Grok or Gemini when the user names it) for an independent, read-only second opinion on a diff, a design or a diagnosis, then report where the two agree and disagree. Use when the user asks for a second opinion or a cross-check, says "ask Codex", "ask Claude", "ask Grok", "ask Gemini", or "what would Codex/Claude/Grok/Gemini say", or wants another model to review a change before it ships. Not for handing work to another agent (delegate-to-other-agent hands it one slice; a whole ticket is a handoff on the ticket), and never a way to make changes through the other agent.
---

# Get a second opinion

The other agent reads and answers; it never changes the repository. Everything below keeps it that way.

## 1. Which agent is the other one

From Claude Code, ask Codex. From Codex, ask Claude Code. Ask Grok or Gemini only when the user names it. If the CLI is not on `PATH` (`command -v codex`, `command -v claude`, `command -v grok`), say so and stop. Do not install it. Gemini has no CLI here: it is one API call, and needs `uv` on `PATH` and `GEMINI_API_KEY` set. If the key is not set, say so and stop. Ask the user to set it themselves, and never print it.

Before asking Grok, run `git config --path --get llmctx.contextProfile` in the repository. The Grok CLI always sends to xAI, whatever this machine declares about the model, so read `[ai] allow_code_egress` in the work-context file it names yourself. If it is `false`, stop. If the command names a file whose value is not `true`, or a file you cannot read, or prints an error, or exits 0 with nothing printed (an empty value), ask the user before sending this repository's content to xAI, even if the check below says `run`. Also run `git config --get llmctx.contextProfile`, whatever the first command printed. If its value starts with `:(optional)` and the file after that prefix does not exist, ask the user as for a file you cannot read: git skips such a value and falls back to a wider binding, or to none. Otherwise, if the first command exits 1 with nothing printed, the repository has no work context. Then pick its model (`grok models` lists them) and run `agent-harness models check <model> --session <your model>` in the repository. It reads the tier this machine declares for that model, if any, and the repository's work context, which says whether code may leave the machine. On `refuse`, stop and give its reason. On `ask`, give the user its reasons and ask before sending this repository's content to xAI. On `run`, go on.

Before asking Gemini, pick its model and run the same `agent-harness models check <model> --session <your model>` in the repository. On `refuse`, stop and give its reason. On `ask`, give the user its reasons and ask before sending this repository's content to Google. On `run`, go on. The Gemini API always sends to Google, whatever this machine declares about the model, so `ask_gemini.py` also applies the work context's data rule itself before it sends anything. It stops where `[ai] allow_code_egress` is `false`, or where the binding cannot be read. Where the work context does not say, it stops until you pass `--context-approved`, once the user has said yes. Of the file's fields it checks only `allow_code_egress`, so it does not replace `models check`.

## 2. Write the brief

The brief is all the other agent knows. Include:

- **The question**, in one sentence.
- **What to read:** paths, a base branch or commit, the issue URL.
- **What is already ruled out**, and where the repository's rules live (its `AGENTS.md` or `CLAUDE.md`). Grok in a one-shot run does not load them itself, so tell it to read them.

Grok in plan mode does not run a shell command that needs approval in a one-shot run, because it cannot ask, so expect no `git diff` or `git log` from it. Write what it needs to a file outside the repository (`diff="$(mktemp)"; git diff origin/main...HEAD > "$diff"`, or plain `git diff` for uncommitted work), name that file in the brief, and tell it to read files only.

Gemini reads nothing itself, links included. Attach the diff file and the rules file with `--file`, and any other file the question needs, such as the issue's text saved with `gh issue view`. It sees only what you send.

Leave out your own conclusion. An agent handed a hypothesis tends to return it confirmed. Ask for findings with `file:line` evidence, each marked verified or inferred, and a one-line verdict.

## 3. Run it read-only

Run from the repository root. Where the repository's login is routed by direnv, prefix the command with `direnv exec .` so the call uses the same account as this session.

Name the other agent's model, never its account default. The global Subagent models rule pairs the two tools' models by tier, and sizes the run by its use:

- **An advisory opinion:** pick the smallest model that can judge this question, in a lower tier than yours. From an `opus` session the largest you may pick without asking is a gpt-6.1 model such as `gpt-6.1-sol`; from a gpt-6.2 session, `sonnet`. Ask the user before a model in your tier or above.
- **A pull request's merge-gating review** (the second reviewer form in [review-merge-queue](../review-merge-queue/)'s `BRIEF.md`): name the model at your own tier in the pairing, without asking. From an `opus` session that is a gpt-6.2 model; from a gpt-6.2 session, `opus`. Only the main session launches it; if the other tool has no model at your tier, or your model has no tier, ask. Brief and launch it per that skill's `BRIEF.md`, in a throwaway copy, instead of section 2 and the read-only commands below, and post its verdict on the pull request as its step 4 says, rather than reporting as section 4 does. Only Codex and Claude Code give one: a Grok or Gemini answer is always advisory. The rule gives a Grok or Gemini model a tier only where this machine declares one; section 1's `models check` says whether the model you picked may run without asking.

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

First run `grok --version` and `uname -s`. These limits were seen on Grok 1.0.122 on macOS (`Darwin`) (#687). On another release or platform they are unchecked: tell the user so, and ask before going on. From Codex, ask the user first too: this was checked from Claude Code only, and Grok probably cannot reach its sign-in inside Codex's sandbox, as with `claude` above.

```sh
snap() { { git status --porcelain --untracked-files=all --ignored
           git diff --binary HEAD 2>/dev/null || git diff --binary --cached
           git ls-files -z --others --exclude-standard | xargs -0 cat
           cat "$(git rev-parse --git-path config)"
           find "$(git rev-parse --git-path hooks)" -type f -exec shasum {} + 2>/dev/null
         } | shasum; }
ask_grok() {
  case "$(pwd -P)" in
    /tmp | /tmp/* | /private/tmp | /private/tmp/*)
      echo "repository under /tmp: stop" >&2; return 1 ;;
  esac
  local before out err rc=0
  before="$(snap)"; out="$(mktemp)"; err="$(mktemp)"
  grok -p --sandbox read-only --permission-mode plan --disable-web-search \
    --no-memory --no-subagents -m "$model" "$brief" >"$out" 2>"$err"
  # the error output comes first: read it before the answer
  cat "$err"
  if [ "$(snap)" = "$before" ]; then cat "$out"; else
    echo "checkout changed: answer withheld" >&2; rc=1
  fi
  rm -f "$out" "$err"; return "$rc"
}
model=<model> brief="<brief>" ask_grok
```

The `read-only` sandbox is what keeps Grok out of the repository; plan mode only asks the model not to write.

- The sandbox does not stop writes under `/tmp`, which is `/private/tmp` on macOS, from any repository, nor in `~/.grok/`. `ask_grok` refuses a repository under `/tmp`.
- xAI documents that Grok warns and runs without the sandbox when it cannot apply one. A warning in the error output that the sandbox was not applied voids the run: report it and stop.
- The checkout comparison is a tripwire for writes to the checkout, not a proof that nothing was written. It covers tracked files, untracked files that are not ignored, which ignored files exist (not what they contain), the git config and regular files under the hooks folder. It does not see edits to existing ignored files, such as `.claude/settings.local.json`, symlinked hooks, refs, other files under `.git`, or files outside the checkout. If `ask_grok` withholds the answer, tell the user the checkout changed during the run, show `git status`, and do not use the answer.
- On macOS the sandbox limits a command's network through proxy settings, not at the system level. A command an inherited allow rule covers may run, inside the sandbox, without approval.

`grok inspect --json` also lists Claude Code's user configuration as Grok's: `~/.claude/CLAUDE.md`, its hooks and its permission rules. Those hooks run under Grok, the harness gates among them: seen in a trusted folder, and Grok's hooks guide says a one-shot run runs your own hooks in any folder. Do not count on the gates: before #698 they did not recognize Grok's own tool names, such as `search_replace` and `run_terminal_command`, and an edit on a protected branch and a push both went ahead. They now judge those names as the Claude tools they stand for. On 2 Jan 2027 the branch, outward and irreversible gates each refused Grok's call in a one-shot run. But the boundary here is the read-only sandbox: the account gate was not checked, and in an interactive session a gate's ask is a prompt a person can approve past.

**Ask Gemini:**

Google's terms (effective 23 Mar 2026) say that on an unpaid tier, human reviewers may read what you send and Google uses it to improve its products. On a paid tier it is not used that way, and it is logged for a limited time to detect abuse. The script cannot tell which tier the key is on. Unless the user has said the key is paid, ask before sending anything that is not public. From Codex, ask the user first too: this was checked from Claude Code only, and Codex's sandbox probably blocks the network.

```sh
diff="$(mktemp)"; git diff origin/main...HEAD > "$diff"
uv run --no-project --python '>=3.11' --with google-genai==3.12.0 python -I \
  <skill>/scripts/ask_gemini.py --model <model> --brief "<brief>" \
  --file "$diff" --file AGENTS.md
rm -f "$diff"
```

`<skill>` is this skill's directory. Run the command from the repository root: the script refuses to run outside a repository, because the work-context binding it checks belongs to one.

The script sends the brief and the files as text in one request with no tools: no function calling, no code execution and no search grounding. So Gemini cannot read, run or write anything. The client is pinned to the Gemini API endpoint, so `GOOGLE_GENAI_USE_VERTEXAI` or `GOOGLE_GEMINI_BASE_URL` in the environment cannot send the content elsewhere. It stops before sending when the request is over 200,000 bytes, and says how much it would send. Send less, or ask the user before raising `--max-bytes`. It prints the token counts the API reports; pass them on to the user, since the call is billed per token.

Any of these calls can take minutes. Run it in the background where your tools allow.

Never pass `--dangerously-skip-permissions`, `--dangerously-bypass-approvals-and-sandbox`, `--always-approve`, a writable sandbox or another sandbox profile, or another permission mode. Never give Gemini a tool, code execution or search grounding. If the answer says the other agent needed to change something to check it, report that as a finding rather than widening its access.

## 4. Report

The reply is a peer's opinion, not a result. Check each finding against the code before you repeat it. Then tell the user:

- where the two of you agree;
- where you disagree, with both reasons;
- what it found that you had missed, once you have verified it.

Name which agent said what. Do not drop a disagreement to make the answer tidier.

Ask once. If the user wants another round, write a new brief for the new question rather than passing the two agents' replies back and forth.
