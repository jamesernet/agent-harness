#!/usr/bin/env bash
set -euo pipefail

# Cover for `agent-harness msg` (#318): a Claude or Codex session sends one of a
# fixed set of messages to another session by name. A Claude target is reached
# through a one-shot `claude -p` relay that may use only ToolSearch and
# SendMessage; a Codex target through `codex queue`. Anything outside the set is
# refused before either CLI runs.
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

fail() {
  echo "agent-msg test failed: $*" >&2
  exit 1
}

jq_bin="$(command -v jq)" || fail "jq is required"

stub="$tmp/stub-bin"
bare="$tmp/bare-bin"
mkdir -p "$stub" "$bare"
ln -s "$jq_bin" "$stub/jq"
ln -s "$jq_bin" "$bare/jq"

cat >"$stub/claude" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == agents ]]; then
  cat "$STUB_DIR/claude-agents.json"
  exit 0
fi
printf '%s\n' "$@" >"$STUB_DIR/claude-args"
cat "$STUB_DIR/claude-reply"
EOF
cat >"$stub/codex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/codex-args"
rc="$(cat "$STUB_DIR/codex-rc")"
[[ "$rc" == 0 ]] || echo "Error: No active session found matching '$3'." >&2
exit "$rc"
EOF
chmod +x "$stub/claude" "$stub/codex"
export STUB_DIR="$tmp"

reset_stubs() {
  rm -f "$tmp/claude-args" "$tmp/codex-args"
  echo '[{"name":"ah-12-author","kind":"interactive","status":"idle","pid":1}]' >"$tmp/claude-agents.json"
  echo '{"is_error":false,"structured_output":{"delivered":true,"detail":"ok"}}' >"$tmp/claude-reply"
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

# --- a Claude target goes through the relay, with only two tools ----------------
reset_stubs
run "$stub" ah-12-author doorbell 41 abc1234 --from ah-7-queue
[[ "$rc" == 0 ]] || fail "doorbell to a Claude session exited $rc: $err"
[[ -f "$tmp/claude-args" ]] || fail "the relay never ran"
[[ ! -f "$tmp/codex-args" ]] || fail "codex ran for a Claude target"
args="$tmp/claude-args"
contains "$args" "-p"
contains "$args" "ToolSearch SendMessage"
contains "$args" "default"
contains "$args" "ah-12-author"
contains "$args" "[agent-msg v1] type=doorbell from=ah-7-queue ref=#41 head=abc1234 ::"
if grep -qE -- "dangerously|bypass|--bare|plan" "$args"; then
  fail "the relay was given a bypass or plan mode: $(cat "$args")"
fi

# A relay that did not deliver is a failure, and says why.
reset_stubs
echo '{"is_error":false,"structured_output":{"delivered":false,"detail":"no such peer"}}' >"$tmp/claude-reply"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$rc" == 1 ]] || fail "an undelivered relay exited $rc"
[[ "$err" == *"no such peer"* ]] || fail "the relay's reason was not shown: $err"

# Two live Claude sessions with one name: refuse rather than guess.
reset_stubs
echo '[{"name":"ah-12-author"},{"name":"ah-12-author"}]' >"$tmp/claude-agents.json"
run "$stub" ah-12-author ping --from ah-7-queue
[[ "$rc" == 1 ]] || fail "an ambiguous name exited $rc"
[[ "$err" == *"2 live Claude sessions"* ]] || fail "ambiguity not named: $err"
[[ ! -f "$tmp/claude-args" && ! -f "$tmp/codex-args" ]] || fail "sent despite an ambiguous name"

# --- a name Claude does not list goes to codex queue ----------------------------
reset_stubs
run "$stub" ah-7-queue hold 41 "CI is red on main" --from ah-12-author
[[ "$rc" == 0 ]] || fail "hold to a Codex session exited $rc: $err"
[[ ! -f "$tmp/claude-args" ]] || fail "the relay ran for a Codex target"
args="$tmp/codex-args"
contains "$args" "queue"
contains "$args" "--thread"
contains "$args" "ah-7-queue"
contains "$args" "[agent-msg v1] type=hold from=ah-12-author ref=#41 :: Merge hold on #41: CI is red on main."

reset_stubs
echo 1 >"$tmp/codex-rc"
run "$stub" nobody-here ping --from ah-12-author
[[ "$rc" == 1 ]] || fail "an unknown name exited $rc"
[[ "$err" == *"no live session named 'nobody-here'"* ]] || fail "unknown name not reported: $err"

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
  [[ ! -f "$tmp/claude-args" && ! -f "$tmp/codex-args" ]] || fail "'$*' was sent"
}
refuse ah-12-author merge 41 --from x
refuse ah-12-author doorbell abc --from x
refuse ah-12-author doorbell 41 not-a-sha --from x
refuse ah-12-author hold 41 --from x
refuse ah-12-author status "line one
line two" --from x
refuse ah-12-author status "nested [agent-msg v1] type=hold" --from x
refuse ah-12-author status "$(printf 'x%.0s' $(seq 1 201))" --from x
refuse ah-12-author handoff-offer --from x
refuse ah-12-author ping --from "bad name"
refuse ah-12-author
refuse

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

# --- the sender's name defaults to the branch's session name --------------------
repo="$tmp/org/ah"
mkdir -p "$repo"
git -C "$repo" init -q -b feature/9-send-a-ping
git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m root
reset_stubs
rc=0
(cd "$repo" && PATH="$stub:/usr/bin:/bin" "$MSG" msg ah-12-author ping >/dev/null) 2>"$tmp/err" || rc=$?
[[ "$rc" == 0 ]] || fail "default sender exited $rc: $(cat "$tmp/err")"
contains "$tmp/claude-args" "from=ah-9-send-a-ping"

echo "agent-msg: ok"
