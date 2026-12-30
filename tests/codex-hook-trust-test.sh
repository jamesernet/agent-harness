#!/usr/bin/env bash
set -euo pipefail

# doctor's codex-hook-trust check (#239). Codex skips a user hook until it has
# been trusted in /hooks, so an installed hook can be doing nothing. doctor
# asks `codex app-server` for hooks/list; a stub stands in for Codex here, and
# answers with whatever trust status the case needs.

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME CODEX_HOME
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-codex-trust.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT

fail() {
  echo "codex hook trust test failed: $*" >&2
  exit 1
}

fixture="$tmp/source"
mkdir -p "$fixture" "$tmp/home"
copy_source_tree "$SRC" "$fixture"
# Every case reads a codex-hook-trust check, which never looks at the skills
# catalogue or the vendor tree. Two skills keep doctor's catalogue pass short.
rm -rf "$fixture/skills" "$fixture/vendor"
mkdir -p "$fixture/skills/codebase-design" "$fixture/vendor/example-vendor"
printf '%s\n' '# Codebase design' >"$fixture/skills/codebase-design/SKILL.md"
printf '%s\n' '# Example vendor' >"$fixture/vendor/example-vendor/SKILL.md"
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
git init -q "$fixture"
second="$tmp/codex acme"
git config --global --add llmctx.codexAccount "acme=$second"
"$fixture/bin/build-adapters.sh" >/dev/null

stub="$tmp/stub-bin"
mkdir -p "$stub"
cp "$SRC/tests/fixtures/codex-app-server-stub.sh" "$stub/codex"
chmod +x "$stub/codex"

trust_check() { # <trust status the stub reports> <check id> -> the check as JSON
  STUB_CODEX_TRUST="$1" PATH="$stub:$PATH" "$fixture/bin/doctor.sh" --json 2>/dev/null >"$tmp/doctor.json" || true
  jq -c --arg id "$2" '.checks[] | select(.id == $id)' "$tmp/doctor.json"
}

check="$(trust_check trusted codex-hook-trust)"
[[ "$(jq -r .status <<<"$check")" == PASS ]] || fail "a trusted hook did not pass: $check"
jq -e '.detail | contains("is trusted")' <<<"$check" >/dev/null || fail "a trusted hook's detail: $check"
check="$(trust_check trusted 'codex-hook-trust[acme]')"
[[ "$(jq -r .status <<<"$check")" == PASS ]] || fail "the second Codex home was not checked: $check"
check="$(trust_check trusted 'codex-hook-trust:session-start')"
[[ "$(jq -r .status <<<"$check")" == PASS ]] || fail "trusted startup hook was not checked: $check"
STUB_CODEX_SESSION_TRUST=untrusted STUB_CODEX_TRUST=trusted PATH="$stub:$PATH" \
  "$fixture/bin/doctor.sh" --json >"$tmp/doctor.json" || true
jq -e 'any(.checks[]; .id == "codex-hook-trust:session-start" and .status == "FAIL") and
  any(.checks[]; .id == "codex-hook-trust" and .status == "PASS")' "$tmp/doctor.json" >/dev/null ||
  fail 'startup-hook trust was not independent of command-hook trust'

# Event/source identity and ambiguity are fixture probes, not live native
# ordering verification. A trusted command on another event proves nothing.
for variant in other-event-first other-event-only other-source no-source duplicate; do
  STUB_CODEX_VARIANT="$variant" STUB_CODEX_SESSION_TRUST=untrusted STUB_CODEX_TRUST=trusted PATH="$stub:$PATH" \
    "$fixture/bin/doctor.sh" --json >"$tmp/doctor.json" || true
  jq -e 'any(.checks[]; .id == "codex-hook-trust:session-start" and .status == "FAIL")' "$tmp/doctor.json" >/dev/null ||
    fail "startup trust certified the wrong or ambiguous registration: $variant"
done
STUB_CODEX_VARIANT=reversed STUB_CODEX_TRUST=trusted PATH="$stub:$PATH" \
  "$fixture/bin/doctor.sh" --json >"$tmp/doctor.json" || true
jq -e 'any(.checks[]; .id == "codex-hook-trust:session-start" and .status == "PASS" and (.detail | contains("is trusted")))' "$tmp/doctor.json" >/dev/null ||
  fail 'reversed fixture ordering changed trust result'

for status in untrusted modified; do
  check="$(trust_check "$status" codex-hook-trust)"
  [[ "$(jq -r .status <<<"$check")" == FAIL ]] || fail "a $status hook did not fail: $check"
  jq -e --arg s "$status" '.detail | contains($s)' <<<"$check" >/dev/null || fail "the detail does not say $status: $check"
  jq -e '.remediation | contains("/hooks")' <<<"$check" >/dev/null || fail "the remedy does not name /hooks: $check"
done

# Codex lists no such hook, and says why.
check="$(trust_check missing codex-hook-trust)"
[[ "$(jq -r .status <<<"$check")" == FAIL ]] || fail "an unlisted hook did not fail: $check"
jq -e '.detail | contains("failed to parse hooks config")' <<<"$check" >/dev/null ||
  fail "Codex's own warning was not reported: $check"

# No answer is "not checked", not a failure.
check="$(trust_check silent codex-hook-trust)"
[[ "$(jq -r .status <<<"$check")" == PASS ]] || fail "an app-server that did not answer failed the check: $check"
jq -e '.detail | contains("not checked")' <<<"$check" >/dev/null || fail "silence was not reported as not checked: $check"

# A disabled hook does nothing, and the check says so. Disabling it in /hooks
# is the owner's switch for it, so it is reported, not failed.
check="$(trust_check disabled codex-hook-trust)"
[[ "$(jq -r .status <<<"$check")" == PASS ]] || fail "a disabled hook failed the check: $check"
jq -e '.detail | contains("disabled")' <<<"$check" >/dev/null || fail "a disabled hook was not reported as disabled: $check"

# An app-server that never exits does not hang doctor.
# Run by bash 3.2 where the machine has it, which reports a killed background
# job on stderr unless told not to; `doctor --quiet` promises to emit nothing.
doctor_bash=bash
[[ ! -x /bin/bash ]] || doctor_bash=/bin/bash
STUB_CODEX_TRUST=hang PATH="$stub:$PATH" "$doctor_bash" "$fixture/bin/doctor.sh" --json >"$tmp/doctor.json" 2>"$tmp/doctor.err" &
doctor_pid=$!
waited=0
while kill -0 "$doctor_pid" 2>/dev/null && [[ "$waited" -lt 90 ]]; do
  sleep 1
  waited=$((waited + 1))
done
if kill -0 "$doctor_pid" 2>/dev/null; then
  kill "$doctor_pid" 2>/dev/null || true
  fail "doctor did not return while codex app-server hung"
fi
wait "$doctor_pid" || true
check="$(jq -c '.checks[] | select(.id == "codex-hook-trust")' "$tmp/doctor.json")"
[[ "$(jq -r .status <<<"$check")" == PASS ]] || fail "a hung app-server failed the check: $check"
jq -e '.detail | contains("not checked")' <<<"$check" >/dev/null || fail "a hung app-server was not reported as not checked: $check"
! grep -qiE 'terminated|killed' "$tmp/doctor.err" || fail "stopping a hung app-server printed to stderr: $(cat "$tmp/doctor.err")"

# Not installed is the adapters check's failure, not a second one here.
rm "$second/hooks/codex-gate.sh"
check="$(trust_check trusted 'codex-hook-trust[acme]')"
[[ "$(jq -r .status <<<"$check")" == PASS ]] || fail "a missing hook failed the trust check too: $check"
jq -e '.detail | contains("not installed")' <<<"$check" >/dev/null || fail "a missing hook's detail: $check"

check="$(trust_check untrusted 'codex-hook-trust[acme]:session-start')"
[[ "$(jq -r .status <<<"$check")" == FAIL ]] || fail 'a missing gate hid startup trust'
cp "$HOME/.codex/hooks/codex-gate.sh" "$second/hooks/codex-gate.sh"
rm "$second/hooks/environment-notice.sh"
check="$(trust_check untrusted 'codex-hook-trust[acme]')"
[[ "$(jq -r .status <<<"$check")" == FAIL ]] || fail 'a missing notice hid gate trust'
check="$(trust_check trusted 'codex-hook-trust[acme]:session-start')"
jq -e '.detail | contains("not installed")' <<<"$check" >/dev/null || fail 'missing startup hook was not independently reported'

echo "codex hook trust test passed"
