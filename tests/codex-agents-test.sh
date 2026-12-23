#!/usr/bin/env bash
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME CODEX_HOME
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-codex-agents.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
fixture="$tmp/source"
mkdir -p "$fixture" "$tmp/home"
copy_source_tree "$SRC" "$fixture" bin agents
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
git init -q "$fixture"

fail() {
  echo "codex agents test failed: $*" >&2
  exit 1
}
secondary="$tmp/codex-secondary"
git config --global --add llmctx.codexAccount "secondary=$secondary"
for invalid_provider in "" unknown; do
  if "$fixture/bin/agent-harness" agents install "--provider=$invalid_provider" >/dev/null 2>&1; then fail "invalid provider accepted"; fi
done
[[ ! -d "$HOME/.claude/agents" && ! -d "$HOME/.codex/agents" ]] || fail "invalid provider changed accounts"
"$fixture/bin/agent-harness" agents install >/dev/null
target="$HOME/.codex/agents"
for dir in "$target" "$secondary/agents"; do
  [[ -f "$dir/reviewer.toml" && -f "$dir/scout.toml" ]] || fail "native roles missing in $dir"
  [[ ! -e "$dir/implementer.toml" ]] || fail "an unrequested role was installed"
  jq -e '.mode == "copy" and (.agents | keys == ["reviewer", "scout"])' "$dir/.llmctx-managed.json" >/dev/null || fail "invalid native manifest"
done
[[ -f "$HOME/.claude/agents/reviewer.md" ]] || fail "Claude installation changed"

check_content() {
  python3 - "$fixture" "$target" <<'PY'
from pathlib import Path
import sys, tomllib
source, target = map(Path, sys.argv[1:])
for name in ('reviewer', 'scout'):
    data = tomllib.loads((target / (name + '.toml')).read_text())
    keys = {'name', 'description', 'developer_instructions', 'model'}
    assert data['model'] == {'scout': 'gpt-6-luna', 'reviewer': 'gpt-6.1-sol'}[name], data
    # The merge-gating reviewer pins its effort, or Codex gives it the
    # configured default subagent effort (#386); scout pins none.
    if name == 'reviewer':
        keys.add('model_reasoning_effort')
        assert data['model_reasoning_effort'] == 'high', data
    assert set(data) == keys, data
    assert data['name'] == name
    assert data['description']
    body = (source / 'agents' / (name + '.md')).read_text().split('---', 2)[2].strip('\n')
    assert data['developer_instructions'] == body
PY
}
check_content
# scout names a small Codex model. reviewer names the owner's Codex session
# model, so a configured default subagent model cannot replace it (#153), and
# high effort, since a role that pins none runs at the default effort (#386).
grep -q '^model = "gpt-6.1-sol"$' "$target/reviewer.toml" || fail "reviewer does not pin the session model"
grep -q '^model_reasoning_effort = "high"$' "$target/reviewer.toml" || fail "reviewer does not pin high effort"
grep -q '^model = "gpt-6-luna"$' "$target/scout.toml" || fail "scout does not pin gpt-6-luna"
! grep -q '^model_reasoning_effort' "$target/scout.toml" || fail "scout pins an effort"
cp "$target/.llmctx-managed.json" "$tmp/manifest.before"
"$fixture/bin/agent-harness" agents install >/dev/null
cmp -s "$target/.llmctx-managed.json" "$tmp/manifest.before" || fail "repeat install changed the manifest"

# Rendering preserves quotes and newlines without allowing prompt text to become TOML.
printf '\nA "quoted" example with \\slashes and a triple quote: """.\n' >>"$fixture/agents/reviewer.md"
"$fixture/bin/agent-harness" agents install --provider codex >/dev/null
check_content
"$fixture/bin/agent-harness" agents install --provider codex --dev >/dev/null
[[ ! -L "$target/reviewer.toml" ]] || fail "Codex dev mode linked Markdown instead of rendering TOML"

# Pinned and unpinned roles, rendered straight from the library.
# shellcheck source=bin/lib/agents.sh
source "$SRC/bin/lib/agents.sh"
roles="$tmp/roles"
mkdir -p "$roles"
printf '%s\n' '---' 'name: plain' 'description: Plain role.' 'model: haiku' '---' '' 'Body.' >"$roles/plain.md"
printf 'name = "plain"\ndescription = "Plain role."\ndeveloper_instructions = "Body."\n' >"$roles/plain.expected"
llmctx_agent_render codex "$roles/plain.md" >"$roles/plain.out"
cmp -s "$roles/plain.out" "$roles/plain.expected" || fail "an unpinned role no longer renders as before"
printf '%s\n' '---' 'name: pinned' 'description: Pinned role.' 'model: haiku' 'codex-model: gpt-6-luna' 'codex-effort: low' '---' '' 'Body.' >"$roles/pinned.md"
printf 'name = "pinned"\ndescription = "Pinned role."\nmodel = "gpt-6-luna"\nmodel_reasoning_effort = "low"\ndeveloper_instructions = "Body."\n' >"$roles/pinned.expected"
llmctx_agent_render codex "$roles/pinned.md" >"$roles/pinned.out"
cmp -s "$roles/pinned.out" "$roles/pinned.expected" || fail "a pinned role did not render model and effort before the instructions"
# Trailing spaces and tabs after a pin are not part of the value.
printf '%s\n' '---' 'name: spaced' 'description: Spaced role.' 'codex-model: gpt-6-luna   ' "codex-effort: high$(printf '\t') " '---' '' 'Body.' >"$roles/spaced.md"
printf 'name = "spaced"\ndescription = "Spaced role."\nmodel = "gpt-6-luna"\nmodel_reasoning_effort = "high"\ndeveloper_instructions = "Body."\n' >"$roles/spaced.expected"
llmctx_agent_render codex "$roles/spaced.md" >"$roles/spaced.out"
cmp -s "$roles/spaced.out" "$roles/spaced.expected" || fail "trailing whitespace after a pin was copied into the rendered role"
llmctx_agent_render claude "$roles/pinned.md" | cmp -s - "$roles/pinned.md" || fail "Claude did not receive the canonical Markdown"
# A value that needs quoting stays one TOML string.
printf '%s\n' '---' 'name: quoted' 'description: Quoted role.' 'codex-model: a"b\c' '---' '' 'Body.' >"$roles/quoted.md"
llmctx_agent_render codex "$roles/quoted.md" >"$roles/quoted.toml"
python3 - "$roles/quoted.toml" <<'PY' || fail "a model needing quoting did not round-trip through TOML"
import sys, tomllib
d = tomllib.load(open(sys.argv[1], 'rb'))
assert d['model'] == 'a"b\\c', d
assert set(d) == {'name', 'description', 'model', 'developer_instructions'}, d
PY

# Doctor compares the rendered output, not the Claude Markdown bytes.
"$fixture/bin/doctor.sh" --json >"$tmp/doctor.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "codex-agents" and .status == "PASS" and (.detail | contains("2 managed agents")))' "$tmp/doctor.json" >/dev/null || fail "doctor did not inventory native roles"
printf '\n# edited\n' >>"$target/reviewer.toml"
"$fixture/bin/doctor.sh" --json >"$tmp/doctor.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "codex-agents" and .status == "FAIL" and (.detail | contains("reviewer")))' "$tmp/doctor.json" >/dev/null || fail "native drift was not reported"
"$fixture/bin/agent-harness" agents install --provider codex >/dev/null

# Ownership records must describe real entries, not merely parse as JSON.
cp "$target/.llmctx-managed.json" "$tmp/ownership-good.json"
cp "$target/reviewer.toml" "$tmp/reviewer-valid.toml"
for mutation in '.agents.reviewer = null' '.agents.reviewer = {}' \
  '.agents.reviewer.contentHash = 7' '.agents.reviewer.contentHash = "short"' \
  '.agents.retired = {}' '.agents["invalid/name"] = .agents.reviewer' '. , .'; do
  jq "$mutation" "$tmp/ownership-good.json" >"$target/.llmctx-managed.json"
  cp "$target/.llmctx-managed.json" "$tmp/ownership-bad.json"
  printf 'mine\n' >"$target/reviewer.toml"
  printf 'retired mine\n' >"$target/retired.toml"
  if "$fixture/bin/agent-harness" agents install --provider codex --account default >/dev/null 2>&1; then fail "malformed ownership entries were accepted: $mutation"; fi
  cmp -s "$target/.llmctx-managed.json" "$tmp/ownership-bad.json" || fail "malformed ownership was rewritten"
  [[ "$(cat "$target/reviewer.toml")" == mine ]] || fail "malformed ownership overwrote a role"
  [[ "$(cat "$target/retired.toml")" == 'retired mine' ]] || fail "malformed ownership pruned a role"
done
rm "$target/retired.toml"
cp "$tmp/reviewer-valid.toml" "$target/reviewer.toml"
jq '.agents.reviewer = null' "$tmp/ownership-good.json" >"$target/.llmctx-managed.json"
"$fixture/bin/doctor.sh" --json >"$tmp/doctor.json" 2>/dev/null || true
jq -e 'any(.checks[]; .id == "codex-agents" and .status == "FAIL" and (.detail | contains("ownership metadata")))' "$tmp/doctor.json" >/dev/null || fail "doctor accepted malformed ownership entries"
cp "$tmp/ownership-good.json" "$target/.llmctx-managed.json"

# An unsupported marker node must fail before any role or marker target changes.
for marker_kind in directory dangling linked; do
  marker_home="$tmp/marker-$marker_kind"
  marker="$marker_home/agents/.llmctx-managed.json"
  backing="$tmp/backing-$marker_kind.json"
  mkdir -p "$marker_home/agents"
  git config --global --add llmctx.codexAccount "marker-$marker_kind=$marker_home"
  case "$marker_kind" in
    directory) mkdir "$marker" ;;
    dangling) ln -s "$backing" "$marker" ;;
    linked)
      cp "$tmp/ownership-good.json" "$backing"
      ln -s "$backing" "$marker"
      ;;
  esac
  if "$fixture/bin/agent-harness" agents install --provider codex --account "marker-$marker_kind" >/dev/null 2>&1; then fail "unsupported ownership node was accepted: $marker_kind"; fi
  [[ ! -e "$marker_home/agents/reviewer.toml" && ! -e "$marker_home/agents/scout.toml" ]] || fail "unsupported marker left unowned role files"
  if [[ "$marker_kind" == directory ]]; then
    [[ -d "$marker" && ! -L "$marker" && -z "$(ls -A "$marker")" ]] || fail "marker directory changed"
  else
    [[ -L "$marker" && "$(readlink "$marker")" == "$backing" ]] || fail "marker link changed"
    if [[ "$marker_kind" == dangling ]]; then
      [[ ! -e "$backing" && ! -L "$backing" ]] || fail "dangling marker target was created"
    else
      cmp -s "$backing" "$tmp/ownership-good.json" || fail "linked marker target changed"
    fi
  fi
done
git config --global --unset-all llmctx.codexAccount '^marker-'

# A provider-qualified account selection does not touch other accounts.
selected="$tmp/selected"
git config --global --add llmctx.codexAccount "selected=$selected"
cp "$target/reviewer.toml" "$tmp/default.before"
printf '\nSelected-account-only update.\n' >>"$fixture/agents/reviewer.md"
"$fixture/bin/agent-harness" agents install --provider codex --account selected >/dev/null
[[ -f "$selected/agents/reviewer.toml" ]] || fail "selected Codex account was skipped"
cmp -s "$target/reviewer.toml" "$tmp/default.before" || fail "selection changed another Codex account"

# Unmanaged collisions and corrupt manifests remain untouched.
foreign="$tmp/foreign"
git config --global --add llmctx.codexAccount "foreign=$foreign"
mkdir -p "$foreign/agents"
printf 'mine\n' >"$foreign/agents/reviewer.toml"
if "$fixture/bin/agent-harness" agents install --provider codex --account foreign >/dev/null 2>&1; then fail "unmanaged collision succeeded"; fi
[[ "$(cat "$foreign/agents/reviewer.toml")" == mine ]] || fail "unmanaged file was overwritten"
[[ ! -e "$foreign/agents/.llmctx-managed.json" ]] || fail "collision rewrote ownership"
[[ ! -e "$foreign/agents/scout.toml" ]] || fail "collision left an unowned partial install"
cp "$selected/agents/reviewer.toml" "$tmp/selected.before"
jq '.managedBy = "another-installer"' "$selected/agents/.llmctx-managed.json" >"$tmp/foreign-manifest"
cp "$tmp/foreign-manifest" "$selected/agents/.llmctx-managed.json"
if "$fixture/bin/agent-harness" agents install --provider codex --account selected >/dev/null 2>&1; then fail "foreign ownership succeeded"; fi
cmp -s "$selected/agents/.llmctx-managed.json" "$tmp/foreign-manifest" || fail "foreign ownership was overwritten"
cmp -s "$selected/agents/reviewer.toml" "$tmp/selected.before" || fail "foreign ownership changed the role"
printf '{bad\n' >"$selected/agents/.llmctx-managed.json"
if
  cp "$target/reviewer.toml" "$tmp/default.before"
  printf '\nSelected-account-only update.\n' >>"$fixture/agents/reviewer.md"
  "$fixture/bin/agent-harness" agents install --provider codex --account selected >/dev/null 2>&1
then fail "corrupt ownership succeeded"; fi
cmp -s "$selected/agents/reviewer.toml" "$tmp/selected.before" || fail "corrupt ownership changed the role"

# Retired generated copies are pruned; hand-edited retired copies survive unowned.
cp "$fixture/agents/scout.md" "$tmp/scout.md"
rm "$fixture/agents/scout.md"
"$fixture/bin/agent-harness" agents install --provider codex --account default >/dev/null
[[ ! -e "$target/scout.toml" ]] || fail "retired generated role survived"
cp "$tmp/scout.md" "$fixture/agents/scout.md"
"$fixture/bin/agent-harness" agents install --provider codex --account default >/dev/null
printf '\n# mine\n' >>"$target/scout.toml"
rm "$fixture/agents/scout.md"
"$fixture/bin/agent-harness" agents install --provider codex --account default >/dev/null 2>&1
[[ -f "$target/scout.toml" ]] || fail "edited retired role was removed"
jq -e '.agents | has("scout") | not' "$target/.llmctx-managed.json" >/dev/null || fail "edited retired role stayed managed"

echo "codex agents tests: passed"
