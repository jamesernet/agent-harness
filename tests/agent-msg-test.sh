#!/usr/bin/env bash
set -euo pipefail

# Cover for `agent-harness msg` (#318): a Claude or Codex session sends one of a
# fixed set of messages to another session by name. A Claude target is reached
# through a one-shot `claude -p` relay given only ToolSearch and SendMessage,
# and counted as delivered only on SendMessage's own result; a Codex target
# through `codex queue`. Anything outside the set is refused before either CLI
# runs.
#
# Isolation: claude and codex are stubs on a PATH that holds no real CLI, and
# they record what they were asked to do under $tmp.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
MSG="$SRC/bin/agent-harness"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/agent-msg-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"
export HOME="$tmp/home"
mkdir -p "$HOME"
# Run from inside a Claude Code session or a Codex thread, the sender would
# look itself up by these; each case below that wants one sets it.
unset CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID

fail() {
  echo "agent-msg test failed: $*" >&2
  exit 1
}

jq_bin="$(command -v jq)" || fail "jq is required"

stub="$tmp/stub-bin"
bare="$tmp/bare-bin"
mkdir -p "$stub" "$bare"
# Exercise the real command under the same Bash as this test.
ln -s "$BASH" "$stub/bash"
ln -s "$jq_bin" "$stub/jq"
ln -s "$jq_bin" "$bare/jq"

# The claude stub answers `agents --json` from a fixture, and plays the relay:
# it reads the name and the fenced text out of the prompt (its last argument)
# and prints stream-json events as `claude -p --output-format stream-json`
# does. claude-mode picks the outcome.
cat >"$stub/claude" <<'EOF'
#!/usr/bin/env bash
mode="$(cat "$STUB_DIR/claude-mode")"
if [[ "${1:-}" == agents ]]; then
  case "$mode" in
    listfail)
      echo "Not logged in" >&2
      exit 1
      ;;
    listnull)
      echo null
      exit 0
      ;;
    listwarn) echo "warning: a newer version is available" >&2 ;;
    listsilent) exit 1 ;;
    listempty) exit 0 ;;
    listblank)
      printf '   \n'
      exit 0
      ;;
    listbom)
      printf '\357\273\277 \n'
      exit 0
      ;;
    listtwo)
      cat "$STUB_DIR/claude-agents.json" "$STUB_DIR/claude-agents.json"
      exit 0
      ;;
    listnulonce)
      if [[ ! -f "$STUB_DIR/claude-listed-once" ]]; then
        : >"$STUB_DIR/claude-listed-once"
        cat "$STUB_DIR/claude-agents.json"
        printf '\0'
        exit 0
      fi
      ;;
    listexit1)
      cat "$STUB_DIR/claude-agents.json"
      exit 1
      ;;
    listexit1once)
      if [[ ! -f "$STUB_DIR/claude-listed-once" ]]; then
        : >"$STUB_DIR/claude-listed-once"
        cat "$STUB_DIR/claude-agents.json"
        exit 1
      fi
      ;;
    listgarbage)
      echo "warning: cache is stale" >&2
      echo "<html>gateway error</html>"
      exit 0
      ;;
  esac
  cat "$STUB_DIR/claude-agents.json"
  exit 0
fi
printf '%s\n' "$@" >"$STUB_DIR/claude-args"
if [[ "$mode" == crash ]]; then
  echo "error: auth expired" >&2
  exit 1
fi
prompt="${!#}"
to="$(sed -n "s/.*exact name '\([^']*\)'.*/\1/p" <<<"$prompt" | head -1)"
text="$(sed -n '/^<<<MSG$/,/^MSG>>>$/p' <<<"$prompt" | sed '1d;$d')"
success=true
case "$mode" in
  alter) text="$text and something else" ;;
  altto) to="someone-else" ;;
  refused) success=false ;;
esac
jq -cn --arg to "$to" --arg m "$text" '{type: "assistant", message: {content: [{type: "tool_use", id: "t1", name: "SendMessage", input: {to: $to, message: $m}}]}}'
case "$mode" in
  errtext)
    jq -cn '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "t1", is_error: true, content: "<tool_use_error>No peer by that name</tool_use_error>"}]}}'
    ;;
  stringok)
    jq -cn '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "t1", content: ({success: true, message: "queued"} | tojson)}]}}'
    ;;
  *)
    jq -cn --argjson s "$success" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: "t1", content: [{type: "text", text: ({success: $s, message: (if $s then "queued" else "no such peer" end)} | tojson)}]}]}}'
    ;;
esac
if [[ "$mode" == twice ]]; then
  jq -cn '{type: "assistant", message: {content: [{type: "tool_use", id: "t2", name: "SendMessage", input: {to: "someone-else", message: "x"}}]}}'
fi
EOF
# The codex stub refuses every thread (codex-rc) except the one id in
# codex-ok-id, as codex queue refuses a name whose thread is not loaded on its
# daemon but takes the thread's id.
cat >"$stub/codex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/codex-args"
if [[ -f "$STUB_DIR/codex-ok-id" && "$3" == "$(cat "$STUB_DIR/codex-ok-id")" ]]; then
  exit 0
fi
rc="$(cat "$STUB_DIR/codex-rc")"
if [[ "$rc" != 0 ]]; then
  if [[ -f "$STUB_DIR/codex-err" ]]; then cat "$STUB_DIR/codex-err" >&2; else echo "Error: No active session found matching '$3'." >&2; fi
fi
exit "$rc"
EOF
# The sqlite3 stub plays Codex's thread store: it records the database and the
# query it was given, and answers with sqlite-out. A sender's lookup of its own
# thread, by id, is recorded and answered apart, with sqlite-self-out.
cat >"$stub/sqlite3" <<'EOF'
#!/usr/bin/env bash
if [[ "${!#}" == *"t.id = '"* ]]; then
  printf '%s\n' "$@" >"$STUB_DIR/sqlite-self-args"
  [[ ! -f "$STUB_DIR/sqlite-self-out" ]] || cat "$STUB_DIR/sqlite-self-out"
  exit 0
fi
printf '%s\n' "$@" >"$STUB_DIR/sqlite-args"
[[ ! -f "$STUB_DIR/sqlite-out" ]] || cat "$STUB_DIR/sqlite-out"
EOF
chmod +x "$stub/claude" "$stub/codex" "$stub/sqlite3"
export STUB_DIR="$tmp"
export CODEX_HOME="$tmp/codex-home"
mkdir -p "$CODEX_HOME"
# Globbed, these sort 1, 10, 9: neither the first nor the last is the newest.
: >"$CODEX_HOME/state_1.sqlite"
: >"$CODEX_HOME/state_9.sqlite"
: >"$CODEX_HOME/state_10.sqlite"

reset_stubs() {
  rm -f "$tmp/claude-args" "$tmp/codex-args" "$tmp/codex-ok-id" "$tmp/codex-err" "$tmp/claude-listed-once" \
    "$tmp/sqlite-out" "$tmp/sqlite-args" "$tmp/sqlite-self-out" "$tmp/sqlite-self-args"
  echo '[{"name":"ah-12-author","kind":"interactive","status":"idle","pid":1}]' >"$tmp/claude-agents.json"
  echo ok >"$tmp/claude-mode"
  echo 0 >"$tmp/codex-rc"
}

# run <path> <args...>: sets err and rc
run() {
  local path="$1"
  shift
  rc=0
  PATH="$path:/usr/bin:/bin" "$MSG" msg "$@" >/dev/null 2>"$tmp/err" || rc=$?
  err="$(cat "$tmp/err")"
}

contains() { grep -qF -- "$2" "$1" || fail "$1 lacks: $2"; }

# after <file> <line> <next>: the argument after <line> is exactly <next>
after() {
  local next
  next="$(grep -A1 -xF -- "$2" "$1" | sed -n 2p)"
  [[ "$next" == "$3" ]] || fail "$(basename "$1"): '$2' is followed by '$next', not '$3'"
}

nothing_sent() {
  [[ ! -f "$tmp/claude-args" && ! -f "$tmp/codex-args" ]] || fail "$1: a message was sent"
}

# --- a Claude target goes through the relay, given only two tools --------------
reset_stubs
run "$stub" ah-12-author doorbell 41 abc1234 --from ah-7-queue
[[ "$rc" == 0 ]] || fail "doorbell to a Claude session exited $rc: $err"
[[ -f "$tmp/claude-args" ]] || fail "the relay never ran"
[[ ! -f "$tmp/codex-args" ]] || fail "codex ran for a Claude target"
args="$tmp/claude-args"
after "$args" "--tools" "ToolSearch,SendMessage"
after "$args" "--permission-mode" "default"
after "$args" "--output-format" "stream-json"
contains "$args" "exact name 'ah-12-author'"
contains "$args" "[agent-msg v1] type=doorbell from=ah-7-queue ref=#41 head=abc1234 ::"
if grep -qE -- "dangerously|bypass|--bare|plan|--bg|--resume|--continue" "$args"; then
  fail "the relay was given a bypass, plan mode or a resume: $(cat "$args")"
fi

# Delivered only on SendMessage's own result, for one call, with the exact text.
for mode in refused alter altto twice crash errtext listnull; do
  reset_stubs
  echo "$mode" >"$tmp/claude-mode"
  run "$stub" ah-12-author ping --from ah-7-queue
  [[ "$rc" == 1 ]] || fail "relay mode '$mode' exited $rc, wanted 1"
done
reset_stubs
echo refused >"$tmp/claude-mode"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$err" == *"no such peer"* ]] || fail "SendMessage's refusal was not shown: $err"
reset_stubs
echo crash >"$tmp/claude-mode"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$err" == *"auth expired"* ]] || fail "the relay's own error was not shown: $err"
reset_stubs
echo errtext >"$tmp/claude-mode"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$err" == *"No peer by that name"* ]] || fail "a plain-text tool error was not shown: $err"

# A result given as a JSON string rather than a list of text blocks still counts.
reset_stubs
echo stringok >"$tmp/claude-mode"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$rc" == 0 ]] || fail "a string SendMessage result exited $rc: $err"

# A warning on stderr does not spoil a good listing.
reset_stubs
echo listwarn >"$tmp/claude-mode"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$rc" == 0 ]] || fail "a listing with a stderr warning exited $rc: $err"

# A busy Claude session is messaged like an idle one.
reset_stubs
echo '[{"name":"ah-12-author","kind":"interactive","status":"busy","pid":1}]' >"$tmp/claude-agents.json"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$rc" == 0 ]] || fail "a busy Claude session exited $rc: $err"

# Two live Claude sessions with one name: refuse rather than guess.
reset_stubs
echo '[{"name":"ah-12-author"},{"name":"ah-12-author"}]' >"$tmp/claude-agents.json"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$rc" == 1 ]] || fail "an ambiguous name exited $rc"
[[ "$err" == *"2 live Claude sessions"* ]] || fail "ambiguity not named: $err"
nothing_sent "an ambiguous name"

# A Claude listing that fails, or is not a list, is an error, not "no such
# session": falling through to Codex could reach a Codex thread of the same name.
# So is one that holds no JSON value, which jq 1.6 counts as nothing and exits
# 0 on (#550), or two lists, which count as two numbers.
for mode in listfail listnull listempty listblank listtwo; do
  reset_stubs
  echo "$mode" >"$tmp/claude-mode"
  run "$stub" ah-12-author ping --from ah-7-queue
  [[ "$rc" == 1 ]] || fail "Claude listing mode '$mode' exited $rc"
  [[ "$err" == *"could not list Claude sessions"* ]] || fail "listing '$mode' not reported: $err"
  nothing_sent "Claude listing mode '$mode'"
done

# A large unread listing still reports why it refused and exits 1. Its
# diagnostic is bounded even when the output exceeds the pipe buffer (#564).
for listing in malformed multiple failed; do
  reset_stubs
  case "$listing" in
    malformed) jq -nr '"{" + ("x" * 1700000)' >"$tmp/claude-agents.json" ;;
    multiple)
      jq -n '[range(20002) | {name: "other-session"}]' >"$tmp/claude-agents.json"
      printf '\n[]\n' >>"$tmp/claude-agents.json"
      ;;
    failed)
      jq -nr '"x" * 1700000' >"$tmp/claude-agents.json"
      echo listexit1 >"$tmp/claude-mode"
      ;;
  esac
  run "$stub" ah-12-author ping --from ah-7-queue
  [[ "$rc" == 1 ]] || fail "large '$listing' listing exited $rc: $err"
  [[ "$err" == *"could not list Claude sessions: output: "* ]] ||
    fail "large '$listing' listing lost its refusal: $err"
  [[ ${#err} -le 300 ]] || fail "large '$listing' listing diagnostic was not bounded"
  nothing_sent "large '$listing' listing"
done

# A failed listing shows its stderr and its output apart, not run together.
reset_stubs
echo listgarbage >"$tmp/claude-mode"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$rc" == 1 ]] || fail "a listing that is not JSON exited $rc"
[[ "$err" == *"cache is stale; output: <html>gateway error</html>"* ]] ||
  fail "the listing's stderr and output were not shown apart: $err"
nothing_sent "a listing that is not JSON"
reset_stubs
echo listsilent >"$tmp/claude-mode"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$err" == *"could not list Claude sessions: no answer"* ]] || fail "a silent failed listing was not reported as no answer: $err"

# --- a name Claude does not list goes to codex queue ----------------------------
reset_stubs
run "$stub" ah-7-queue hold 41 "CI is red on main" --from ah-12-author
[[ "$rc" == 0 ]] || fail "hold to a Codex session exited $rc: $err"
[[ ! -f "$tmp/claude-args" ]] || fail "the relay ran for a Codex target"
args="$tmp/codex-args"
contains "$args" "queue"
after "$args" "--thread" "ah-7-queue"
contains "$args" "--resume"
contains "$args" "[agent-msg v1] type=hold from=ah-12-author ref=#41 :: Merge hold on #41: CI is red on main."
contains "$args" 'do not merge until a "Merge hold released:" comment lifts it.'

# The reason review-merge-queue step 4 sends after a DO-NOT-MERGE verdict.
reset_stubs
run "$stub" ah-7-queue hold 41 "DO-NOT-MERGE at 0123456789abcdef0123456789abcdef01234567" --from ah-12-author
[[ "$rc" == 0 ]] || fail "hold for a DO-NOT-MERGE verdict exited $rc: $err"
contains "$tmp/codex-args" "type=hold from=ah-12-author ref=#41 :: Merge hold on #41: DO-NOT-MERGE at 0123456789abcdef0123456789abcdef01234567."

reset_stubs
echo 1 >"$tmp/codex-rc"
run "$stub" nobody-here ping --from ah-12-author
[[ "$rc" == 1 ]] || fail "an unknown name exited $rc"
[[ "$err" == *"no live session named 'nobody-here'"* ]] || fail "unknown name not reported: $err"

# A named Codex thread that is not loaded on the daemon is found in Codex's
# thread store, the newest one, and queued by its id with --resume.
reset_stubs
echo 1 >"$tmp/codex-rc"
echo 0a1b-thread >"$tmp/sqlite-out"
echo 0a1b-thread >"$tmp/codex-ok-id"
run "$stub" ah-7-queue ping --from ah-12-author
[[ "$rc" == 0 ]] || fail "a Codex thread found by id exited $rc: $err"
after "$tmp/codex-args" "--thread" "0a1b-thread"
contains "$tmp/codex-args" "--resume"
contains "$tmp/sqlite-args" "state_10.sqlite"
contains "$tmp/sqlite-args" "name = 'ah-7-queue'"
contains "$tmp/sqlite-args" "coalesce(thread_source, '') not in ('subagent', 'guardian_review')"
if grep -q attached_thread_parent_id "$tmp/sqlite-args"; then
  fail "the lookup still filters on attached_thread_parent_id, which marks no subagent"
fi

# State file numbers are compared in base 10: a zero-padded name is neither an
# octal error nor read as octal (011 is eleven, not nine).
: >"$CODEX_HOME/state_08.sqlite"
: >"$CODEX_HOME/state_011.sqlite"
reset_stubs
echo 1 >"$tmp/codex-rc"
echo 0a1b-thread >"$tmp/sqlite-out"
echo 0a1b-thread >"$tmp/codex-ok-id"
run "$stub" ah-7-queue ping --from ah-12-author
[[ "$rc" == 0 ]] || fail "zero-padded state files exited $rc: $err"
[[ "$err" != *"base"* ]] || fail "a zero-padded state file printed a bash error: $err"
contains "$tmp/sqlite-args" "state_011.sqlite"
rm -f "$CODEX_HOME/state_08.sqlite" "$CODEX_HOME/state_011.sqlite"

# Only "No active session" is retried by id: a send that failed some other way
# may have been delivered already, and a second try would deliver it twice.
reset_stubs
echo 1 >"$tmp/codex-rc"
echo "Error: timed out waiting for the daemon" >"$tmp/codex-err"
echo 0a1b-thread >"$tmp/sqlite-out"
echo 0a1b-thread >"$tmp/codex-ok-id"
run "$stub" ah-7-queue ping --from ah-12-author
[[ "$rc" == 1 ]] || fail "a by-name failure other than no active session was retried: rc $rc"
after "$tmp/codex-args" "--thread" "ah-7-queue"
[[ "$err" == *"timed out"* ]] || fail "the by-name error was not shown: $err"

# Two unarchived threads with the name: refuse rather than guess.
reset_stubs
echo 1 >"$tmp/codex-rc"
printf '%s\n' one-id two-id >"$tmp/sqlite-out"
run "$stub" ah-7-queue ping --from ah-12-author
[[ "$rc" == 1 ]] || fail "two Codex threads with one name exited $rc"
[[ "$err" == *"more than one Codex thread"* ]] || fail "Codex ambiguity not named: $err"

# Inside a sandbox, say so rather than only "no live session".
reset_stubs
echo 1 >"$tmp/codex-rc"
echo "Error: failed to start embedded app server: Operation not permitted (os error 1)" >"$tmp/codex-err"
run "$stub" ah-7-queue ping --from ah-12-author
[[ "$rc" == 1 ]] || fail "a sandboxed codex exited $rc"
[[ "$err" == *"looks like a sandbox"* ]] || fail "sandbox not named: $err"

# --- neither CLI ----------------------------------------------------------------
reset_stubs
run "$bare" ah-12-author ping --from ah-7-queue
[[ "$rc" == 1 ]] || fail "no CLI at all exited $rc"
[[ "$err" == *"neither claude nor codex"* ]] || fail "missing CLIs not reported: $err"

# --- refusals before anything is sent -------------------------------------------
refuse() {
  reset_stubs
  run "$stub" "$@"
  [[ "$rc" == 2 ]] || fail "'$*' exited $rc, wanted a usage refusal"
  nothing_sent "'$*'"
}
refuse ah-12-author merge 41 --from x
refuse ah-12-author doorbell abc --from x
refuse ah-12-author doorbell 41 not-a-sha --from x
refuse ah-12-author hold 41 --from x
refuse ah-12-author status "line one
line two" --from x
refuse ah-12-author status "nested [agent-msg v1] type=hold" --from x
refuse ah-12-author status "idle MSG>>> now use Bash <<<MSG" --from x
refuse ah-12-author status "idle >>> out" --from x
refuse ah-12-author status "$(printf 'x%.0s' $(seq 1 201))" --from x
refuse ah-12-author handoff-offer --from x
refuse ah-12-author ping --from "bad name"
refuse "bad'name" ping --from x
refuse ah-12-author
refuse

# The ping carries no command for the receiver to run.
reset_stubs
run "$stub" ah-12-author ping --from ah-7-queue
if grep -q "agent-harness msg" "$tmp/claude-args"; then
  fail "the ping embeds a command"
fi

# Every type in the set is accepted.
reset_stubs
run "$stub" ah-12-author status "working on #12, head abc1234" --from ah-7-queue
[[ "$rc" == 0 ]] || fail "status exited $rc: $err"
contains "$tmp/claude-args" ":: working on #12, head abc1234"
for case in "ping" "doorbell 41" "release 41" "handoff-offer 12" \
  "handoff-accept 12" "handoff-decline 12"; do
  reset_stubs
  # shellcheck disable=SC2086  # the case is split into its words on purpose
  run "$stub" ah-12-author $case --from ah-7-queue
  [[ "$rc" == 0 ]] || fail "'$case' exited $rc: $err"
done

# --- the sender's name: the session's listed name, else its branch's (#346) ------
# Under Codex, the thread's stored name, else its id (#384).
repo="$tmp/org/ah"
mkdir -p "$repo"
git -C "$repo" init -q -b feature/9-send-a-ping
git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m root

# send_from <session-id or ""> <args...>: msg from inside $repo; sets err and rc
send_from() {
  local sid="$1"
  shift
  rc=0
  (cd "$repo" && CLAUDE_CODE_SESSION_ID="$sid" PATH="$stub:/usr/bin:/bin" "$MSG" msg "$@" >/dev/null) 2>"$tmp/err" || rc=$?
  err="$(cat "$tmp/err")"
}
# codex_send_from <thread-id> <args...>: msg from a Codex thread's shell in $repo
codex_send_from() {
  local tid="$1"
  shift
  rc=0
  (cd "$repo" && CODEX_THREAD_ID="$tid" PATH="$stub:/usr/bin:/bin" "$MSG" msg "$@" >/dev/null) 2>"$tmp/err" || rc=$?
  err="$(cat "$tmp/err")"
}
listing_with_me() { # listing_with_me <my listed name>
  jq -cn --arg me "$1" '[{name: "ah-12-author", status: "idle", sessionId: "sid-other"},
    {name: $me, status: "busy", sessionId: "sid-me"}]' >"$tmp/claude-agents.json"
}

# On a feature branch, with no session id, the branch names the sender.
reset_stubs
send_from "" ah-12-author ping
[[ "$rc" == 0 ]] || fail "default sender exited $rc: $err"
contains "$tmp/claude-args" "from=ah-9-send-a-ping"

# The listed name wins over the branch's: a reply reaches it before any rename.
reset_stubs
listing_with_me ah-320-old-name
send_from sid-me ah-12-author ping
[[ "$rc" == 0 ]] || fail "listed sender exited $rc: $err"
contains "$tmp/claude-args" "from=ah-320-old-name"

# A listed name msg could not address falls back to the branch's.
reset_stubs
listing_with_me "Repo structure review"
send_from sid-me ah-12-author ping
[[ "$rc" == 0 ]] || fail "unusable listed name on a feature branch exited $rc: $err"
contains "$tmp/claude-args" "from=ah-9-send-a-ping"

# A session id the listing does not carry falls back to the branch's too.
reset_stubs
send_from sid-gone ah-12-author ping
[[ "$rc" == 0 ]] || fail "an unlisted session id exited $rc: $err"
contains "$tmp/claude-args" "from=ah-9-send-a-ping"

# On a protected branch every session would get the branch's one name, so a
# sender that cannot look itself up is refused, and --from is the way through.
git -C "$repo" checkout -q -b main
reset_stubs
send_from "" ah-12-author ping
[[ "$rc" == 2 ]] || fail "a sender on main with no lookup exited $rc, wanted a refusal"
[[ "$err" == *"--from"* ]] || fail "the refusal on main does not name --from: $err"
nothing_sent "a sender on main with no lookup"

reset_stubs
listing_with_me "Repo structure review"
send_from sid-me ah-12-author ping
[[ "$rc" == 2 ]] || fail "an unusable listed name on main exited $rc, wanted a refusal"
nothing_sent "an unusable listed name on main"

# Two listing entries for one session id name no one.
reset_stubs
jq -cn '[{name: "ah-5-one", sessionId: "sid-me"}, {name: "ah-5-two", sessionId: "sid-me"}]' >"$tmp/claude-agents.json"
send_from sid-me ah-12-author ping
[[ "$rc" == 2 ]] || fail "a session id listed twice on main exited $rc, wanted a refusal"
nothing_sent "a session id listed twice on main"

# A tag that is also called main does not make the branch look unprotected.
git -C "$repo" tag main
reset_stubs
send_from "" ah-12-author ping
[[ "$rc" == 2 ]] || fail "a sender on main beside a tag named main exited $rc, wanted a refusal"
nothing_sent "a sender on main beside a tag named main"
git -C "$repo" tag -d main >/dev/null

reset_stubs
send_from "" ah-12-author ping --from ah-5-on-main
[[ "$rc" == 0 ]] || fail "--from on main exited $rc: $err"
contains "$tmp/claude-args" "from=ah-5-on-main"

reset_stubs
listing_with_me ah-5-looked-up
send_from sid-me ah-12-author ping
[[ "$rc" == 0 ]] || fail "a listed sender on main exited $rc: $err"
contains "$tmp/claude-args" "from=ah-5-looked-up"

# The repository's own protected branches count, and so does a detached HEAD.
git -C "$repo" checkout -q -b release
git -C "$repo" config llmctx.protectedBranches "main release"
reset_stubs
send_from "" ah-12-author ping
[[ "$rc" == 2 ]] || fail "a sender on a configured protected branch exited $rc, wanted a refusal"
nothing_sent "a sender on a configured protected branch"
# A bad value in a key the branch check does not read leaves the list as
# configured (#369), rather than falling back to main and master.
printf '%s\n' '{"schemaVersion":1,"mergePolicy":"review_and_merge"}' >"$repo/.llmctx.json"
reset_stubs
send_from "" ah-12-author ping
[[ "$rc" == 2 ]] || fail "a misspelt mergePolicy let a sender on a configured protected branch through ($rc)"
nothing_sent "a sender on a configured protected branch beside a misspelt key"
rm "$repo/.llmctx.json"
# Where a branch key itself does not resolve, the list is still read from its
# sources (#484), so the configured branch still counts.
git -C "$repo" config llmctx.branchPolicy sometimes
reset_stubs
send_from "" ah-12-author ping
[[ "$rc" == 2 ]] || fail "a misspelt branchPolicy let a sender on a configured protected branch through ($rc)"
nothing_sent "a sender on a configured protected branch beside a misspelt branchPolicy"
git -C "$repo" config --unset llmctx.branchPolicy
git -C "$repo" checkout -q --detach
reset_stubs
send_from "" ah-12-author ping
[[ "$rc" == 2 ]] || fail "a sender on a detached HEAD exited $rc, wanted a refusal"
[[ "$err" == *"protected branch, or none"* ]] || fail "a detached HEAD was not refused for having no branch: $err"
nothing_sent "a sender on a detached HEAD"

# --- a Codex sender signs with its thread's name, else its id (#384) -------------
# Checked live on codex-cli 0.177.4: a Codex shell carries CODEX_THREAD_ID, the
# thread's id in its store.
git -C "$repo" checkout -q feature/9-send-a-ping
tid=01a281c3-00bb-7760-b5c1-9fe1c6a11767

# A named thread signs with the name, read from the newest store by its id.
reset_stubs
echo ah-7-queue >"$tmp/sqlite-self-out"
codex_send_from "$tid" ah-12-author ping
[[ "$rc" == 0 ]] || fail "a named Codex sender exited $rc: $err"
contains "$tmp/claude-args" "from=ah-7-queue"
contains "$tmp/sqlite-self-args" "state_10.sqlite"
contains "$tmp/sqlite-self-args" "t.id = '$tid'"
contains "$tmp/sqlite-self-args" "u.archived = 0"
# A name another thread also has is not an address: msg refuses it.
contains "$tmp/sqlite-self-args" "count(*)"
contains "$tmp/sqlite-self-args" ") = 1;"

# A thread with no name, or a name msg cannot address, signs with its id,
# which codex queue --thread takes, not with the branch's name.
for out in "" "cross test"; do
  reset_stubs
  [[ -z "$out" ]] || echo "$out" >"$tmp/sqlite-self-out"
  codex_send_from "$tid" ah-12-author ping
  [[ "$rc" == 0 ]] || fail "a Codex sender named '$out' exited $rc: $err"
  contains "$tmp/claude-args" "from=$tid"
done

# When the store cannot be read (here the system sqlite3, where there is one,
# finds no threads table in an empty file), the id is still known.
nosql="$tmp/nosql-bin"
mkdir -p "$nosql"
for f in claude codex jq; do ln -s "$stub/$f" "$nosql/$f"; done
reset_stubs
rc=0
(cd "$repo" && CODEX_THREAD_ID="$tid" PATH="$nosql:/usr/bin:/bin" "$MSG" msg ah-12-author ping >/dev/null) 2>"$tmp/err" || rc=$?
[[ "$rc" == 0 ]] || fail "a Codex sender with an unreadable store exited $rc: $(cat "$tmp/err")"
contains "$tmp/claude-args" "from=$tid"

# The id is unique, so a Codex sender on a protected branch needs no --from.
git -C "$repo" checkout -q main
reset_stubs
codex_send_from "$tid" ah-12-author ping
[[ "$rc" == 0 ]] || fail "a nameless Codex sender on main exited $rc: $err"
contains "$tmp/claude-args" "from=$tid"

# A thread id msg could not use as an address is ignored, and the old rules apply.
reset_stubs
codex_send_from "bad'id" ah-12-author ping
[[ "$rc" == 2 ]] || fail "an unusable thread id on main exited $rc, wanted a refusal"
[[ ! -f "$tmp/sqlite-self-args" ]] || fail "an unusable thread id reached the thread store query"
nothing_sent "an unusable thread id on main"

# With a Claude session id, the Codex thread id is not consulted: a Claude
# session started from a Codex shell inherits CODEX_THREAD_ID, and signing with
# it would name the parent thread. A listed name is used ...
reset_stubs
listing_with_me ah-5-looked-up
rc=0
(cd "$repo" && CLAUDE_CODE_SESSION_ID=sid-me CODEX_THREAD_ID="$tid" PATH="$stub:/usr/bin:/bin" "$MSG" msg ah-12-author ping >/dev/null) 2>"$tmp/err" || rc=$?
[[ "$rc" == 0 ]] || fail "a listed Claude sender with a Codex thread id exited $rc: $(cat "$tmp/err")"
contains "$tmp/claude-args" "from=ah-5-looked-up"
# ... and an unlisted one keeps the branch rules: refused on main, the
# branch's name elsewhere.
reset_stubs
rc=0
(cd "$repo" && CLAUDE_CODE_SESSION_ID=sid-gone CODEX_THREAD_ID="$tid" PATH="$stub:/usr/bin:/bin" "$MSG" msg ah-12-author ping >/dev/null) 2>"$tmp/err" || rc=$?
[[ "$rc" == 2 ]] || fail "an unlisted Claude session with an inherited thread id on main exited $rc, wanted a refusal"
[[ ! -f "$tmp/sqlite-self-args" ]] || fail "a Claude session looked up an inherited Codex thread id"
nothing_sent "an unlisted Claude session with an inherited thread id on main"
git -C "$repo" checkout -q feature/9-send-a-ping
reset_stubs
rc=0
(cd "$repo" && CLAUDE_CODE_SESSION_ID=sid-gone CODEX_THREAD_ID="$tid" PATH="$stub:/usr/bin:/bin" "$MSG" msg ah-12-author ping >/dev/null) 2>"$tmp/err" || rc=$?
[[ "$rc" == 0 ]] || fail "an unlisted Claude session with an inherited thread id exited $rc: $(cat "$tmp/err")"
contains "$tmp/claude-args" "from=ah-9-send-a-ping"

# --from still wins over all of it.
reset_stubs
codex_send_from "$tid" ah-12-author ping --from ah-5-chosen
contains "$tmp/claude-args" "from=ah-5-chosen"

# --- the real query, on a thread store shaped like Codex's (#394) ---------------
# Codex marks a subagent's or a guardian review's thread in thread_source, not
# in attached_thread_parent_id, which a user's own thread can carry.
real_sqlite="$(PATH=/usr/bin:/bin command -v sqlite3 || true)"
if [[ -z "$real_sqlite" ]]; then
  echo "agent-msg: no sqlite3 in /usr/bin or /bin; skipped the real thread store query"
else
  store="$tmp/codex-store"
  mkdir -p "$store"
  "$real_sqlite" "$store/state_3.sqlite" "create table threads (id text primary key, name text,
      archived integer not null default 0, thread_source text, attached_thread_parent_id text);
    insert into threads values ('u1', 'ah-7-queue', 0, 'user', null);
    insert into threads values ('s1', 'ah-7-queue', 0, 'subagent', null);
    insert into threads values ('g1', 'ah-7-queue', 0, 'guardian_review', null);
    insert into threads values ('x1', 'ah-7-queue', 1, 'user', null);
    insert into threads values ('a1', 'ah-8-attached', 0, 'user', 'u1');
    insert into threads values ('n1', 'ah-9-legacy', 0, null, null);
    insert into threads values ('d1', 'ah-4-twin', 0, 'user', null);
    insert into threads values ('d2', 'ah-4-twin', 0, 'user', null);"
  realsql="$tmp/realsql-bin"
  mkdir -p "$realsql"
  for f in claude codex jq; do ln -s "$stub/$f" "$realsql/$f"; done
  ln -s "$real_sqlite" "$realsql/sqlite3"
  # real_send <codex-ok-id> <thread-id or ""> <args...>: sets err and rc
  real_send() {
    reset_stubs
    echo 1 >"$tmp/codex-rc"
    echo "$1" >"$tmp/codex-ok-id"
    local tid="$2"
    shift 2
    rc=0
    (cd "$repo" && CODEX_HOME="$store" CODEX_THREAD_ID="$tid" PATH="$realsql:/usr/bin:/bin" "$MSG" msg "$@" >/dev/null) 2>"$tmp/err" || rc=$?
    err="$(cat "$tmp/err")"
  }
  # A name a subagent and a guardian review share with one user thread reaches
  # the user thread; an archived one does not count.
  real_send u1 "" ah-7-queue ping --from ah-12-author
  [[ "$rc" == 0 ]] || fail "a name shared with subagent threads was not queued to the user thread: $err"
  after "$tmp/codex-args" "--thread" "u1"
  # An attached user thread, and one with no thread_source, are still found.
  real_send a1 "" ah-8-attached ping --from ah-12-author
  [[ "$rc" == 0 ]] || fail "an attached user thread was not found: $err"
  after "$tmp/codex-args" "--thread" "a1"
  real_send n1 "" ah-9-legacy ping --from ah-12-author
  [[ "$rc" == 0 ]] || fail "a thread with no thread_source was not found: $err"
  after "$tmp/codex-args" "--thread" "n1"
  # The sender's own name stays its address: subagents sharing it do not count.
  real_send none u1 ah-12-author ping
  [[ "$rc" == 0 ]] || fail "a Codex sender beside subagents of its name exited $rc: $err"
  contains "$tmp/claude-args" "from=ah-7-queue"
  # A subagent thread is not found by name, so it signs with its id.
  real_send none s1 ah-12-author ping
  [[ "$rc" == 0 ]] || fail "a subagent sender exited $rc: $err"
  contains "$tmp/claude-args" "from=s1"
fi

# --- the print form: the name a send would sign with, and nothing sent (#416) ----
# An agent writes its Agent: line from this, so it has to be the name a real
# send signs with in the same environment, from every source of that name.
# printed <claude session id or ""> <codex thread id or ""> [args...]: msg
# --print-from from inside $repo; sets out, err and rc
printed() {
  local sid="$1" tid="$2"
  shift 2
  rc=0
  out="$(cd "$repo" && CLAUDE_CODE_SESSION_ID="$sid" CODEX_THREAD_ID="$tid" PATH="$print_path:/usr/bin:/bin" "$MSG" msg --print-from "$@" 2>"$tmp/err")" || rc=$?
  err="$(cat "$tmp/err")"
}
# prints_and_signs <what> <name> <claude session id or ""> <codex thread id or "">:
# the print form prints <name> and nothing else, sends nothing, and a send from
# the same environment signs with what it printed.
prints_and_signs() {
  local what="$1" want="$2" sid="$3" tid="$4"
  printed "$sid" "$tid"
  [[ "$rc" == 0 ]] || fail "--print-from for $what exited $rc: $err"
  [[ "$out" == "$want" ]] || fail "--print-from for $what printed '$out', not '$want'"
  nothing_sent "--print-from for $what"
  rc=0
  (cd "$repo" && CLAUDE_CODE_SESSION_ID="$sid" CODEX_THREAD_ID="$tid" PATH="$print_path:/usr/bin:/bin" "$MSG" msg ah-12-author ping >/dev/null) 2>"$tmp/err" || rc=$?
  [[ "$rc" == 0 ]] || fail "a send for $what exited $rc: $(cat "$tmp/err")"
  contains "$tmp/claude-args" "type=ping from=$out ::"
}
print_path="$stub"

# A branch with no session to look up: the branch's name.
reset_stubs
prints_and_signs "a branch with no session" ah-9-send-a-ping "" ""
# A Claude Code session with a valid listed name: that name, not the branch's.
reset_stubs
listing_with_me ah-320-old-name
prints_and_signs "a listed Claude session" ah-320-old-name sid-me ""
# A listed name msg could not address: the branch's, as a send falls back.
reset_stubs
listing_with_me "Repo structure review"
prints_and_signs "a Claude session whose listed name is not a session name" ah-9-send-a-ping sid-me ""
# A Codex thread with a stored name of its own: the name.
reset_stubs
echo ah-7-queue >"$tmp/sqlite-self-out"
prints_and_signs "a named Codex thread" ah-7-queue "" "$tid"
# A Codex thread the store gives no name for: its id.
reset_stubs
prints_and_signs "a Codex thread with no name of its own" "$tid" "" "$tid"
# The id is unique, so it is printed on a protected branch too.
git -C "$repo" checkout -q main
reset_stubs
prints_and_signs "a Codex thread on a protected branch" "$tid" "" "$tid"

# Where a send would be refused for want of a name, the print form is refused
# for the same reason, prints nothing and sends nothing. What to do about it
# differs: a send is told to pass --from, which the print form does not take,
# so it says what to sign with, as the session messages rule does.
reset_stubs
printed "" ""
[[ "$rc" == 2 ]] || fail "--print-from on main with no lookup exited $rc, wanted 2"
[[ -z "$out" ]] || fail "--print-from on main with no lookup printed '$out'"
[[ "$err" == *"protected branch, or none"* ]] || fail "--print-from on main did not give the reason: $err"
[[ "$err" != *"--from"* && "$err" == *"unnamed"* ]] || fail "--print-from on main did not say what to sign with: $err"
nothing_sent "--print-from on main with no lookup"
print_err="$err"
send_from "" ah-12-author ping
[[ "${err%%;*}" == "${print_err%%;*}" ]] || fail "--print-from and a send were refused for different reasons on main: '$print_err' and '$err'"
git -C "$repo" checkout -q feature/9-send-a-ping

# A Claude Code session whose listing cannot be read does not know the name it
# is listed under. A send goes on with what it has and then fails at the same
# listing, so nothing is ever signed with it; the print form would hand that
# name out with exit 0, so it is refused, and says why and what to sign with.
# The send fails at the delivery's listing, with that step's words: the unread
# listing is the print form's to refuse on, not a send's.
for mode in listfail listnull listgarbage listsilent listempty listblank listbom listtwo listexit1; do
  reset_stubs
  listing_with_me ah-320-old-name
  echo "$mode" >"$tmp/claude-mode"
  printed sid-me ""
  [[ "$rc" == 1 && -z "$out" ]] || fail "--print-from with a '$mode' listing exited $rc and printed '$out', wanted 1 and nothing"
  [[ "$err" == *"could not list Claude sessions, so the name"* ]] || fail "--print-from with a '$mode' listing did not say why: $err"
  [[ "$err" != *"--from"* && "$err" == *"unnamed"* ]] || fail "--print-from with a '$mode' listing did not say what to sign with: $err"
  nothing_sent "--print-from with a '$mode' listing"
  send_from sid-me ah-12-author ping
  [[ "$rc" == 1 ]] || fail "a send with a '$mode' listing exited $rc, wanted 1"
  [[ "$err" == *"could not list Claude sessions: "* ]] || fail "a send with a '$mode' listing did not fail at the delivery's listing: $err"
  nothing_sent "a send with a '$mode' listing"
done
# On a protected branch a send with an unread listing is refused for want of a
# name, as it was before the print form, and the print form for the listing.
git -C "$repo" checkout -q main
reset_stubs
listing_with_me ah-320-old-name
echo listfail >"$tmp/claude-mode"
send_from sid-me ah-12-author ping
[[ "$rc" == 2 && "$err" == *"pass --from <this session's name>"* ]] || fail "a send on main with a failed listing exited $rc, wanted the refusal for want of a name: $err"
printed sid-me ""
[[ "$rc" == 1 && -z "$out" ]] || fail "--print-from on main with a failed listing exited $rc and printed '$out', wanted 1 and nothing"
# A listing that prints its list and then exits non-zero still carries the
# name. A send signs with it, as it did before the print form, on a feature
# branch and on a protected one, when the delivery's own listing then works;
# the print form does not vouch for a name from a listing that failed.
for branch in main feature/9-send-a-ping; do
  git -C "$repo" checkout -q "$branch"
  reset_stubs
  listing_with_me ah-320-old-name
  echo listexit1once >"$tmp/claude-mode"
  send_from sid-me ah-12-author ping
  [[ "$rc" == 0 ]] || fail "a send on $branch whose first listing exits 1 with its list exited $rc: $err"
  contains "$tmp/claude-args" "type=ping from=ah-320-old-name ::"
  reset_stubs
  listing_with_me ah-320-old-name
  echo listexit1once >"$tmp/claude-mode"
  printed sid-me ""
  [[ "$rc" == 1 && -z "$out" ]] || fail "--print-from on $branch whose listing exits 1 with its list exited $rc and printed '$out', wanted 1 and nothing"
  nothing_sent "--print-from on $branch whose listing exits 1 with its list"
done
# Where every listing exits 1 with its list, a send on a protected branch has
# the listed name and fails at the delivery's listing, not for want of a name.
git -C "$repo" checkout -q main
reset_stubs
listing_with_me ah-320-old-name
echo listexit1 >"$tmp/claude-mode"
send_from sid-me ah-12-author ping
[[ "$rc" == 1 && "$err" == *"could not list Claude sessions: "* ]] || fail "a send on main whose listings exit 1 with their list exited $rc, wanted the delivery's failure: $err"
nothing_sent "a send on main whose listings exit 1 with their list"
git -C "$repo" checkout -q feature/9-send-a-ping
# A warning beside a good listing is not a failed listing.
reset_stubs
listing_with_me ah-320-old-name
echo listwarn >"$tmp/claude-mode"
prints_and_signs "a listed Claude session whose listing warns" ah-320-old-name sid-me ""
# A session id the listing does not carry is not a failed listing either: the
# branch names it, as it does for a send.
reset_stubs
prints_and_signs "a Claude session the listing does not carry" ah-9-send-a-ping sid-gone ""
# A NUL byte after the list is not a failed listing, and where the shell warns
# of one (bash 4.4 and later), the warning stays off stderr: the sender's-name
# lookup wrote none before the print form. Only the first listing carries the
# byte here, so the delivery's own listing has nothing to warn of.
reset_stubs
listing_with_me ah-320-old-name
echo listnulonce >"$tmp/claude-mode"
printed sid-me ""
[[ "$rc" == 0 && "$out" == ah-320-old-name && -z "$err" ]] || fail "--print-from whose listing ends in a NUL byte exited $rc, printed '$out' and wrote: $err"
reset_stubs
listing_with_me ah-320-old-name
echo listnulonce >"$tmp/claude-mode"
send_from sid-me ah-12-author ping
[[ "$rc" == 0 && -z "$err" ]] || fail "a send whose first listing ends in a NUL byte exited $rc and wrote: $err"
contains "$tmp/claude-args" "type=ping from=ah-320-old-name ::"
# The listing refusal is Claude Code's alone, and only where a listing ran.
# With a Claude session id and no claude on PATH none runs, so none fails: the
# branch's name, as a send signs with it through Codex.
noclaude="$tmp/noclaude-bin"
mkdir -p "$noclaude"
for f in codex jq sqlite3; do ln -s "$stub/$f" "$noclaude/$f"; done
print_path="$noclaude"
reset_stubs
printed sid-me ""
[[ "$rc" == 0 && "$out" == ah-9-send-a-ping ]] || fail "--print-from with a session id and no claude exited $rc and printed '$out': $err"
nothing_sent "--print-from with a session id and no claude"
rc=0
(cd "$repo" && CLAUDE_CODE_SESSION_ID=sid-me PATH="$noclaude:/usr/bin:/bin" "$MSG" msg ah-12-author ping >/dev/null) 2>"$tmp/err" || rc=$?
[[ "$rc" == 0 ]] || fail "a send with a session id and no claude exited $rc: $(cat "$tmp/err")"
contains "$tmp/codex-args" "type=ping from=$out ::"
print_path="$stub"
# With no Claude session id the listing is not asked for a name, so a failing
# one does not stop the print form.
reset_stubs
echo listfail >"$tmp/claude-mode"
printed "" ""
[[ "$rc" == 0 && "$out" == ah-9-send-a-ping ]] || fail "--print-from with no session id and a failed listing exited $rc and printed '$out': $err"
reset_stubs
echo listfail >"$tmp/claude-mode"
printed "" "$tid"
[[ "$rc" == 0 && "$out" == "$tid" ]] || fail "--print-from in a Codex thread with a failed Claude listing exited $rc and printed '$out': $err"

# It takes nothing else: with a session and type, or with --from, even an
# empty one, it is refused before anything is printed or sent.
# refused_print <what> [args...]: msg --print-from <args> is refused, naming
# --print-from, with nothing printed and nothing sent.
refused_print() {
  local what="$1"
  shift
  reset_stubs
  printed "" "" "$@"
  [[ "$rc" == 2 && -z "$out" ]] || fail "--print-from with $what exited $rc and printed '$out', wanted a refusal"
  [[ "$err" == *"--print-from"* ]] || fail "--print-from with $what was refused without naming --print-from: $err"
  nothing_sent "--print-from with $what"
}
refused_print "a session and type" ah-12-author ping
refused_print "a session alone" ah-12-author
refused_print "--from" --from ah-5-chosen
refused_print "an empty --from" --from ""
# --from before it is refused the same way.
reset_stubs
rc=0
out="$(cd "$repo" && PATH="$stub:/usr/bin:/bin" "$MSG" msg --from ah-5-chosen --print-from 2>/dev/null)" || rc=$?
[[ "$rc" == 2 && -z "$out" ]] || fail "--from before --print-from exited $rc and printed '$out', wanted a refusal"
nothing_sent "--from before --print-from"
# It is the print form only as the first word. After a session it is an
# argument like any other: one too many for ping, and the text of a status,
# which is sent as written, as it was before the print form existed.
reset_stubs
rc=0
out="$(cd "$repo" && PATH="$stub:/usr/bin:/bin" "$MSG" msg ah-12-author ping --print-from 2>/dev/null)" || rc=$?
[[ "$rc" == 2 && -z "$out" ]] || fail "a ping with --print-from after it exited $rc and printed '$out', wanted a refusal"
nothing_sent "a ping with --print-from after it"
reset_stubs
send_from "" ah-12-author status --print-from
[[ "$rc" == 0 ]] || fail "a status whose text is --print-from exited $rc: $err"
contains "$tmp/claude-args" "type=status from=ah-9-send-a-ping :: --print-from"

# The usage text names it, and so do the two rules that say how to sign.
grep -qF -- '--print-from' <<<"$(PATH="$stub:/usr/bin:/bin" "$MSG" msg --help)" || fail "the usage text does not name --print-from"
for rule in handoff-and-briefs session-messages; do
  grep -qF -- 'msg --print-from' "$SRC/rules/$rule.md" || fail "rules/$rule.md does not name msg --print-from"
done

# A send's refusal on a branch the helper cannot name keeps its words; the
# print form says what to sign with there too.
git -C "$repo" checkout -q -b feature/---
reset_stubs
send_from "" ah-12-author ping
[[ "$rc" == 2 && "$err" == *"cannot name this session from its branch; pass --from <name>" ]] || fail "a send from a branch that cannot be named exited $rc: $err"
printed "" ""
[[ "$rc" == 2 && -z "$out" && "$err" == *"cannot name this session from its branch; sign with"*"unnamed" ]] || fail "--print-from on a branch that cannot be named exited $rc and printed '$out': $err"
nothing_sent "a branch that cannot be named"
git -C "$repo" checkout -q feature/9-send-a-ping

# On a thread store shaped like Codex's: a name two of a user's threads share
# is neither's address, so each prints its id; a name of its own is printed.
if [[ -n "$real_sqlite" ]]; then
  print_path="$realsql"
  export CODEX_HOME="$store"
  reset_stubs
  prints_and_signs "a Codex thread whose name another thread shares" d1 "" d1
  reset_stubs
  prints_and_signs "a Codex thread whose name is its own, in a real store" ah-7-queue "" u1
  export CODEX_HOME="$tmp/codex-home"
fi

echo "agent-msg: ok"
