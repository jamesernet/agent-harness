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

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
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
copy_source_tree "$SRC" "$fixture" bin rules standards claude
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
# unusable Git workflow reference is. A sentinel stands in for each adapter: a
# rebuild from the same tree would write identical bytes, so comparing against
# the real adapter could not show a write.
echo 'sentinel: written before the refused build' >"$HOME/.claude/CLAUDE.md"
echo 'sentinel: written before the refused build' >"$HOME/.codex/AGENTS.md"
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

# No rule or skill tells an agent to run a relative or bare command again, in
# any phrasing: the command or its llmctx forwarder followed by a subcommand, or
# any bin/ path to either. "The agent-harness `repo diff` command" names the
# command without telling anyone to run a path, so it does not match.
# skills/README.md and skills/bundles.conf document this repository, where bin/
# is right. grep, not git grep: a tree with no .git must not pass by default.
subcommands='install|version|doctor|explain|account|skills|agents|client|context|vendor|repo|env|publish'
pattern="(^|[^-./A-Za-z0-9_])(bin/)?(agent-harness|llmctx) ($subcommands)([^A-Za-z]|\$)|bin/(agent-harness|llmctx)([^-A-Za-z]|\$)"
if hits="$(cd "$SRC" && grep -rnE "$pattern" rules skills | grep -vE '^skills/(README\.md|bundles\.conf):')"; then
  fail "these lines name a command path that does not exist outside agent-harness; refer to the agent-harness command named in your tool adapter instead:
$hits"
fi

for bad in 'Run agent-harness repo diff .' '    agent-harness env session' \
  '`bin/llmctx explain mergePolicy`' '`llmctx repo diff .`' '`./bin/agent-harness doctor`' \
  '`~/.local/share/agent-harness/runtime/bin/agent-harness repo diff .`'; do
  grep -qE "$pattern" <<<"$bad" || fail "the guard misses a bare or relative command: $bad"
done
for good in 'with the agent-harness command named in your tool adapter' \
  'the agent-harness `repo diff` command' 'the agent-harness repository'; do
  if grep -qE "$pattern" <<<"$good"; then fail "the guard flags wording that names no path: $good"; fi
done

# The worktree helper sits beside the command, so the same holds for it (#282):
# a rule or skill names `bin/worktree.sh` only on a line scoped to
# agent-harness, and never through a directory such as
# `agent-harness/bin/worktree.sh`, which resolves only next to a checkout.
# Elsewhere it says where the helper is: beside the agent-harness command named
# in the tool adapter. audit-docs-drift's table uses the path as an example of a
# literal reference, not as an instruction. "Scoped" means the two forms in use,
# "(agent-harness;" and "in agent-harness,": a line that only mentions
# agent-harness, as "beside the agent-harness command" does, is not scoped.
wt_any='(^|[^-A-Za-z0-9_])bin/worktree\.sh'
wt_prefixed='[^[:space:]`(]/bin/worktree\.sh'
wt_scoped='(\(|(^|[^A-Za-z])in )agent-harness[;,)]'
worktree_violations() {
  local hit text
  while IFS= read -r hit; do
    text="${hit#*:*:}"
    if grep -qE "$wt_prefixed" <<<"$text" || ! grep -qE "$wt_scoped" <<<"$text"; then
      printf '%s\n' "$hit"
    fi
  done < <(grep -E "$wt_any" || true)
}
hits="$(cd "$SRC" && grep -rn 'worktree\.sh' rules skills |
  grep -vE '^skills/(README\.md|bundles\.conf):' |
  grep -vE '^skills/audit-docs-drift/SKILL\.md:[0-9]+:B  literal, from the repo root ' |
  worktree_violations)" || true
[[ -z "$hits" ]] || fail "these lines name a worktree.sh path that does not exist outside agent-harness; say it sits beside the agent-harness command named in your tool adapter instead:
$hits"

for bad in 'Fall back to `agent-harness/bin/worktree.sh new <branch>` only where' \
  'run `bin/worktree.sh new fix/x` to start' 'in agent-harness, `../agent-harness/bin/worktree.sh status`' \
  'fall back to `bin/worktree.sh new <branch>`, beside the agent-harness command' \
  'run `bin/worktree.sh new x` (see the agent-harness docs)'; do
  [[ -n "$(worktree_violations <<<"sample:1:$bad")" ]] || fail "the worktree guard misses: $bad"
done
for good in '`bin/worktree.sh status --json` (agent-harness; a repo' \
  'worktree helper; in agent-harness, `bin/worktree.sh status --json`. Include' \
  'the `worktree.sh` beside the agent-harness command named in your tool adapter'; do
  [[ -z "$(worktree_violations <<<"sample:1:$good")" ]] || fail "the worktree guard flags a scoped or pathless line: $good"
done

echo "command locator: adapters name a runnable command, a stale one is drift, rules and skills use it: passed"
