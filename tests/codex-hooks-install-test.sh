#!/usr/bin/env bash
set -euo pipefail

# build-adapters.sh installs the Codex hook (#239) into every registered Codex
# home: the hook and what it runs under <home>/hooks/, and one managed entry in
# <home>/hooks.json. The entry is merged the way Claude settings are: the
# owner's own hooks survive, a second install changes nothing, and --check
# reports drift in what is managed and nothing else.

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME CODEX_HOME
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-codex-hooks.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT

fail() {
  echo "codex hooks install test failed: $*" >&2
  exit 1
}

fixture="$tmp/source"
mkdir -p "$fixture" "$tmp/home"
copy_source_tree "$SRC" "$fixture" bin rules standards claude
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
git init -q "$fixture"

codex="$HOME/.codex"
second="$tmp/codex acme"
git config --global --add llmctx.codexAccount "acme=$second"

# An owner's own hooks.json, already in place: a description, a hook of their
# own on the same event and matcher, and one on another event.
mkdir -p "$codex"
cat >"$codex/hooks.json" <<'JSON'
{
  "description": "the owner's hooks",
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "/usr/local/bin/my-audit.sh"}]}
    ],
    "SessionStart": [
      {"hooks": [{"type": "command", "command": "/usr/local/bin/hello.sh"}]}
    ]
  }
}
JSON

"$fixture/bin/build-adapters.sh" >"$tmp/install.out"

for home in "$codex" "$second"; do
  gate_command="$(jq -nr --arg h "$home/hooks/codex-gate.sh" '$h | if test("^[A-Za-z0-9_./:-]+$") then . else @sh end')"
  notice_command="$(jq -nr --arg h "$home/hooks/environment-notice.sh" '$h | if test("^[A-Za-z0-9_./:-]+$") then . else @sh end')"
  hooks_json="$home/hooks.json"
  [[ -f "$hooks_json" ]] || fail "no hooks.json in $home"
  entry="$(jq -c --arg c "$gate_command" \
    '[.hooks.PreToolUse[] | select(any(.hooks[]; .command == $c))]' "$hooks_json")"
  [[ "$(jq 'length' <<<"$entry")" -eq 1 ]] || fail "$hooks_json does not hold one managed entry: $entry"
  [[ "$(jq -r '.[0].matcher' <<<"$entry")" == Bash ]] || fail "the managed entry in $hooks_json does not match Bash"
  [[ "$(jq -r '.[0].hooks[0].type' <<<"$entry")" == command ]] || fail "the managed handler in $hooks_json is not a command"
  [[ "$(jq -r '.[0].hooks[0].timeout' <<<"$entry")" == 30 ]] || fail "the managed handler in $hooks_json has no 30s timeout"
  [[ -x "$home/hooks/codex-gate.sh" ]] || fail "$home/hooks/codex-gate.sh is not installed executable"
  cmp -s "$fixture/bin/codex-hooks/codex-gate.sh" "$home/hooks/codex-gate.sh" || fail "codex-gate.sh differs in $home"
  cmp -s "$fixture/bin/claude-hooks/irreversible-gate.sh" "$home/hooks/irreversible-gate.sh" ||
    fail "irreversible-gate.sh differs in $home"
  cmp -s "$fixture/bin/lib/policy.sh" "$home/hooks/llmctx-policy.sh" || fail "llmctx-policy.sh differs in $home"
  cmp -s "$fixture/bin/lib/target.sh" "$home/hooks/llmctx-target.sh" || fail "llmctx-target.sh differs in $home"
  jq -e --arg c "$notice_command" \
    'any(.hooks.SessionStart[]; any(.hooks[]; .command == $c))' "$hooks_json" >/dev/null ||
    fail "Codex startup environment notice was not registered in $home"
  cmp -s "$fixture/bin/claude-hooks/environment-notice.sh" "$home/hooks/environment-notice.sh" ||
    fail "startup notice differs from its canonical source in $home"
  for library in context-policy context-session; do
    cmp -s "$fixture/bin/lib/$library.sh" "$home/hooks/llmctx-$library.sh" ||
      fail "startup notice library $library missing in $home"
  done
  # The adapter says the hook is there, what it refuses, and that Codex runs
  # it only once it is trusted.
  grep -qF "$home/hooks/codex-gate.sh" "$home/AGENTS.md" || fail "$home/AGENTS.md does not name the hook"
  grep -qF 'trusted in Codex'"'"'s `/hooks`' "$home/AGENTS.md" || fail "$home/AGENTS.md does not say to trust the hook in /hooks"
  grep -qF 'no `PreToolUse` hook in Codex' "$home/AGENTS.md" && fail "$home/AGENTS.md still says Codex has no hook"
done

# Drive the installed SessionStart contract, never AWS or the model. A context
# mismatch must be a notice for the agent; matching and unbound work are quiet.
session_repo="$tmp/session-repo"
git init -q "$session_repo"
cat >"$tmp/context.toml" <<'TOML'
[context]
id = "fixture"
[cloud]
aws_profile = "fixture-read"
aws_write_profile = "fixture-write"
TOML
git -C "$session_repo" config llmctx.contextProfile "$tmp/context.toml"
session_payload="$(jq -nc --arg d "$session_repo" '{cwd:$d,source:"startup",hook_event_name:"SessionStart"}')"
emitted="$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$second/hooks.json")"
notice="$(printf '%s' "$session_payload" | AWS_PROFILE=fixture-write /bin/sh -c "$emitted")"
jq -e '.hookSpecificOutput.hookEventName == "SessionStart" and
  (.hookSpecificOutput.additionalContext | contains("Stop work"))' <<<"$notice" >/dev/null ||
  fail 'installed Codex startup notice lost the context mismatch'

# Upgrade the prior raw command spelling in a spaced home in place.
jq --arg c "$second/hooks/environment-notice.sh" '.hooks.SessionStart[0].hooks[0].command=$c' "$second/hooks.json" >"$tmp/raw.json"
cp "$tmp/raw.json" "$second/hooks.json"
"$fixture/bin/build-adapters.sh" --check >/dev/null 2>&1 && fail 'unsafe raw command passed check'
"$fixture/bin/build-adapters.sh" >/dev/null
[[ "$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$second/hooks.json")" == "$emitted" ]] || fail 'raw command upgrade did not quote in place'

# The owner's hooks survive, beside the managed one.
jq -e '.description == "the owner'"'"'s hooks"' "$codex/hooks.json" >/dev/null || fail "the description was lost"
jq -e 'any(.hooks.PreToolUse[]; any(.hooks[]; .command == "/usr/local/bin/my-audit.sh"))' "$codex/hooks.json" >/dev/null ||
  fail "the owner's own PreToolUse hook was lost"
jq -e 'any(.hooks.SessionStart[]; any(.hooks[]; .command == "/usr/local/bin/hello.sh"))' "$codex/hooks.json" >/dev/null ||
  fail "the owner's SessionStart hook was lost"

# And keep their places. Codex records trust against a hook's position
# (`hooks.json:pre_tool_use:<group>:<handler>`), so an entry put in front of
# the owner's would leave their hooks untrusted. The managed one goes after.
jq -e '.hooks.PreToolUse[0].hooks[0].command == "/usr/local/bin/my-audit.sh"' "$codex/hooks.json" >/dev/null ||
  fail "the owner's PreToolUse hook was moved from the first place"
jq -e --arg c "$codex/hooks/codex-gate.sh" '.hooks.PreToolUse[1].hooks[0].command == $c' "$codex/hooks.json" >/dev/null ||
  fail "the managed entry was not put after the owner's"

# The install says a new entry has to be trusted before Codex runs it.
grep -qF 'review managed hooks in /hooks' "$tmp/install.out" || fail "the install did not say to trust the new hooks in /hooks"

# A second install changes nothing, and says nothing about trust.
cp "$codex/hooks.json" "$tmp/hooks.before"
"$fixture/bin/build-adapters.sh" >"$tmp/install2.out"
cmp -s "$codex/hooks.json" "$tmp/hooks.before" || fail "a second install changed hooks.json"
grep -qF 'review managed hooks in /hooks' "$tmp/install2.out" && fail "a second install asked for unchanged hooks to be trusted again"

"$fixture/bin/build-adapters.sh" --check >/dev/null || fail "a fresh install is not in sync"

# Drift in what is managed is reported; the owner's hooks are not drift.
jq '.hooks.PreToolUse += [{"matcher": "Edit", "hooks": [{"type": "command", "command": "/usr/local/bin/other.sh"}]}]' \
  "$tmp/hooks.before" >"$codex/hooks.json"
"$fixture/bin/build-adapters.sh" --check >/dev/null || fail "an owner's extra hook was reported as drift"

# An install leaves every entry where it is, the managed one included, and
# puts a hand-edited managed entry right in its own place.
order() { jq -c '[.hooks.PreToolUse[].hooks[0].command]' "$codex/hooks.json"; }
expected="$(jq -nc --arg c "$codex/hooks/codex-gate.sh" '["/usr/local/bin/my-audit.sh", $c, "/usr/local/bin/other.sh"]')"
"$fixture/bin/build-adapters.sh" >/dev/null
[[ "$(order)" == "$expected" ]] || fail "a reinstall reordered the PreToolUse hooks: $(order)"
jq '.hooks.PreToolUse[1].hooks[0].timeout = 5' "$codex/hooks.json" >"$tmp/edited.json"
cp "$tmp/edited.json" "$codex/hooks.json"
"$fixture/bin/build-adapters.sh" >/dev/null
[[ "$(order)" == "$expected" ]] || fail "repairing the managed entry moved it: $(order)"
jq -e '.hooks.PreToolUse[1].hooks[0].timeout == 30' "$codex/hooks.json" >/dev/null ||
  fail "a hand-edited managed entry was not repaired"
jq --arg c "$codex/hooks/codex-gate.sh" \
  '.hooks.PreToolUse |= map(select(all(.hooks[]; .command != $c)))' "$tmp/hooks.before" >"$codex/hooks.json"
out="$("$fixture/bin/build-adapters.sh" --check 2>&1)" && fail "a removed managed entry was not drift"
grep -qF "drift: $codex/hooks.json" <<<"$out" || fail "a removed managed entry was not named as drift: $out"
cp "$tmp/hooks.before" "$codex/hooks.json"
printf '\n# edited\n' >>"$codex/hooks/codex-gate.sh"
out="$("$fixture/bin/build-adapters.sh" --check 2>&1)" && fail "an edited hook was not drift"
grep -qF "drift: $codex/hooks/codex-gate.sh" <<<"$out" || fail "an edited hook was not named as drift: $out"
"$fixture/bin/build-adapters.sh" >/dev/null
cmp -s "$fixture/bin/codex-hooks/codex-gate.sh" "$codex/hooks/codex-gate.sh" || fail "an install did not repair the edited hook"

# Basename collisions are owner hooks, including mixed groups. Managed
# handlers are repaired in place without changing the group's matcher or peers.
jq --arg c "$codex/hooks/environment-notice.sh" '
  .hooks.SessionStart = [
    {matcher:"owner-match", hooks:[{type:"command",command:"/opt/team/environment-notice.sh"},{type:"command",command:"/opt/team/audit.sh"}]},
    {hooks:[{type:"command",command:"/opt/team/before.sh"},{type:"command",command:$c,timeout:3},{type:"command",command:"/opt/team/after.sh"}]}]' \
  "$codex/hooks.json" >"$tmp/mixed.json"
cp "$tmp/mixed.json" "$codex/hooks.json"
"$fixture/bin/build-adapters.sh" --check >/dev/null 2>&1 && fail 'mixed managed timeout drift was missed'
"$fixture/bin/build-adapters.sh" >/dev/null
jq '.hooks.SessionStart[1].hooks[1].timeout=10' "$tmp/mixed.json" >"$tmp/expected.json"
cmp -s <(jq -S . "$tmp/expected.json") <(jq -S . "$codex/hooks.json") || fail 'mixed hook group or handler positions changed'
"$fixture/bin/build-adapters.sh" --check >/dev/null || fail 'mixed groups fail check after repair'
cp "$codex/hooks.json" "$tmp/mixed.before"
"$fixture/bin/build-adapters.sh" >/dev/null
cmp -s "$tmp/mixed.before" "$codex/hooks.json" || fail 'mixed group reinstall changed trust identity'
jq '.hooks.SessionStart += [.hooks.SessionStart[1]]' "$codex/hooks.json" >"$tmp/duplicate.json"
cp "$tmp/duplicate.json" "$codex/hooks.json"
"$fixture/bin/build-adapters.sh" >/dev/null 2>&1 && fail 'ambiguous managed duplicates accepted'
cmp -s "$tmp/duplicate.json" "$codex/hooks.json" || fail 'ambiguous registrations changed'
"$fixture/bin/build-adapters.sh" --check >/dev/null 2>&1 && fail 'ambiguous registrations passed check'
cp "$tmp/hooks.before" "$codex/hooks.json"

# The required Bash gate cannot be certified under a different matcher.
jq '.hooks.PreToolUse[1].matcher="Write"' "$codex/hooks.json" >"$tmp/wrong-matcher.json"
cp "$tmp/wrong-matcher.json" "$codex/hooks.json"
"$fixture/bin/build-adapters.sh" --check >/dev/null 2>&1 && fail 'wrong gate matcher passed check'
"$fixture/bin/build-adapters.sh" >/dev/null 2>&1 && fail 'wrong gate matcher was silently accepted'
cmp -s "$tmp/wrong-matcher.json" "$codex/hooks.json" || fail 'wrong matcher registration was rewritten'
cp "$tmp/hooks.before" "$codex/hooks.json"

# A hooks.json that does not parse is left as it is, and the install says why.
# Codex drops every hook in a file it cannot parse (openai/codex#64486), so
# rewriting it from nothing would silently remove the owner's hooks as well.
printf '{ "hooks": ' >"$codex/hooks.json"
cp "$codex/hooks.json" "$tmp/broken.before"
out="$("$fixture/bin/build-adapters.sh" 2>&1)" && fail "an install over an unparseable hooks.json succeeded"
grep -qF "$codex/hooks.json" <<<"$out" || fail "the failure does not name the unparseable file: $out"
cmp -s "$codex/hooks.json" "$tmp/broken.before" || fail "an unparseable hooks.json was rewritten"
out="$("$fixture/bin/build-adapters.sh" --check 2>&1)" && fail "an unparseable hooks.json passed --check"
grep -qF "$codex/hooks.json" <<<"$out" || fail "--check does not name the unparseable file: $out"
cp "$tmp/hooks.before" "$codex/hooks.json"

# An existing file must contain exactly one configuration object. jq accepts
# empty streams and multiple documents unless the caller checks cardinality.
for invalid in whitespace empty multiple-documents array null string number boolean; do
  case "$invalid" in
    whitespace) printf ' \n \n' >"$codex/hooks.json" ;;
    empty) : >"$codex/hooks.json" ;;
    multiple-documents) printf '{}\n{}\n' >"$codex/hooks.json" ;;
    array) printf '[]\n' >"$codex/hooks.json" ;;
    null) printf 'null\n' >"$codex/hooks.json" ;;
    string) printf '"owner configuration"\n' >"$codex/hooks.json" ;;
    number) printf '1\n' >"$codex/hooks.json" ;;
    boolean) printf 'true\n' >"$codex/hooks.json" ;;
  esac
  cp "$codex/hooks.json" "$tmp/invalid.before"
  out="$("$fixture/bin/build-adapters.sh" --check 2>&1)" && fail "$invalid hooks.json passed --check"
  grep -qF "$codex/hooks.json" <<<"$out" || fail "$invalid check did not identify the file"
  cmp -s "$codex/hooks.json" "$tmp/invalid.before" || fail "$invalid check modified the configuration"
  out="$("$fixture/bin/build-adapters.sh" 2>&1)" && fail "$invalid hooks.json accepted by installation"
  grep -qF "$codex/hooks.json" <<<"$out" || fail "$invalid installation did not identify the file"
  cmp -s "$codex/hooks.json" "$tmp/invalid.before" || fail "$invalid installation modified the configuration"
done
cp "$tmp/hooks.before" "$codex/hooks.json"

# The installed hook works from where it was installed.
repo="$tmp/repo"
git init -q -b main "$repo"
decision="$(jq -nc --arg d "$repo" --arg c "git"" push origin main" \
  '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}' |
  "$codex/hooks/codex-gate.sh" | jq -r '.hookSpecificOutput.permissionDecision')"
[[ "$decision" == deny ]] || fail "the installed hook did not refuse a push to main: $decision"

echo "codex hooks install test passed"
