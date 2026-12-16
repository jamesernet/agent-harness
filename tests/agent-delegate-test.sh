#!/usr/bin/env bash
set -euo pipefail

# Cover for `agent-harness delegate` (#317): an orchestrator hands one slice to
# the other agent's CLI, in a linked worktree of its own, and gets back a report
# it can check. The child runs sandboxed with no network, may not delegate
# again, and leaves its work uncommitted; the parent commits and publishes under
# its own gates. Everything outside that is refused before either CLI runs.
#
# Isolation: claude and codex are stubs on a PATH that holds no real CLI. They
# record their arguments, working directory and delegation depth under $tmp,
# and play a child that writes one file and reports on it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
AH="$SRC/bin/agent-harness"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/agent-delegate-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"
unset AGENT_HARNESS_DELEGATION_DEPTH

fail() {
  echo "agent-delegate test failed: $*" >&2
  exit 1
}

jq_bin="$(command -v jq)" || fail "jq is required"
git_bin="$(command -v git)" || fail "git is required"

stub="$tmp/stub-bin"
mkdir -p "$stub"
ln -s "$jq_bin" "$stub/jq"
ln -s "$git_bin" "$stub/git"

# Both stubs read child-mode:
#   ok        write new.txt, report it with one passing test
#   crash     print to stderr and exit 1
#   badjson   report text that is not JSON
#   badshape  report JSON that lacks the tests list
#   commit    write and commit new.txt, then report it
#   mismatch  write new.txt, report other.txt
#   iserror   (claude) a result with is_error true
#   none      (codex) write no report file
cat >"$stub/codex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/child-args"
printf '%s' "${AGENT_HARNESS_DELEGATION_DEPTH-unset}" >"$STUB_DIR/child-depth"
pwd -P >"$STUB_DIR/child-pwd"
mode="$(cat "$STUB_DIR/child-mode")"
wt="" out="" schema=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -C) wt="$2"; shift 2 ;;
    -o) out="$2"; shift 2 ;;
    --output-schema) schema="$2"; shift 2 ;;
    *) shift ;;
  esac
done
[[ -z "$schema" ]] || cp "$schema" "$STUB_DIR/child-schema"
report='{"summary":"added new.txt","files_changed":["new.txt"],"tests":[{"command":"true","exit_code":0}],"open_questions":[]}'
case "$mode" in
  crash) echo "error: not logged in" >&2; exit 1 ;;
  none) echo new >"$wt/new.txt"; exit 0 ;;
  badjson) echo new >"$wt/new.txt"; echo "I added the file." >"$out" ;;
  badshape) echo new >"$wt/new.txt"; echo '{"summary":"added","files_changed":["new.txt"],"open_questions":[]}' >"$out" ;;
  commit) echo new >"$wt/new.txt"; git -C "$wt" add new.txt; git -C "$wt" -c user.name=t -c user.email=t@example.invalid commit -q -m child; echo "$report" >"$out" ;;
  mismatch) echo new >"$wt/new.txt"; echo "${report//new.txt/other.txt}" >"$out" ;;
  *) echo new >"$wt/new.txt"; echo "$report" >"$out" ;;
esac
EOF
cat >"$stub/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/child-args"
printf '%s' "${AGENT_HARNESS_DELEGATION_DEPTH-unset}" >"$STUB_DIR/child-depth"
pwd -P >"$STUB_DIR/child-pwd"
mode="$(cat "$STUB_DIR/child-mode")"
report='{"summary":"added new.txt","files_changed":["new.txt"],"tests":[{"command":"true","exit_code":0}],"open_questions":[]}'
case "$mode" in
  crash) echo "error: not logged in" >&2; exit 1 ;;
  iserror) echo new >new.txt; jq -cn --argjson r "$report" '{type:"result",subtype:"error_max_budget_usd",is_error:true,result:"budget spent",structured_output:$r}'; exit 0 ;;
  badjson) echo new >new.txt; jq -cn '{type:"result",subtype:"success",is_error:false,result:"I added the file."}'; exit 0 ;;
  badshape) echo new >new.txt; jq -cn '{type:"result",subtype:"success",is_error:false,structured_output:{summary:"added",files_changed:["new.txt"],open_questions:[]}}'; exit 0 ;;
  commit) echo new >new.txt; git add new.txt; git -c user.name=t -c user.email=t@example.invalid commit -q -m child ;;
  mismatch) echo new >new.txt; report="${report//new.txt/other.txt}" ;;
  *) echo new >new.txt ;;
esac
jq -cn --argjson r "$report" '{type:"result",subtype:"success",is_error:false,structured_output:$r}'
EOF
chmod +x "$stub/codex" "$stub/claude"
export STUB_DIR="$tmp"

# A repository with two linked worktrees: one on a feature branch for the
# child, one on main.
repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.name t
git -C "$repo" config user.email t@example.invalid
git -C "$repo" config commit.gpgsign false
echo base >"$repo/a.txt"
git -C "$repo" add a.txt
git -C "$repo" commit -q -m init
wt="$tmp/wt"
brief="$tmp/brief.md"
printf 'Add new.txt.\nRun: true\n' >"$brief"

fresh_worktree() {
  if [[ -d "$wt" ]]; then
    git -C "$repo" worktree remove --force "$wt"
    git -C "$repo" branch -q -D feature/7-child
  fi
  git -C "$repo" worktree add -q -b feature/7-child "$wt" main
  rm -f "$tmp/child-args" "$tmp/child-depth" "$tmp/child-pwd" "$tmp/child-schema"
  echo ok >"$tmp/child-mode"
}

# run <args...>: sets out, err and rc; runs from the main checkout
run() {
  rc=0
  (cd "$repo" && PATH="$stub:/usr/bin:/bin" "$AH" delegate "$@") >"$tmp/out" 2>"$tmp/err" || rc=$?
  out="$(cat "$tmp/out")"
  err="$(cat "$tmp/err")"
}

contains() { grep -qF -- "$2" "$1" || fail "$1 lacks: $2"; }
lacks() { ! grep -qE -- "$2" "$1" || fail "$1 has: $2"; }

# after <file> <line> <next>: the argument after <line> is exactly <next>
after() {
  local file="$1" want="$2" next="$3" prev="" line
  while IFS= read -r line; do
    if [[ "$prev" == "$want" ]]; then
      [[ "$line" == "$next" ]] || fail "after '$want' expected '$next', got '$line'"
      return 0
    fi
    prev="$line"
  done <"$file"
  fail "$file has no argument '$want'"
}

expect_refused() { # <what> <stderr fragment>
  [[ $rc == 2 ]] || fail "$1: expected exit 2, got $rc ($err)"
  [[ "$err" == *"$2"* ]] || fail "$1: stderr lacks '$2': $err"
  [[ ! -f "$tmp/child-args" ]] || fail "$1: a child ran"
}

# --- refusals, before any child runs ---

fresh_worktree
run
expect_refused "no arguments" "usage: agent-harness delegate"

run gemini "$wt" "$brief"
expect_refused "unknown agent" "claude or codex"

rc=0
(cd "$repo" && AGENT_HARNESS_DELEGATION_DEPTH=1 PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$wt" "$brief") >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
expect_refused "a delegated child" "already a delegated child"

run codex "$tmp/nowhere" "$brief"
expect_refused "missing worktree" "not a directory"

run codex "$repo" "$brief"
expect_refused "the main checkout" "not a linked worktree"

mkdir -p "$wt/sub"
run codex "$wt/sub" "$brief"
expect_refused "a subdirectory" "top of a worktree"
rmdir "$wt/sub"

rc=0
(cd "$wt" && PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$wt" "$brief") >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
expect_refused "the caller's own worktree" "your own checkout"

git -C "$wt" config llmctx.protectedBranches "release feature/7-child"
run codex "$wt" "$brief"
expect_refused "a protected branch" "protected branch"
git -C "$wt" config --unset llmctx.protectedBranches

git -C "$wt" checkout -q --detach
run codex "$wt" "$brief"
expect_refused "a detached worktree" "not on a branch"
git -C "$wt" checkout -q feature/7-child

echo dirty >"$wt/dirty.txt"
run codex "$wt" "$brief"
expect_refused "a dirty worktree" "not clean"
rm "$wt/dirty.txt"

run codex "$wt" "$tmp/no-brief.md"
expect_refused "missing brief" "brief"
: >"$tmp/empty.md"
run codex "$wt" "$tmp/empty.md"
expect_refused "empty brief" "brief"

run claude "$wt" "$brief" --budget abc
expect_refused "bad budget" "--budget"

rc=0
(cd "$repo" && PATH="/usr/bin:/bin" "$AH" delegate codex "$wt" "$brief") >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
[[ $rc == 2 && "$err" == *"codex is not installed"* ]] || fail "missing CLI: rc=$rc $err"

# --- codex child ---

fresh_worktree
run codex "$wt" "$brief"
[[ $rc == 0 ]] || fail "codex ok: rc=$rc $err"
a="$tmp/child-args"
[[ "$(head -1 "$a")" == exec ]] || fail "codex: first argument is not exec"
after "$a" -C "$wt"
after "$a" --sandbox workspace-write
after "$a" -c sandbox_workspace_write.network_access=false
contains "$a" --ephemeral
after "$a" --output-schema "$(sed -n '/^--output-schema$/{n;p;}' "$a")"
cmp -s "$tmp/child-schema" "$SRC/bin/agent-delegate-report.schema.json" || fail "codex: schema is not the shipped one"
lacks "$a" 'danger|bypass|--full-auto|--worktree|--yolo|approval_policy'
contains "$a" "Add new.txt."
contains "$a" "Leave every change uncommitted"
[[ "$(cat "$tmp/child-depth")" == 1 ]] || fail "codex: depth not passed to the child"
[[ "$(jq -r .summary <<<"$out")" == "added new.txt" ]] || fail "codex: report not on stdout: $out"
[[ "$err" == *"new.txt"* ]] || fail "codex: worktree changes not listed: $err"

fresh_worktree
echo crash >"$tmp/child-mode"
run codex "$wt" "$brief"
[[ $rc == 1 && "$err" == *"not logged in"* ]] || fail "codex crash: rc=$rc $err"

fresh_worktree
echo none >"$tmp/child-mode"
run codex "$wt" "$brief"
[[ $rc == 1 && "$err" == *"no report"* ]] || fail "codex no report: rc=$rc $err"

# --- claude child ---

fresh_worktree
run claude "$wt" "$brief"
[[ $rc == 0 ]] || fail "claude ok: rc=$rc $err"
a="$tmp/child-args"
[[ "$(head -1 "$a")" == -p ]] || fail "claude: first argument is not -p"
after "$a" --permission-mode acceptEdits
after "$a" --tools "Bash,Read,Edit,Write,Glob,Grep"
after "$a" --output-format json
after "$a" --max-budget-usd 5
contains "$a" --strict-mcp-config
contains "$a" --no-session-persistence
settings="$(sed -n '/^--settings$/{n;p;}' "$a")"
[[ "$(jq -c '.sandbox | {enabled, failIfUnavailable, allowUnsandboxedCommands, autoAllowBashIfSandboxed}' <<<"$settings")" == '{"enabled":true,"failIfUnavailable":true,"allowUnsandboxedCommands":false,"autoAllowBashIfSandboxed":true}' ]] ||
  fail "claude: sandbox settings wrong: $settings"
schema="$(sed -n '/^--json-schema$/{n;p;}' "$a")"
[[ "$(jq -c . <<<"$schema")" == "$(jq -c . "$SRC/bin/agent-delegate-report.schema.json")" ]] || fail "claude: schema is not the shipped one"
lacks "$a" 'dangerously|bypassPermissions|--bg|--resume|--continue|--worktree|^-w$'
contains "$a" "Add new.txt."
[[ "$(cat "$tmp/child-pwd")" == "$wt" ]] || fail "claude: child did not run in the worktree"
[[ "$(cat "$tmp/child-depth")" == 1 ]] || fail "claude: depth not passed to the child"
[[ "$(jq -r '.tests[0].exit_code' <<<"$out")" == 0 ]] || fail "claude: report not on stdout: $out"

fresh_worktree
run claude "$wt" "$brief" --budget 2.5
after "$tmp/child-args" --max-budget-usd 2.5

for mode in crash iserror badjson badshape; do
  fresh_worktree
  echo "$mode" >"$tmp/child-mode"
  run claude "$wt" "$brief"
  [[ $rc == 1 ]] || fail "claude $mode: expected exit 1, got $rc"
done
[[ "$err" == *"report"* ]] || fail "claude badshape: stderr lacks 'report': $err"

fresh_worktree
echo iserror >"$tmp/child-mode"
run claude "$wt" "$brief"
[[ $rc == 1 && "$err" == *"stopped: error_max_budget_usd"* ]] || fail "claude iserror: rc=$rc $err"

fresh_worktree
echo badshape >"$tmp/child-mode"
run codex "$wt" "$brief"
[[ $rc == 1 && "$err" == *"report"* ]] || fail "codex badshape: rc=$rc $err"

# --- after the child: commits and claims ---

for agent in claude codex; do
  fresh_worktree
  echo commit >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 1 && "$err" == *"committed"* ]] || fail "$agent commit: rc=$rc $err"

  fresh_worktree
  echo mismatch >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 0 ]] || fail "$agent mismatch: rc=$rc $err"
  [[ "$err" == *"other.txt"* && "$err" == *"new.txt"* && "$err" == *"differ"* ]] ||
    fail "$agent mismatch: no warning: $err"
done

echo "agent-delegate tests: passed"
