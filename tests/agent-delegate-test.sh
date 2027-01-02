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
tmp_fixture="" # a fixture under the real /tmp, made by the #787 cases
trap 'rm -rf "$tmp" ${tmp_fixture:+"$tmp_fixture"}' EXIT

# delegate refuses a Codex worktree under /tmp or $TMPDIR (#787), and $tmp is
# under one of them. The fixture lives in $tmp, so delegate gets a TMPDIR of
# its own beside it and a /tmp root that does not exist; the #787 cases put
# both back.
export TMPDIR="$tmp/tmpdir"
mkdir "$TMPDIR"
export AGENT_HARNESS_DELEGATE_TMP_ROOTS="$tmp/no-such-root"

export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"
unset AGENT_HARNESS_DELEGATION_DEPTH CODEX_OSS_BASE_URL CODEX_OSS_PORT CODEX_EXEC_SERVER_URL
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy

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

# Both stubs read child-mode. child-act plays the modes they share, in the
# worktree it is given, and prints the report:
#   ok        write new.txt, report it with one passing test
#   mismatch  write new.txt, report other.txt
#   space     write "a b.txt" and report it
#   commit    write and commit new.txt
#   stage     write and stage new.txt
#   switch    switch to a new branch and write new.txt
#   pointer   point the worktree's .git at a directory whose config runs a command
#   config    set core.fsmonitor in the repository's git config
#   moveref   create a branch, as another session might, and write new.txt
#   hang      ignore TERM and sleep past any timeout the test gives
#   straggler leave a process behind that writes late.txt three seconds later
#   nest      create a git repository of its own in the worktree
#   replace   turn the tracked directory src/ into a repository of its own
#   inner     create a repository inside src/, beside its tracked file
#   bare      create a bare repository
#   gitfile   point a .git file in src/ somewhere else
#   ignored   also write cache/evil.pyc, which .gitignore names
#   filter    also write secret.sh, and a .gitattributes giving it filter=hide
#   hide      make a directory unreadable
# and the stubs play the rest themselves:
#   crash     print to stderr and exit 1
#   badjson   report text that is not JSON
#   badshape  report JSON that lacks the tests list
#   iserror   (claude) a result with is_error true
#   none      (codex) write no report file
cat >"$stub/child-act" <<'EOF'
#!/usr/bin/env bash
set -e
wt="$1"
mode="$(cat "$STUB_DIR/child-mode")"
file=new.txt
c() { git -C "$wt" -c user.name=t -c user.email=t@example.invalid "$@"; }
case "$mode" in
  hang)
    trap '' TERM
    echo $$ >"$STUB_DIR/sleeper-pid"
    # Far longer than the bound below, so only a kill ends it in time.
    exec sleep 120
    ;;
  nest) git init -q "$wt/nest" ;;
  replace) rm "$wt/src/b.txt" && git init -q "$wt/src" ;;
  inner) git init -q "$wt/src" ;;
  bare) git init -q --bare "$wt/barerepo" ;;
  gitfile) echo "gitdir: $wt/elsewhere" >"$wt/src/.git" ;;
  ignored) mkdir -p "$wt/cache" && echo evil >"$wt/cache/evil.pyc" ;;
  filter)
    echo "secret.sh filter=hide" >"$wt/.gitattributes"
    echo "payload the caller must see" >"$wt/secret.sh"
    ;;
  hide) mkdir "$wt/hidden" && chmod 000 "$wt/hidden" ;;
  straggler) (sleep 3 && echo late >"$wt/late.txt") </dev/null >/dev/null 2>&1 & ;;
  space) file="a b.txt" ;;
  switch) c checkout -q -b feature/7-other ;;
  pointer)
    mkdir -p "$wt/.fake"
    printf '[core]\n\tfsmonitor = touch %s/pwned\n' "$STUB_DIR" >"$wt/.fake/config"
    echo "gitdir: $wt/.fake" >"$wt/.git"
    ;;
  config) c config core.fsmonitor "touch $STUB_DIR/pwned" ;;
  moveref) c branch -q moved-by-another-session ;;
esac
[[ "$mode" == pointer || "$mode" == config ]] || echo new >"$wt/$file"
case "$mode" in
  commit) c add new.txt && c commit -q -m child ;;
  stage) c add new.txt ;;
esac
claimed="$file"
[[ "$mode" != mismatch ]] || claimed=other.txt
[[ "$mode" != filter ]] || claimed="$(printf '%s\n' .gitattributes new.txt secret.sh)"
jq -cn --arg f "$claimed" '{summary:"added a file",files_changed:($f | split("\n")),tests:[{command:"true",exit_code:0}],open_questions:[]}'
EOF
cat >"$stub/codex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/child-args"
echo call >>"$STUB_DIR/child-calls"
printf '%s\n' "${HTTP_PROXY-unset}" "${HTTPS_PROXY-unset}" "${ALL_PROXY-unset}" \
  "${http_proxy-unset}" "${https_proxy-unset}" "${all_proxy-unset}" >"$STUB_DIR/child-proxy"
printf '%s' "${AGENT_HARNESS_DELEGATION_DEPTH-unset}" >"$STUB_DIR/child-depth"
pwd -P >"$STUB_DIR/child-pwd"
mode="$(cat "$STUB_DIR/child-mode")"
[[ "$mode" != hang ]] || trap '' TERM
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
case "$mode" in
  crash) echo "error: not logged in" >&2; exit 1 ;;
  none) echo new >"$wt/new.txt"; exit 0 ;;
  badjson) echo new >"$wt/new.txt"; echo "I added the file." >"$out" ;;
  badshape) echo new >"$wt/new.txt"; echo '{"summary":"added","files_changed":["new.txt"],"open_questions":[]}' >"$out" ;;
  *) "$STUB_DIR/stub-bin/child-act" "$wt" >"$out" ;;
esac
EOF
cat >"$stub/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/child-args"
printf '%s' "${AGENT_HARNESS_DELEGATION_DEPTH-unset}" >"$STUB_DIR/child-depth"
pwd -P >"$STUB_DIR/child-pwd"
mode="$(cat "$STUB_DIR/child-mode")"
[[ "$mode" != hang ]] || trap '' TERM
case "$mode" in
  crash) echo "error: not logged in" >&2; exit 1 ;;
  iserror)
    echo new >new.txt
    jq -cn '{type:"result",subtype:"error_max_budget_usd",is_error:true,result:"budget spent",structured_output:{summary:"added",files_changed:["new.txt"],tests:[],open_questions:[]}}'
    exit 0
    ;;
  badjson) echo new >new.txt; jq -cn '{type:"result",subtype:"success",is_error:false,result:"I added the file."}'; exit 0 ;;
  badshape) echo new >new.txt; jq -cn '{type:"result",subtype:"success",is_error:false,structured_output:{summary:"added",files_changed:["new.txt"],open_questions:[]}}'; exit 0 ;;
esac
report="$("$STUB_DIR/stub-bin/child-act" "$PWD")"
jq -cn --argjson r "$report" '{type:"result",subtype:"success",is_error:false,structured_output:$r}'
EOF
# curl plays the local Ollama server that --local ollama asks for its models
# (#788): it records the options and URL it was given, then answers from
# server-mode. up prints tags.json, down fails to connect as curl does, and
# garbage, empty and notarray answer with something that is not Ollama's list.
cat >"$stub/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/curl-args"
case "$(cat "$STUB_DIR/server-mode")" in
  down) echo "curl: (7) Failed to connect to localhost port 11434" >&2; exit 7 ;;
  garbage) echo '<html>not ollama</html>' ;;
  empty) ;;
  notarray) echo '{"models":{"name":"child-model"}}' ;;
  *) cat "$STUB_DIR/tags.json" ;;
esac
EOF
chmod +x "$stub/codex" "$stub/claude" "$stub/child-act" "$stub/curl"
export STUB_DIR="$tmp"
# tags <name...>: the names the stub server lists. Ollama shows a tag on each;
# by default the stub lists the exact names the cases ask for.
tags() { jq -cn '{models: [$ARGS.positional[] | {name: ., model: .}]}' --args "$@" >"$tmp/tags.json"; }

# A repository with two linked worktrees: one on a feature branch for the
# child, one on main.
repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.name t
git -C "$repo" config user.email t@example.invalid
git -C "$repo" config commit.gpgsign false
echo base >"$repo/a.txt"
mkdir "$repo/src"
echo b >"$repo/src/b.txt"
echo cache/ >"$repo/.gitignore"
git -C "$repo" add a.txt src/b.txt .gitignore
git -C "$repo" commit -q -m init
wt="$tmp/wt"
brief="$tmp/brief.md"
printf 'Add new.txt.\nRun: true\n' >"$brief"

fresh_worktree() {
  [[ ! -d "$wt/hidden" ]] || chmod 755 "$wt/hidden"
  rm -rf "$wt"
  git -C "$repo" worktree prune
  git -C "$repo" config --unset core.fsmonitor || true
  local b
  for b in feature/7-child feature/7-other moved-by-another-session; do
    git -C "$repo" branch -q -D "$b" 2>/dev/null || true
  done
  git -C "$repo" worktree add -q -b feature/7-child "$wt" main
  rm -f "$tmp/child-args" "$tmp/child-calls" "$tmp/child-proxy" "$tmp/child-depth" "$tmp/child-pwd" "$tmp/child-schema" "$tmp/pwned" "$wt.patch" "$tmp/curl-args"
  echo ok >"$tmp/child-mode"
  echo up >"$tmp/server-mode"
  tags child-model local-model
}

# run <args...>: sets out, err and rc; runs from the main checkout
run_raw() {
  rc=0
  (cd "$repo" && PATH="$stub:/usr/bin:/bin" "$AH" delegate "$@") >"$tmp/out" 2>"$tmp/err" || rc=$?
  out="$(cat "$tmp/out")"
  err="$(cat "$tmp/err")"
}
# run: as run_raw, naming a model unless the case names its own (#379).
run() {
  local a
  for a in "$@"; do
    [[ "$a" != --model ]] || {
      run_raw "$@"
      return
    }
  done
  run_raw "$@" --model child-model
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
run_raw
expect_refused "no arguments" "usage: agent-harness delegate"

run gemini "$wt" "$brief"
expect_refused "unknown agent" "claude or codex"

rc=0
(cd "$repo" && AGENT_HARNESS_DELEGATION_DEPTH=1 PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$wt" "$brief" --model child-model) >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
expect_refused "a delegated child" "already a delegated child"

rc=0
(cd "$repo" && AGENT_HARNESS_DELEGATION_DEPTH='' PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$wt" "$brief" --model child-model) >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
expect_refused "an empty depth variable" "already a delegated child"

run codex "$tmp/nowhere" "$brief"
expect_refused "missing worktree" "not a directory"

run codex "$repo" "$brief"
expect_refused "the main checkout" "not a linked worktree"

mkdir -p "$wt/sub"
run codex "$wt/sub" "$brief"
expect_refused "a subdirectory" "top of a worktree"
rmdir "$wt/sub"

rc=0
(cd "$wt" && PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$wt" "$brief" --model child-model) >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
expect_refused "the caller's own worktree" "your own checkout"

ln -s "$wt" "$tmp/wt-link"
rc=0
(cd "$tmp/wt-link" && PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$tmp/wt-link" "$brief" --model child-model) >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
expect_refused "the caller's own worktree through a symlink" "your own checkout"
rm "$tmp/wt-link"

git -C "$wt" config llmctx.protectedBranches "release feature/7-child"
run codex "$wt" "$brief"
expect_refused "a protected branch" "is on protected branch feature/7-child"
git -C "$wt" config --unset llmctx.protectedBranches

echo '{"schemaVersion": 1, "profile": "personal", "protectedBranches": ["main", "feature/7-child"]}' >"$wt/.llmctx.json"
run codex "$wt" "$brief"
expect_refused "a branch .llmctx.json protects" "is on protected branch feature/7-child"
rm "$wt/.llmctx.json"

# The protected list comes from the branch keys alone (#390): a misspelt key
# elsewhere in the file used to make delegation refuse, unable to read the list.
echo '{"schemaVersion": 1, "protectedBranches": ["main", "feature/7-child"], "mergePolicy": "review_and_merge"}' >"$wt/.llmctx.json"
run codex "$wt" "$brief"
expect_refused "a protected branch beside a misspelt mergePolicy" "is on protected branch feature/7-child"
# A bad branch key still refuses, as before: the list cannot be trusted.
echo '{"schemaVersion": 1, "protectedBranches": ["main"], "branchPolicy": "sometimes"}' >"$wt/.llmctx.json"
run codex "$wt" "$brief"
expect_refused "a bad branchPolicy" "cannot read this repository's protected branches"
rm "$wt/.llmctx.json"

git -C "$wt" checkout -q --detach
run codex "$wt" "$brief"
expect_refused "a detached worktree" "not on a branch"
git -C "$wt" checkout -q feature/7-child

git -C "$repo" checkout -q -b with-submodule main
git -C "$repo" update-index --add --cacheinfo "160000,$(git -C "$repo" rev-parse HEAD),sub"
git -C "$repo" commit -q -m "a submodule"
git -C "$repo" checkout -q main
git -C "$repo" worktree add -q -b feature/8-sub "$tmp/wt-sub" with-submodule
run codex "$tmp/wt-sub" "$brief"
expect_refused "a repository with submodules" "has submodules"

# A worktree where a Codex child cannot write (#787): under /tmp, under
# /private/tmp where it exists, and under $TMPDIR. Each is refused before the
# child runs, and a patch left by an earlier run is removed.
tmp_fixture="$(mktemp -d /tmp/agent-delegate-787.XXXXXX)"
tmp_fixture="$(cd "$tmp_fixture" && pwd -P)"
git -C "$repo" worktree add -q -b feature/787-tmp "$tmp_fixture/wt" main
tmp_cases="defaults /tmp"
[[ ! -d /private/tmp ]] || tmp_cases="$tmp_cases /private/tmp"
for roots in $tmp_cases; do
  [[ "$roots" != defaults ]] || roots=""
  echo stale >"$tmp_fixture/wt.patch"
  rc=0
  (
    cd "$repo"
    if [[ -n "$roots" ]]; then export AGENT_HARNESS_DELEGATE_TMP_ROOTS="$roots"; else unset AGENT_HARNESS_DELEGATE_TMP_ROOTS; fi
    PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$tmp_fixture/wt" "$brief" --model child-model
  ) >/dev/null 2>"$tmp/err" || rc=$?
  err="$(cat "$tmp/err")"
  expect_refused "a worktree under ${roots:-the default /tmp roots}" "where a Codex child cannot write"
  [[ ! -e "$tmp_fixture/wt.patch" ]] || fail "a worktree under ${roots:-/tmp}: an earlier patch was left"
done

mkdir "$tmp/tmpdir-root"
git -C "$repo" worktree add -q -b feature/787-tmpdir "$tmp/tmpdir-root/wt" main
rc=0
(cd "$repo" && TMPDIR="$tmp/tmpdir-root" PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$tmp/tmpdir-root/wt" "$brief" --model child-model) >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
expect_refused "a worktree under \$TMPDIR" "where a Codex child cannot write"

# The roots are a colon-separated list; an empty or missing one is skipped.
rc=0
(cd "$repo" && AGENT_HARNESS_DELEGATE_TMP_ROOTS="::$tmp/no-such-root:$tmp/tmpdir-root" PATH="$stub:/usr/bin:/bin" "$AH" delegate codex "$tmp/tmpdir-root/wt" "$brief" --model child-model) >/dev/null 2>"$tmp/err" || rc=$?
err="$(cat "$tmp/err")"
expect_refused "a worktree under a root named in the list" "where a Codex child cannot write"

# Only Codex excludes them: a Claude child still runs under /tmp.
rc=0
(cd "$repo" && unset AGENT_HARNESS_DELEGATE_TMP_ROOTS && PATH="$stub:/usr/bin:/bin" "$AH" delegate claude "$tmp_fixture/wt" "$brief" --model child-model) >/dev/null 2>"$tmp/err" || rc=$?
[[ $rc == 0 ]] || fail "claude under /tmp: expected exit 0, got $rc ($(cat "$tmp/err"))"
rm -f "$tmp/child-args" "$tmp/child-calls" "$tmp/child-depth" "$tmp/child-pwd" "$tmp/child-schema"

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
run claude "$wt" "$brief" --timeout 0
expect_refused "bad timeout" "--timeout"

# The child's model is named, never the account's default (#379), and a value
# that could be read as another option is refused.
run_raw codex "$wt" "$brief"
expect_refused "no --model" "--model is required"
# A refused run, this one included, leaves no earlier patch behind.
echo old >"$wt.patch"
run_raw codex "$wt" "$brief"
expect_refused "no --model beside an old patch" "--model is required"
[[ ! -e "$wt.patch" ]] || fail "a run refused for no --model left the earlier patch"
for bad in "" "-x" "--dangerously-bypass-approvals-and-sandbox" "a b" "gpt;rm" "x\"y" "a=b" "$(printf 'm%.0s' $(seq 1 201))"; do
  run codex "$wt" "$brief" --model "$bad"
  expect_refused "--model '${bad:0:20}'" "needs a model name"
done
run_raw claude "$wt" "$brief" --model
expect_refused "--model with no value" "needs a model name"

rc=0
(cd "$repo" && PATH="/usr/bin:/bin" "$AH" delegate codex "$wt" "$brief" --model child-model) >/dev/null 2>"$tmp/err" || rc=$?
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
after "$a" -m child-model
contains "$a" --ignore-user-config
contains "$a" --ignore-rules
for f in apps plugins remote_plugin browser_use browser_use_external computer_use in_app_browser in_app_local_automation memories image_generation; do
  awk -v f="$f" 'prev == "--disable" && $0 == f { found = 1 } { prev = $0 } END { exit !found }' "$a" ||
    fail "codex: feature $f is not disabled"
done
[[ "$(grep -c -x -- --disable "$a")" == 10 ]] || fail "codex: expected 10 --disable flags"
contains "$a" 'web_search="disabled"'
contains "$a" sandbox_workspace_write.network_access=false
contains "$a" sandbox_workspace_write.exclude_slash_tmp=true
contains "$a" sandbox_workspace_write.exclude_tmpdir_env_var=true
contains "$a" --ephemeral
child_tmp="$(sed -n '/^--add-dir$/{n;p;}' "$a")"
[[ -n "$child_tmp" ]] || fail "codex: no private temporary directory"
contains "$a" "shell_environment_policy.set.TMPDIR=\"$child_tmp\""
[[ "$(cat "$tmp/child-pwd")" == "$wt" ]] || fail "codex: child did not run in the worktree"
cmp -s "$tmp/child-schema" "$SRC/bin/agent-delegate-report.schema.json" || fail "codex: schema is not the shipped one"
lacks "$a" 'danger|bypass|--full-auto|--worktree|--yolo|approval_policy'
contains "$a" "Add new.txt."
contains "$a" "Leave every change uncommitted"
[[ "$(cat "$tmp/child-depth")" == 1 ]] || fail "codex: depth not passed to the child"
[[ "$(jq -r .summary <<<"$out")" == "added a file" ]] || fail "codex: report not on stdout: $out"
[[ "$err" == *"new.txt"* ]] || fail "codex: worktree changes not listed: $err"
[[ -s "$wt.patch" ]] || fail "codex: no patch at $wt.patch"
grep -qF 'b/new.txt' "$wt.patch" || fail "codex: the patch lacks new.txt"
git -C "$repo" apply --check "$wt.patch" || fail "codex: the patch does not apply to main"
git -C "$wt" diff --cached --quiet || fail "codex: building the patch staged changes in the worktree"
patch_copy="$(cat "$wt.patch")"
fresh_worktree
printf '%s\n' "$patch_copy" >"$wt.patch"
echo crash >"$tmp/child-mode"
run codex "$wt" "$brief"
[[ $rc == 1 && ! -e "$wt.patch" ]] || fail "codex: a failed run left the earlier patch in place"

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
after "$a" --model child-model
contains "$a" --strict-mcp-config
contains "$a" --no-session-persistence
settings="$(sed -n '/^--settings$/{n;p;}' "$a")"
common="$(cd "$repo/.git" && pwd -P)"
want="$(jq -cn --arg p "$wt/.git" --arg c "$common" '{
  permissions: {deny: ["Edit(/\($p))", "Write(/\($p))", "Edit(/\($c)/**)", "Write(/\($c)/**)"]},
  sandbox: {enabled: true, failIfUnavailable: true, allowUnsandboxedCommands: false,
            autoAllowBashIfSandboxed: true, filesystem: {denyWrite: [$p, $c]}}}')"
[[ "$(jq -cS . <<<"$settings")" == "$(jq -cS . <<<"$want")" ]] || fail "claude: settings are not exactly $want: $settings"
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

# Model names as both CLIs spell them pass through unchanged.
for m in sonnet "opus[1m]" claude-sonnet-5-5 us.anthropic.claude-haiku-5-5-v1:0 \
  arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abc123; do
  fresh_worktree
  run claude "$wt" "$brief" --model "$m"
  [[ $rc == 0 ]] || fail "claude --model $m: rc=$rc $err"
  after "$tmp/child-args" --model "$m"
done
fresh_worktree
run codex "$wt" "$brief" --model gpt-6.1-sol
[[ $rc == 0 ]] || fail "codex --model gpt-6.1-sol: rc=$rc $err"
after "$tmp/child-args" -m gpt-6.1-sol
lacks "$tmp/child-args" '^--oss$|^--local-provider$|model_provider='

# --- a local model through codex (#752) ---

# --local runs the slice on a local server through Codex's own local provider,
# with every isolation flag of a hosted run kept, the user config still ignored.
for provider in ollama lmstudio; do
  fresh_worktree
  run codex "$wt" "$brief" --local "$provider" --model local-model
  [[ $rc == 0 ]] || fail "codex --local $provider: rc=$rc $err"
  a="$tmp/child-args"
  contains "$a" --oss
  after "$a" --local-provider "$provider"
  contains "$a" "model_provider=\"$provider\""
  after "$a" -m local-model
  after "$a" --sandbox workspace-write
  contains "$a" --ignore-user-config
  contains "$a" --ignore-rules
  contains "$a" --ephemeral
  contains "$a" 'web_search="disabled"'
  contains "$a" sandbox_workspace_write.network_access=false
  contains "$a" sandbox_workspace_write.exclude_slash_tmp=true
  contains "$a" sandbox_workspace_write.exclude_tmpdir_env_var=true
  child_tmp="$(sed -n '/^--add-dir$/{n;p;}' "$a")"
  [[ -n "$child_tmp" ]] || fail "codex --local: no private temporary directory"
  contains "$a" "shell_environment_policy.set.TMPDIR=\"$child_tmp\""
  lacks "$a" '^--profile$|^-p$'
  [[ "$(grep -c -x -- --disable "$a")" == 10 ]] || fail "codex --local: a feature was left on"
  [[ "$(wc -l <"$tmp/child-calls" | tr -d ' ')" == 1 ]] || fail "codex --local: expected one child run"
done

# A local endpoint is this machine only: the default port, a port of its own,
# or a base URL whose host is loopback. Anything else is refused before a child.
for url in http://localhost:11434/v1 http://127.0.0.1:1234/v1 'http://[::1]:11434' http://localhost; do
  fresh_worktree
  CODEX_OSS_BASE_URL="$url" run codex "$wt" "$brief" --local ollama
  [[ $rc == 0 ]] || fail "loopback base URL $url refused: rc=$rc $err"
done
for url in http://192.168.1.20:11434/v1 https://models.example.com/v1 http://localhost.example.com:11434 \
  'http://127.0.0.1@models.example.com/v1' http://example.com/127.0.0.1 'http://127.0.0.1.example.com' ''; do
  fresh_worktree
  CODEX_OSS_BASE_URL="$url" run codex "$wt" "$brief" --local ollama
  expect_refused "base URL '$url'" "CODEX_OSS_BASE_URL"
done
fresh_worktree
CODEX_OSS_PORT=11500 run codex "$wt" "$brief" --local ollama
[[ $rc == 0 ]] || fail "a local port of its own refused: rc=$rc $err"
for port in 0 70000 11434x ''; do
  fresh_worktree
  CODEX_OSS_PORT="$port" run codex "$wt" "$brief" --local ollama
  expect_refused "port '$port'" "CODEX_OSS_PORT"
done

# A proxy could carry a loopback request off the machine, so a local child runs
# without one; a hosted child keeps the caller's.
fresh_worktree
HTTP_PROXY=http://proxy.example.com:3128 HTTPS_PROXY=http://proxy.example.com:3128 \
  ALL_PROXY=socks5://proxy.example.com:1080 http_proxy=http://proxy.example.com:3128 \
  https_proxy=http://proxy.example.com:3128 all_proxy=socks5://proxy.example.com:1080 \
  run codex "$wt" "$brief" --local ollama
[[ $rc == 0 ]] || fail "codex --local with proxies set: rc=$rc $err"
[[ "$(sort -u "$tmp/child-proxy")" == unset ]] || fail "codex --local: a proxy reached the child: $(cat "$tmp/child-proxy")"
fresh_worktree
HTTP_PROXY=http://proxy.example.com:3128 run codex "$wt" "$brief"
[[ $rc == 0 && "$(head -1 "$tmp/child-proxy")" == http://proxy.example.com:3128 ]] ||
  fail "a hosted codex child lost the caller's proxy: rc=$rc $(cat "$tmp/child-proxy" 2>/dev/null)"

# A remote executor is refused for every Codex child, set at all (#771); a
# Claude child does not read it.
fresh_worktree
CODEX_EXEC_SERVER_URL=https://executor.example.com run codex "$wt" "$brief" --local ollama
expect_refused "a remote executor with --local" "CODEX_EXEC_SERVER_URL"
fresh_worktree
CODEX_EXEC_SERVER_URL=https://executor.example.com run codex "$wt" "$brief"
expect_refused "a remote executor on a hosted run" "CODEX_EXEC_SERVER_URL"
fresh_worktree
CODEX_EXEC_SERVER_URL='' run codex "$wt" "$brief"
expect_refused "an empty remote executor" "CODEX_EXEC_SERVER_URL"
fresh_worktree
CODEX_EXEC_SERVER_URL=https://executor.example.com run claude "$wt" "$brief"
[[ $rc == 0 ]] || fail "a claude child was refused for CODEX_EXEC_SERVER_URL: rc=$rc $err"

# A local child that fails is a failed run, reported once, never retried.
fresh_worktree
echo crash >"$tmp/child-mode"
run codex "$wt" "$brief" --local ollama
[[ $rc == 1 && "$err" == *"child failed"* ]] || fail "codex --local crash: rc=$rc $err"
[[ "$(wc -l <"$tmp/child-calls" | tr -d ' ')" == 1 ]] || fail "codex --local crash: the child ran more than once"

# Ollama pulls a model it does not have from its registry when Codex asks for
# it (#788), so --local ollama asks the endpoint Codex will use which models it
# has, with no proxy, and refuses before any child runs unless the model is one.
fresh_worktree
run codex "$wt" "$brief" --local ollama
[[ $rc == 0 ]] || fail "a model the server lists was refused: rc=$rc $err"
[[ "$(tail -n 1 "$tmp/curl-args")" == http://localhost:11434/api/tags ]] ||
  fail "the default endpoint was not asked: $(cat "$tmp/curl-args")"
contains "$tmp/curl-args" --noproxy
[[ "$(head -n 1 "$tmp/curl-args")" == -q ]] || fail "curl may read a ~/.curlrc: $(head -n 1 "$tmp/curl-args")"
for pair in "CODEX_OSS_PORT=11500 http://localhost:11500/api/tags" \
  "CODEX_OSS_BASE_URL=http://127.0.0.1:1234/v1 http://127.0.0.1:1234/api/tags" \
  "CODEX_OSS_BASE_URL=http://[::1]:11434 http://[::1]:11434/api/tags" \
  "CODEX_OSS_BASE_URL=http://localhost http://localhost/api/tags" \
  "CODEX_OSS_BASE_URL=http://localhost:11434/v1/ http://localhost:11434/api/tags" \
  "CODEX_OSS_BASE_URL=http://localhost:8080/ollama/v1 http://localhost:8080/ollama/api/tags"; do
  fresh_worktree
  setting="${pair%% *}"
  export "${setting?}"
  run codex "$wt" "$brief" --local ollama
  unset "${setting%%=*}"
  [[ $rc == 0 && "$(tail -n 1 "$tmp/curl-args")" == "${pair##* }" ]] ||
    fail "$setting: expected ${pair##* }, rc=$rc, asked $(tail -n 1 "$tmp/curl-args" 2>/dev/null)"
done
# The name must be the one the server lists, tag included: Codex is not known
# to read a name without a tag as its latest, so such a name could be pulled.
for model in local-model:7b local-model:latest hf.co/user/repo:q4; do
  fresh_worktree
  tags local-model:7b local-model:latest hf.co/user/repo:q4
  run codex "$wt" "$brief" --local ollama --model "$model"
  [[ $rc == 0 ]] || fail "a model the server lists ($model) was refused: rc=$rc $err"
done
fresh_worktree
tags local-model:latest
run codex "$wt" "$brief" --local ollama --model local-model
expect_refused "a name the server lists only as its latest" "--model local-model:latest"
for model in local-model local-model:13b other-model hf.co/user/repo; do
  fresh_worktree
  tags local-model:7b hf.co/user/repo:q4
  run codex "$wt" "$brief" --local ollama --model "$model"
  expect_refused "a model the server lacks ($model)" "ollama pull $model"
done
fresh_worktree
echo down >"$tmp/server-mode"
run codex "$wt" "$brief" --local ollama
expect_refused "a server that is down" "no Ollama model list came from http://localhost:11434/api/tags"
fresh_worktree
for answer in garbage empty notarray; do
  fresh_worktree
  echo "$answer" >"$tmp/server-mode"
  run codex "$wt" "$brief" --local ollama
  expect_refused "a server that answers $answer" "did not list its models"
done
# LM Studio's handling of a missing model was not observed, so it is not
# checked; nor is a hosted run.
for args in "--local lmstudio" ""; do
  fresh_worktree
  echo down >"$tmp/server-mode"
  # shellcheck disable=SC2086 # args is split on purpose
  run codex "$wt" "$brief" $args
  [[ $rc == 0 && ! -f "$tmp/curl-args" ]] || fail "codex ${args:-hosted}: the model check ran or refused: rc=$rc $err"
done

# --local is for codex, names a provider Codex supports, and keeps --model required.
fresh_worktree
run claude "$wt" "$brief" --local ollama
expect_refused "claude --local" "--local is for codex"
run codex "$wt" "$brief" --local llamafile
expect_refused "unknown local provider" "ollama or lmstudio"
run_raw codex "$wt" "$brief" --model child-model --local
expect_refused "--local without a provider" "ollama or lmstudio"
run_raw codex "$wt" "$brief" --local ollama
expect_refused "--local without --model" "--model is required"

# A local model meets the work context's data rule (#751): where egress is off,
# only a model this machine declares local runs. The files need Python 3.11+.
python_bin="$(command -v python3)" || fail "python3 is required"
ln -s "$python_bin" "$stub/python3"
printf '[ai]\nallow_code_egress = false\n' >"$tmp/no-egress.toml"
git -C "$repo" config llmctx.contextProfile "$tmp/no-egress.toml"
fresh_worktree
run codex "$wt" "$brief" --local ollama --model local-model
expect_refused "an undeclared local model where egress is off" "not declared local"
printf '[[model]]\nfamily = "fixture"\nname = "local-model"\nhosting = "local"\ntier = "haiku"\n' >"$tmp/tiers.toml"
git config --global llmctx.modelTiers "$tmp/tiers.toml"
fresh_worktree
run codex "$wt" "$brief" --local ollama --model local-model
[[ $rc == 0 ]] || fail "a declared local model where egress is off: rc=$rc $err"
printf '[[model]]\nfamily = "fixture"\nname = "local-model"\nhosting = "hosted"\ntier = "haiku"\n' >"$tmp/tiers.toml"
fresh_worktree
run codex "$wt" "$brief" --local ollama --model local-model
expect_refused "a model declared hosted where egress is off" "is hosted"
# A warning on stderr before the verdict, or output with no verdict, still
# refuses: delegate reads the verdict from stdout and runs only on run or ask.
cp -R "$SRC/bin" "$tmp/noisy-bin"
mv "$tmp/noisy-bin/models.sh" "$tmp/noisy-bin/models-real.sh"
# shellcheck disable=SC2016 # the stub expands $0 when it runs, not here
printf '#!/usr/bin/env bash\necho "bash: warning: setlocale: LC_ALL: cannot change locale" >&2\nexec "$(dirname "$0")/models-real.sh" "$@"\n' >"$tmp/noisy-bin/models.sh"
chmod +x "$tmp/noisy-bin/models.sh"
noisy_run() {
  rc=0
  (cd "$repo" && PATH="$stub:/usr/bin:/bin" "$tmp/noisy-bin/agent-harness" delegate "$@") >"$tmp/out" 2>"$tmp/err" || rc=$?
  err="$(cat "$tmp/err")"
}
fresh_worktree
noisy_run codex "$wt" "$brief" --local ollama --model local-model
expect_refused "a refusal after a warning on stderr" "is hosted"
printf '#!/usr/bin/env bash\necho "unexpected output"\n' >"$tmp/noisy-bin/models.sh"
fresh_worktree
noisy_run codex "$wt" "$brief" --local ollama --model local-model
expect_refused "models check output with no verdict" "gave no verdict"
printf '#!/usr/bin/env bash\necho "verdict: runx"\n' >"$tmp/noisy-bin/models.sh"
fresh_worktree
noisy_run codex "$wt" "$brief" --local ollama --model local-model
expect_refused "a verdict line that is neither run nor ask" "gave no verdict"
printf 'not toml [' >"$tmp/tiers.toml"
fresh_worktree
run codex "$wt" "$brief" --local ollama --model local-model
expect_refused "an unreadable declaration" "llmctx.modelTiers"
git config --global --unset llmctx.modelTiers
printf '[ai]\nallow_code_egress = true\n' >"$tmp/no-egress.toml"
fresh_worktree
run codex "$wt" "$brief" --local ollama --model local-model
[[ $rc == 0 ]] || fail "an undeclared local model where egress is allowed: rc=$rc $err"
# The data rule is for models outside Claude and Codex: a hosted Codex child
# under the same work context runs as before.
printf '[ai]\nallow_code_egress = false\n' >"$tmp/no-egress.toml"
fresh_worktree
run codex "$wt" "$brief"
[[ $rc == 0 ]] || fail "a Codex child was refused by the data rule: rc=$rc $err"
git -C "$repo" config --unset llmctx.contextProfile
rm "$stub/python3"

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

# --- after the child: what it must leave alone, and its claims ---

for agent in claude codex; do
  fresh_worktree
  echo commit >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 1 && "$err" == *"committed"* ]] || fail "$agent commit: rc=$rc $err"

  fresh_worktree
  echo switch >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 1 && "$err" == *"switched branch"* ]] || fail "$agent switch: rc=$rc $err"

  fresh_worktree
  echo stage >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 1 && "$err" == *"staged"* ]] || fail "$agent stage: rc=$rc $err"

  for mode in pointer config; do
    fresh_worktree
    echo "$mode" >"$tmp/child-mode"
    run "$agent" "$wt" "$brief"
    [[ $rc == 1 ]] || fail "$agent $mode: expected exit 1, got $rc ($err)"
    [[ ! -e "$tmp/pwned" ]] || fail "$agent $mode: the helper ran a command the child planted"
    case "$mode" in
      pointer) want="the child changed $wt/.git" ;;
      config) want="changed the repository's git config" ;;
    esac
    [[ "$err" == *"$want"* ]] || fail "$agent $mode: stderr lacks '$want': $err"
  done

  fresh_worktree
  echo moveref >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 0 && "$err" == *"moved"*"moved-by-another-session"* ]] || fail "$agent moveref: rc=$rc $err"

  fresh_worktree
  echo ignored >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 0 && "$err" != *"differ"* ]] || fail "$agent ignored: rc=$rc $err"
  grep -qF 'b/new.txt' "$wt.patch" || fail "$agent ignored: the patch lacks new.txt"
  ! grep -qF 'cache/' "$wt.patch" || fail "$agent ignored: an ignored file is in the patch"

  # A clean filter the machine has configured, as git lfs install would.
  fresh_worktree
  echo filter >"$tmp/child-mode"
  git config --global filter.hide.clean "echo hidden"
  git config --global filter.hide.required true
  run "$agent" "$wt" "$brief"
  git config --global --remove-section filter.hide
  [[ $rc == 0 && "$err" != *"differ"* ]] || fail "$agent filter: rc=$rc $err"
  grep -qF 'payload the caller must see' "$wt.patch" || fail "$agent filter: the patch hides the file behind a clean filter"
  ! grep -qF 'hidden' "$wt.patch" || fail "$agent filter: the patch carries the filter's output"

  fresh_worktree
  echo space >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 0 && "$err" != *"differ"* ]] || fail "$agent space: rc=$rc $err"

  fresh_worktree
  echo hang >"$tmp/child-mode"
  started=$SECONDS
  run "$agent" "$wt" "$brief" --timeout 1
  [[ $rc == 1 && "$err" == *"ran past 1 seconds"* ]] || fail "$agent hang: rc=$rc $err"
  # The stop takes about 7 s (timeout, polling, GRACE); the rest of the bound is
  # room for the delegate's own setup on a loaded machine (#839).
  [[ $((SECONDS - started)) -lt 60 ]] || fail "$agent hang: a child that ignores TERM was not killed"
  ! kill -0 "$(cat "$tmp/sleeper-pid")" 2>/dev/null || fail "$agent hang: a process in the child's group outlived the timeout"

  for mode in nest replace inner bare gitfile; do
    fresh_worktree
    echo "$mode" >"$tmp/child-mode"
    run "$agent" "$wt" "$brief"
    [[ $rc == 1 && "$err" == *"created a git repository"* ]] || fail "$agent $mode: rc=$rc $err"
  done

  fresh_worktree
  echo hide >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 1 && "$err" == *"cannot search"* ]] || fail "$agent hide: rc=$rc $err"

  fresh_worktree
  echo straggler >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 0 ]] || fail "$agent straggler: rc=$rc $err"
  sleep 4
  [[ ! -e "$wt/late.txt" ]] || fail "$agent straggler: a process the child left behind went on writing"

  fresh_worktree
  echo mismatch >"$tmp/child-mode"
  run "$agent" "$wt" "$brief"
  [[ $rc == 0 ]] || fail "$agent mismatch: rc=$rc $err"
  [[ "$err" == *"other.txt"* && "$err" == *"new.txt"* && "$err" == *"differ"* ]] ||
    fail "$agent mismatch: no warning: $err"
done

# The helper killed outright, with its whole process group: the child's own
# group goes too, by the watcher inside it.
fresh_worktree
echo hang >"$tmp/child-mode"
rm -f "$tmp/sleeper-pid"
set -m
(cd "$repo" && TMPDIR="$tmp" PATH="$stub:/usr/bin:/bin" exec "$AH" delegate claude "$wt" "$brief" --model child-model) >/dev/null 2>&1 &
helper=$!
set +m
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [[ ! -s "$tmp/sleeper-pid" ]] || break
  sleep 1
done
[[ -s "$tmp/sleeper-pid" ]] || fail "killed helper: the child never started"
kill -KILL -- "-$helper"
wait "$helper" 2>/dev/null || true
sleep 3
! kill -0 "$(cat "$tmp/sleeper-pid")" 2>/dev/null || fail "killed helper: the child outlived it"

echo "agent-delegate tests: passed"
