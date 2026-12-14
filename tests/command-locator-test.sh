#!/usr/bin/env bash
set -euo pipefail

# Rules and skills are read in every repository, not only this one, so a line
# telling an agent to run `bin/agent-harness ...` or a bare `agent-harness ...`
# names a path that does not exist where it is read (#256). The adapters state
# the command's absolute path instead, and the rules and skills refer to "the
# agent-harness command named in your tool adapter". This test holds all three
# ends of that: the adapters name a runnable path, a stale one is drift, and no
# rule or skill goes back to a relative or bare form.

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-command-locator.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT

fail() {
  echo "command locator test failed: $*" >&2
  exit 1
}

# A fixture checkout whose path has a space, as git-workflow-test.sh uses: an
# install from a path like this is where a quoting slip would show.
fixture="$tmp/source with spaces"
mkdir -p "$fixture" "$tmp/home"
cp -R "$SRC/bin" "$SRC/rules" "$SRC/standards" "$SRC/claude" "$fixture/"
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
git init -q "$fixture"
"$fixture/bin/build-adapters.sh" >/dev/null

# Another repository, where the rules and skills are actually read.
other="$tmp/other project"
git init -q "$other"
other="$(cd "$other" && pwd -P)" # repo diff prints the resolved path

locator() { # <adapter> -> the command path the adapter names
  python3 - "$1" <<'PY'
import re, sys
text = open(sys.argv[1]).read()
found = re.findall(r'The agent-harness command on this machine is `([^`]+)`', text)
if len(found) != 1:
    sys.exit(f'{sys.argv[1]}: expected one command locator, found {len(found)}')
print(found[0])
PY
}

for adapter in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md"; do
  command_path="$(locator "$adapter")" || fail "$adapter names no command"
  [[ -x "$command_path" ]] || fail "$adapter names a command that is not executable: $command_path"
  named="$(cd "$(dirname "$command_path")" && pwd -P)/$(basename "$command_path")"
  expected="$(cd "$fixture/bin" && pwd -P)/agent-harness"
  [[ "$named" == "$expected" ]] ||
    fail "$adapter names $command_path, not the installing checkout's bin/agent-harness"
  # Each instruction #256 rewrote, run as an agent in another repository would
  # run it: the path from the adapter, from inside that repository.
  (cd "$other" && "$command_path" explain mergePolicy >/dev/null) ||
    fail "explain mergePolicy did not run from another repository"
  (cd "$other" && "$command_path" env session >/dev/null) ||
    fail "env session did not run from another repository"
  out="$(cd "$other" && "$command_path" repo diff . 2>&1)" || true
  case "$out" in
    "Repository: $other"*) ;;
    *) fail "repo diff . did not report on the other repository: $out" ;;
  esac
done

# A stale path is drift, and doctor's adapters check is this --check
# (bin/doctor.sh), so doctor catches it too.
"$fixture/bin/build-adapters.sh" --check >/dev/null || fail "a fresh build is not in sync"
for adapter in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md"; do
  cp "$adapter" "$tmp/adapter-before"
  python3 - "$adapter" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
open(p, 'w').write(s.replace('/bin/agent-harness`', '/moved/bin/agent-harness`', 1))
PY
  cmp -s "$adapter" "$tmp/adapter-before" && fail "the stale-path edit changed nothing in $adapter"
  if "$fixture/bin/build-adapters.sh" --check >/dev/null 2>&1; then
    fail "--check accepted a stale command path in $adapter"
  fi
  cp "$tmp/adapter-before" "$adapter"
done

# A command that cannot run is refused before anything is written, the way an
# unusable Git workflow reference is.
cp "$HOME/.claude/CLAUDE.md" "$tmp/claude-before"
cp "$HOME/.codex/AGENTS.md" "$tmp/codex-before"
chmod -x "$fixture/bin/agent-harness"
for flag in '' --check; do
  if "$fixture/bin/build-adapters.sh" ${flag:+"$flag"} >"$tmp/refusal.log" 2>&1; then
    fail "a non-executable command was accepted (${flag:-install})"
  fi
  grep -Fq 'agent-harness command' "$tmp/refusal.log" ||
    fail "the refusal does not name the command: $(cat "$tmp/refusal.log")"
done
chmod +x "$fixture/bin/agent-harness"
cmp -s "$HOME/.claude/CLAUDE.md" "$tmp/claude-before" || fail "a refused build changed CLAUDE.md"
cmp -s "$HOME/.codex/AGENTS.md" "$tmp/codex-before" || fail "a refused build changed AGENTS.md"

# No rule or skill tells an agent to run a relative or bare command again.
# skills/README.md documents this repository, where bin/ is right.
# grep, not git grep: a tree with no .git (an archive) must not pass by default.
if hits="$(cd "$SRC" && grep -rnE '`bin/agent-harness|`agent-harness ' rules skills | grep -v '^skills/README\.md:')"; then
  fail "these lines name a command path that does not exist outside agent-harness; refer to the agent-harness command named in your tool adapter instead:
$hits"
fi

echo "command locator: adapters name a runnable command, a stale one is drift, rules and skills use it: passed"
