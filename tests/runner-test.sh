#!/usr/bin/env bash
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-runner-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
fixture="$tmp/source with spaces and apostrophe's"
mkdir -p "$fixture" "$tmp/account home"
copy_source_tree "$SRC" "$fixture" bin rules standards claude skills/README.md
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
CLI="$fixture/bin/agent-harness"
RUN=(env "HOME=$tmp/account home" "CODEX_HOME=$tmp/codex home" "$CLI")

fail() {
  echo "runner test failed: $*" >&2
  exit 1
}

# Rendering from a linked worktree is safe: it must not install, register an
# account, or even consult a malformed account registry.
git config --global --add llmctx.claudeAccount malformed
for runner in claude codex grok gemini; do
  "${RUN[@]}" runner render "$runner" >"$tmp/$runner.md"
  [[ -s "$tmp/$runner.md" ]] || fail "$runner rendered nothing"
  grep -Fq 'Global Defaults' "$tmp/$runner.md" || fail "$runner has no shared rules"
  grep -Fq "$fixture/skills/README.md" "$tmp/$runner.md" || fail "$runner cannot discover the optional skill library"
done
grep -Fq 'Grok specifics' "$tmp/grok.md" || fail 'Grok adapter missing'
grep -Fq 'not installed' "$tmp/grok.md" || fail 'Grok control limit omitted'
grep -Fq 'Codex specifics' "$tmp/codex.md" || fail 'Codex adapter missing'
grep -Fq 'Gemini CLI specifics' "$tmp/gemini.md" || fail 'Gemini adapter missing'
grep -Fq 'manual wiring' "$tmp/gemini.md" || fail 'Gemini wiring limit omitted'
grep -Fq '# Global Behavioral Guidelines' "$tmp/gemini.md" || fail 'Gemini shared rules missing'
grep -Fq "$fixture/standards/accessibility.md" "$tmp/gemini.md" || fail 'Gemini standard missing'
python3 - "$fixture" "$tmp/gemini.md" <<'PY'
import re
import sys
from pathlib import Path
source, output = map(Path, sys.argv[1:])
text = output.read_text()
links = set(re.findall(r'\]\(<([^>]+)>\)', text))
for rule in (source / 'rules').rglob('*.md'):
    assert str(rule) in links or rule.read_text().strip() in text, f'Gemini cannot discover {rule.name}'
for standard in ('visualization', 'findings-and-evidence', 'written-deliverables', 'accessibility'):
    path = source / f'standards/{standard}.md'
    assert str(path) in links, f'Gemini cannot discover {path.name}'
    assert path.read_text() not in text, f'Gemini loads {path.name} unconditionally'
PY
[[ "$(wc -c <"$tmp/grok.md" | tr -d ' ')" -lt 10000 ]] || fail 'Grok rule file can be truncated'
[[ ! -e "$tmp/account home/.claude" && ! -e "$tmp/codex home" ]] || fail 'render installed account files'
if env "HOME=$tmp/account home" "$fixture/bin/build-adapters.sh" --render '' >"$tmp/out" 2>"$tmp/error"; then
  fail 'empty render target accepted'
fi
[[ ! -s "$tmp/out" && ! -e "$tmp/account home/.claude" ]] || fail 'invalid render target installed files'
if env "HOME=$tmp/account home" "$fixture/bin/build-adapters.sh" --render grok --check >"$tmp/out" 2>"$tmp/error"; then
  fail 'render and check combination accepted'
fi

# Option presence matters even when an account value is explicitly empty.
for form in equals separate; do
  args=(--render grok --account=)
  [[ "$form" != separate ]] || args=(--account '' --render grok)
  status=0
  env "HOME=$tmp/account home" "$fixture/bin/build-adapters.sh" "${args[@]}" >"$tmp/out" 2>"$tmp/error" || status=$?
  [[ "$status" == 2 && ! -s "$tmp/out" && ! -e "$tmp/account home/.claude" ]] || fail 'empty account bypassed render exclusion'
done
# Repeated --render retains the existing last-target-wins behavior.
env "HOME=$tmp/account home" "$fixture/bin/build-adapters.sh" --render claude --render grok >"$tmp/out"
cmp -s "$tmp/out" "$tmp/grok.md" || fail 'repeated render behavior changed'

# All shared rules must be readable before any renderer emits output.
if [[ "$(id -u)" != 0 ]]; then
  chmod 000 "$fixture/rules/behavioral-guidelines.md"
  for runner in claude codex grok gemini; do
    if "${RUN[@]}" runner render "$runner" >"$tmp/out" 2>"$tmp/error"; then
      fail "$runner accepted an unreadable shared rule"
    fi
    [[ ! -s "$tmp/out" ]] || fail "$runner emitted partial unreadable-rule output"
  done
  chmod 644 "$fixture/rules/behavioral-guidelines.md"
fi

# Long valid checkout paths must fail before printing a truncated Grok rule.
deep="$tmp"
for _ in 1 2 3 4 5 6; do deep="$deep/$(printf '%0100d' 0)"; done
mkdir -p "$deep/source"
cp -R "$fixture/." "$deep/source/"
if env "HOME=$tmp/account home" "$deep/source/bin/build-adapters.sh" --render grok >"$tmp/out" 2>"$tmp/error"; then
  [[ "$(wc -m <"$tmp/out")" -le 10000 ]] || fail 'deep-path Grok output exceeds its limit'
else
  [[ ! -s "$tmp/out" ]] || fail 'oversized Grok output was partially printed'
  grep -qF 'shorter path' "$tmp/error" || fail 'oversized Grok refusal lacks a remedy'
fi

"${RUN[@]}" runner describe grok >"$tmp/description.json"
jq -e '.runner == "grok" and .runtimeVerified == false and
  .managedInstall == false and .controls.outwardWrites == "behavioral"' \
  "$tmp/description.json" >/dev/null || fail 'Grok description overstates controls'
jq -e '.limits | test("CLAUDE_CONFIG_DIR") and test("~/[.]claude")' \
  "$tmp/description.json" >/dev/null || fail 'Grok description omits that it reads the default Claude account'
"${RUN[@]}" runner describe codex >"$tmp/description.json"
jq -e '.runner == "codex" and .runtimeVerified == false and
  .controls.protectedPush == "trusted-hook" and .controls.outwardWrites == "behavioral"' \
  "$tmp/description.json" >/dev/null || fail 'Codex coverage is inaccurate'
for other in claude codex gemini; do
  "${RUN[@]}" runner describe "$other" >"$tmp/description.json"
  jq -e '.limits | test("CLAUDE_CONFIG_DIR") | not' \
    "$tmp/description.json" >/dev/null || fail "$other description carries the Grok account limit"
done
"${RUN[@]}" runner describe gemini >"$tmp/description.json"
jq -e '.runner == "gemini" and .instructionFile == "GEMINI.md" and
  .runtimeVerified == false and .managedInstall == false and
  .controls.protectedPush == "manual-hook-unverified" and
  .controls.outwardWrites == "behavioral" and .controls.preflight == "manual-session-hook-unverified"' \
  "$tmp/description.json" >/dev/null || fail 'Gemini coverage is inaccurate'
"${RUN[@]}" runner hooks gemini >"$tmp/hooks.json"
jq -e '.hooks.BeforeTool[0].matcher == "^run_shell_command$" and
  (.hooks.BeforeTool[0].hooks | length) == 1 and
  (.hooks.SessionStart[0].hooks | length) == 1 and
  (.hooks | keys | sort) == ["BeforeTool", "SessionStart"]' "$tmp/hooks.json" >/dev/null || fail 'Gemini hook events differ from coverage'
# Execute the rendered registration with an irrelevant payload: this only
# checks shell quoting of a source path containing spaces and an apostrophe.
command="$(jq -r '.hooks.BeforeTool[0].hooks[0].command' "$tmp/hooks.json")"
printf '{"hook_event_name":"BeforeTool","tool_name":"read_file"}\n' | bash -c "$command" >"$tmp/out"
jq -e '.decision == "allow"' "$tmp/out" >/dev/null || fail 'Gemini registration path quoting failed'
[[ ! -e "$tmp/account home/.gemini" ]] || fail 'Gemini rendering installed settings'

for provider in ollama lmstudio; do
  "${RUN[@]}" runner local-config "$provider" >"$tmp/$provider.toml"
  python3 - "$tmp/$provider.toml" "$provider" <<'PY'
import sys, tomllib
from pathlib import Path
config = tomllib.loads(Path(sys.argv[1]).read_text())
assert config['model_provider'] == config['oss_provider'] == sys.argv[2]
assert config['web_search'] == 'disabled'
assert config['sandbox_workspace_write']['network_access'] is False
assert 'model' not in config and 'profiles' not in config
assert not any('key' in key or 'url' in key for key in config)
PY
done

for args in 'render unknown' 'describe unknown' 'render' 'unknown codex' 'render grok extra' 'local-config remote' 'hooks codex'; do
  status=0
  # Intentional splitting of a fixed list, never user data.
  # shellcheck disable=SC2086
  "${RUN[@]}" runner $args >"$tmp/out" 2>"$tmp/error" || status=$?
  [[ "$status" == 2 && ! -s "$tmp/out" ]] || fail "invalid arguments accepted: $args"
done

echo 'runner tests: passed'
