#!/usr/bin/env bash
set -euo pipefail

# agent-harness delegate: hand one slice of work to the other agent's CLI, in a
# linked worktree of its own, and print the report it returns (#317).
#
# The child runs once, sandboxed with no network, and may not delegate again.
# It leaves its work uncommitted; the parent reviews the diff, then commits,
# pushes and opens the pull request under its own gates. So no outward or
# irreversible action is taken by an agent whose gates the parent cannot see.
#
#   codex   codex exec --sandbox workspace-write, network off: the linked
#           worktree's git metadata lives in the main .git, outside the
#           writable root, so the child cannot stage or commit either.
#   claude  claude -p with Claude Code's own Bash sandbox, no unsandboxed
#           retries and no fallback when the sandbox is unavailable, and the
#           account's hooks; edits are accepted only inside the worktree.
#
# Measured 16 Dec 2026 (codex-cli 0.177.4, Claude Code 2.1.345) on #317: neither
# child could push, reach github.com, call gh, or write outside its worktree.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCHEMA="$SCRIPT_DIR/agent-delegate-report.schema.json"
DEPTH_VAR=AGENT_HARNESS_DELEGATION_DEPTH

usage() {
  cat <<'EOF'
usage: agent-harness delegate <claude|codex> <worktree> <brief-file> [--budget <usd>]

Runs the other agent once on the brief, in <worktree>: a clean linked worktree
on a feature branch (worktree.sh new makes one), never your own checkout.
Prints the child's report as JSON on stdout, and the worktree's changes on
stderr. The child's work is left uncommitted for you to review and commit.

--budget caps a Claude child's spend in USD (default 5). Codex has no cap.
EOF
}

refuse() {
  echo "agent-harness delegate: $*" >&2
  exit 2
}

failed() {
  echo "agent-harness delegate: $*" >&2
  exit 1
}

budget=5
args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --budget)
      [[ $# -ge 2 && "$2" =~ ^[0-9]+(\.[0-9]+)?$ ]] || refuse "--budget needs an amount in USD, such as 5 or 2.5"
      budget="$2"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      args+=("$1")
      shift
      ;;
  esac
done

[[ ${#args[@]} -eq 3 ]] || {
  usage >&2
  exit 2
}
agent="${args[0]}"
wt="${args[1]}"
brief="${args[2]}"

# One level only: a child that delegates again would put a grandchild beyond
# the parent's sight.
[[ -z "${!DEPTH_VAR:-}" ]] || refuse "this session is already a delegated child ($DEPTH_VAR is set); it may not delegate again"

case "$agent" in
  claude | codex) ;;
  *) refuse "the agent is claude or codex, not '$agent'" ;;
esac
command -v "$agent" >/dev/null 2>&1 || refuse "$agent is not installed (not on PATH)"
command -v jq >/dev/null 2>&1 || refuse "jq is required"

# The worktree: a clean linked worktree, on an unprotected branch, that is not
# the caller's own checkout.
[[ -d "$wt" ]] || refuse "worktree '$wt' is not a directory"
wt="$(cd "$wt" && pwd -P)"
top="$(git -C "$wt" rev-parse --show-toplevel 2>/dev/null)" || refuse "'$wt' is not in a git repository"
top="$(cd "$top" && pwd -P)"
[[ "$top" == "$wt" ]] || refuse "'$wt' is not the top of a worktree ($top is)"
git_dir="$(cd "$wt" && cd "$(git rev-parse --git-dir)" && pwd -P)"
common_dir="$(cd "$wt" && cd "$(git rev-parse --git-common-dir)" && pwd -P)"
[[ "$git_dir" != "$common_dir" ]] || refuse "'$wt' is not a linked worktree; make one with worktree.sh new"
own=""
own="$(git rev-parse --show-toplevel 2>/dev/null)" && own="$(cd "$own" && pwd -P)"
[[ "$own" != "$wt" ]] || refuse "'$wt' is your own checkout; give the child a worktree of its own"
branch="$(git -C "$wt" symbolic-ref -q --short HEAD)" || refuse "'$wt' is not on a branch"
protected="$(git -C "$wt" config --get llmctx.protectedBranches 2>/dev/null || echo "main master")"
for p in $protected; do
  [[ "$branch" != "$p" ]] || refuse "'$wt' is on protected branch $branch"
done
[[ -z "$(git -C "$wt" status --porcelain --untracked-files=all)" ]] ||
  refuse "'$wt' is not clean; the child's changes must be all that is there"

[[ -f "$brief" && -s "$brief" ]] || refuse "brief '$brief' is missing or empty"

prompt="You are a child agent working on one slice of work that another agent session delegated to you.
- Work only in $wt.
- Leave every change uncommitted: do not run git add, git commit or git push, do not open pull requests or issues, do not call gh, and do not try to reach the network.
- Do not delegate any of this to another agent.
- Run the checks the brief names, and report each command with the exit status it actually returned.
- If something is unclear or out of reach, stop and say so in open_questions rather than working around it.
Reply only with the report the output schema describes.

The brief:

$(cat "$brief")"

head_before="$(git -C "$wt" rev-parse HEAD)"
work="$(mktemp -d "${TMPDIR:-/tmp}/agent-delegate.XXXXXX")"
trap 'rm -rf "$work"' EXIT
report="$work/report.json"

child_failed() {
  echo "agent-harness delegate: the $agent child failed (exit $1); its last output:" >&2
  tail -n 20 "$work/child.log" >&2
  exit 1
}

echo "agent-harness delegate: running $agent in $wt ($branch)" >&2
rc=0
if [[ "$agent" == codex ]]; then
  (cd "$wt" && env "$DEPTH_VAR=1" codex exec -C "$wt" --sandbox workspace-write \
    -c sandbox_workspace_write.network_access=false --ephemeral \
    --output-schema "$SCHEMA" -o "$report" "$prompt" \
    </dev/null >"$work/child.log" 2>&1) || rc=$?
  [[ $rc == 0 ]] || child_failed "$rc"
  [[ -s "$report" ]] || failed "the codex child wrote no report"
else
  settings='{"sandbox":{"enabled":true,"failIfUnavailable":true,"allowUnsandboxedCommands":false,"autoAllowBashIfSandboxed":true}}'
  (cd "$wt" && env "$DEPTH_VAR=1" claude -p --permission-mode acceptEdits \
    --tools "Bash,Read,Edit,Write,Glob,Grep" --settings "$settings" \
    --strict-mcp-config --no-session-persistence --max-budget-usd "$budget" \
    --output-format json --json-schema "$(jq -c . "$SCHEMA")" "$prompt" \
    </dev/null >"$work/out.json" 2>"$work/child.log") || rc=$?
  [[ $rc == 0 ]] || child_failed "$rc"
  if jq -e '.is_error == true' "$work/out.json" >/dev/null 2>&1; then
    failed "the claude child stopped: $(jq -r '"\(.subtype): \(.result // "")"' "$work/out.json" | head -c 300)"
  fi
  jq -e '.structured_output // empty' "$work/out.json" >"$report" 2>/dev/null ||
    failed "the claude child gave no report matching the schema"
fi

# A child that committed has put unreviewed work on the branch.
head_after="$(git -C "$wt" rev-parse HEAD)"
branch_after="$(git -C "$wt" symbolic-ref -q --short HEAD || echo "(detached)")"
if [[ "$head_after" != "$head_before" || "$branch_after" != "$branch" ]]; then
  failed "the child committed or switched branch in $wt ($branch ${head_before:0:7} -> $branch_after ${head_after:0:7}); review that with git log before using any of it"
fi

jq -e '
  type == "object"
  and (.summary | type) == "string"
  and (.files_changed | type) == "array" and all(.files_changed[]; type == "string")
  and (.tests | type) == "array"
  and all(.tests[]; type == "object" and (.command | type) == "string"
          and (.exit_code | type) == "number" and (.exit_code | floor) == .exit_code)
  and (.open_questions | type) == "array" and all(.open_questions[]; type == "string")
' "$report" >/dev/null 2>&1 || failed "the $agent child's report does not match the schema: $(head -c 300 "$report")"

# The report is the child's claim; the worktree is what it did.
actual="$(git -C "$wt" status --porcelain --untracked-files=all | cut -c4- | sort -u)"
claimed="$(jq -r '.files_changed[]' "$report" | sort -u)"
if [[ -n "$actual" ]]; then
  printf 'agent-harness delegate: changes in the worktree:\n%s\n' "$actual" | sed '2,$s/^/  /' >&2
else
  echo "agent-harness delegate: the worktree has no changes" >&2
fi
if [[ "$actual" != "$claimed" ]]; then
  {
    echo "agent-harness delegate: the report's files_changed and the worktree differ."
    echo "  reported: $(printf '%s' "$claimed" | tr '\n' ' ')"
    echo "  in the worktree: $(printf '%s' "$actual" | tr '\n' ' ')"
  } >&2
fi

jq . "$report"
