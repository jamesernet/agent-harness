#!/usr/bin/env bash
set -euo pipefail
# Every file under rules/ has to reach an agent in some repository other than
# this one: loaded into every session, or named in each tool adapter by its
# installed path. A rule that is neither can only be found by a reader sitting
# in this repository (#328). The check walks the rules/ listing, so a rule added
# later and left unreachable fails here without anyone editing this test.
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
generator="${1:-$SRC/bin/build-adapters.sh}"
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-rule-delivery.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "rule delivery test failed: $*" >&2
  exit 1
}

fixture="$tmp/source with spaces"
mkdir -p "$fixture" "$tmp/home"
copy_source_tree "$SRC" "$fixture" bin rules standards claude
cp "$generator" "$fixture/bin/build-adapters.sh"
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
git init -q "$fixture"
reference="$fixture/rules/materials-flow.md"
printf '\nMaterials-flow-detail-sentinel\n' >>"$reference"
"$fixture/bin/build-adapters.sh" >/dev/null
cp "$HOME/.claude/CLAUDE.md" "$tmp/claude.before-missing-rule"
mv "$fixture/rules/subagent-models.md" "$tmp/subagent-models.md"
if out="$("$fixture/bin/build-adapters.sh" 2>&1)"; then
  fail "adapter build accepted a missing subagent-model rule"
fi
case "$out" in *"missing subagent models rule"*) ;; *) fail "missing-rule refusal was unclear: $out" ;; esac
cmp -s "$tmp/claude.before-missing-rule" "$HOME/.claude/CLAUDE.md" ||
  fail "adapter changed before refusing a missing subagent-model rule"
mv "$tmp/subagent-models.md" "$fixture/rules/subagent-models.md"

# Prints one line for each rule an adapter neither loads nor links, and fails
# if there is one. Loaded means imported by absolute path (Claude Code) or
# present in full (Codex); linked means named by absolute path. A relative path
# counts as neither, because it resolves only inside this repository.
cat >"$tmp/unreached.py" <<'PY'
from pathlib import Path
import re
import sys
source, home = map(Path, sys.argv[1:])
rules = (source / 'rules').resolve()
on_disk = sorted(rules.rglob('*.md'))
assert on_disk, 'fixture has no rules'
unreached = []
for file in [home / '.claude/CLAUDE.md', home / '.codex/AGENTS.md']:
    text = file.read_text()
    imports = {Path(line[1:]) for line in text.splitlines() if line.startswith('@')}
    links = {Path(target) for target in re.findall(r'\]\(<([^>]+)>\)', text)}
    named = {path.resolve() for path in imports | links if path.is_absolute()}
    for rule in on_disk:
        body = rule.read_text()
        # An empty string is found in any text, so an empty rule is loaded by nothing.
        loaded = bool(body.strip()) and body in text
        if rule.resolve() not in named and not loaded:
            unreached.append(f'{file.name}: rules/{rule.relative_to(rules).as_posix()} is neither loaded into every session nor linked')
if unreached:
    sys.exit('\n'.join(unreached))
PY
python3 "$tmp/unreached.py" "$fixture" "$HOME" || fail "a rule under rules/ does not reach an agent"
python3 - "$fixture/rules/behavioral-guidelines.md" "$fixture/rules/subagent-models.md" <<'PY'
import re
import sys
always, detail = [open(path, encoding='utf-8').read() for path in sys.argv[1:]]
words = lambda text: len(re.findall(r"\b[\w’.-]+\b", text))
assert words(always) < 850, f'always-loaded behavioral rule grew to {words(always)} words'
for phrase in ('sized by its role, not by whoever launches it',
               'Launch it without asking, even when the pin',
               'Ask before launching a role above its pin.',
               'Only the main session launches a gating role.',
               'even through a role that pins or inherits',
               'If you can do neither, or the role pins',
               'smallest model that can do', 'equal to or larger',
               'fresh reviewer', 'gpt-6.3',
               'CLAUDE_CODE_SUBAGENT_MODEL_FORCE'):
    assert phrase in detail, f'on-demand model rule omits required policy: {phrase}'
assert words(detail) > 200, 'on-demand rule lost substantive policy detail'
PY

# The check has to notice the next rule, not only this one: a file dropped into
# rules/ and wired to nothing is reported by name, for both adapters. So is an
# empty one, which a search for its text finds in any adapter, and one in a
# subdirectory, which a listing of the top level never sees.
mkdir "$fixture/rules/nested"
for stray in unreached-fixture.md empty-fixture.md nested/unreached-fixture.md; do
  case "$stray" in
    empty-fixture.md) : >"$fixture/rules/$stray" ;;
    *) printf '# A rule nothing loads or links\n' >"$fixture/rules/$stray" ;;
  esac
  "$fixture/bin/build-adapters.sh" >/dev/null
  if out="$(python3 "$tmp/unreached.py" "$fixture" "$HOME" 2>&1)"; then
    fail "a rule that nothing loads or links passed the check: $stray"
  fi
  for adapter in CLAUDE.md AGENTS.md; do
    grep -Fq "$adapter: rules/$stray is neither loaded" <<<"$out" ||
      fail "the check did not name the unreached rule $stray for $adapter: $out"
  done
  rm "$fixture/rules/$stray"
done
rmdir "$fixture/rules/nested"
"$fixture/bin/build-adapters.sh" >/dev/null
# A rule that is a symlink is reached when the file it points at is: the
# adapter names the path it resolves to.
ln -s behavioral-guidelines.md "$fixture/rules/alias-fixture.md"
python3 "$tmp/unreached.py" "$fixture" "$HOME" ||
  fail "a symlink to a rule the adapters load was reported as unreached"
rm "$fixture/rules/alias-fixture.md"

# The materials flow is optional guidance, so it is linked with the line that
# says when to read it and keeps the guard: a pattern and not a default, the
# project's own docs first, nothing set up unless the owner asks.
python3 - "$fixture" "$HOME" <<'PY'
from pathlib import Path
import re
import sys
source, home = map(Path, sys.argv[1:])
reference = (source / 'rules/materials-flow.md').resolve()
for file in [home / '.claude/CLAUDE.md', home / '.codex/AGENTS.md']:
    text = file.read_text()
    lines = [line for line in text.splitlines() if re.search(r'\]\(<[^>]*materials-flow\.md>\)', line)]
    assert len(lines) == 1, f'{file.name}: expected one line linking the materials flow, found {len(lines)}'
    target = Path(re.search(r'\]\(<([^>]+)>\)', lines[0]).group(1))
    assert target.is_absolute(), f'{file.name}: the materials flow is not named by absolute path: {target}'
    assert target.is_file() and target.stat().st_size, f'{file.name}: link does not resolve: {target}'
    assert target.resolve() == reference, f'{file.name}: link leaves the installing checkout: {target}'
    assert 'approved materials' in lines[0], f'{file.name}: link does not say when to read it'
    for guard in ('pattern, not a default', "project's own docs first", 'unless the owner asks'):
        assert guard in lines[0], f'{file.name}: the trigger line lost its guard: {guard}'
    assert 'cannot be read' in lines[0], f'{file.name}: no instruction for an unreadable materials flow'
    loaded = text + ''.join(Path(line[1:]).read_text() for line in text.splitlines() if line.startswith('@'))
    assert 'Materials-flow-detail-sentinel' not in loaded, f'{file.name}: the materials flow was loaded unconditionally'
PY

# What is loaded into every session is read in every repository, where a path
# such as `rules/materials-flow.md` leads nowhere. Only the adapter may name a
# rule, and it names the installed path. A path under another directory that
# happens to be called rules/ is somebody else's and is left alone.
python3 - "$HOME" <<'PY' || fail "a file loaded into every session names a rules/ path that resolves only inside agent-harness; let the adapter name the installed path instead"
from pathlib import Path
import re
import sys
home = Path(sys.argv[1])
relative = re.compile(r'(?<![\w./-])(?:(?:\.{1,2}/)+|agent-harness/)?rules/[\w.-]+')
for bad in ('the agent-harness rule `rules/materials-flow.md`', '[materials flow](../rules/materials-flow.md)',
            'see ./rules/git-workflow.md', '`agent-harness/rules/materials-flow.md`'):
    assert relative.search(bad), f'the guard misses a relative rules/ path: {bad}'
for good in ('[Git workflow](</opt/agent-harness/rules/git-workflow.md>)', '@/opt/source with spaces/rules/handoff-and-briefs.md',
             'a project may keep `.claude/rules/testing.md`', 'the files under `rules/`'):
    assert not relative.search(good), f'the guard flags a path that is not relative to agent-harness: {good}'
named = []
for file in [home / '.claude/CLAUDE.md', home / '.codex/AGENTS.md']:
    text = file.read_text()
    loaded = [(file.name, text)]
    loaded += [(line[1:], Path(line[1:]).read_text()) for line in text.splitlines() if line.startswith('@')]
    for origin, content in loaded:
        for number, line in enumerate(content.splitlines(), 1):
            named += [f'{origin}:{number}: {hit}' for hit in relative.findall(line)]
if named:
    sys.exit('\n'.join(named))
PY

# The adapter names the materials flow by path and never contains it, so a
# build that did not see the file would write a link to nothing. It is refused
# before anything is written, the way an unusable Git workflow reference is. A
# sentinel stands in for each adapter: a rebuild from the same tree would write
# identical bytes, so comparing against the real adapter could not show a write.
"$fixture/bin/build-adapters.sh" --check >/dev/null || fail "a fresh build is not in sync"
echo 'sentinel: written before the refused build' >"$HOME/.claude/CLAUDE.md"
echo 'sentinel: written before the refused build' >"$HOME/.codex/AGENTS.md"
cp "$HOME/.claude/CLAUDE.md" "$tmp/claude-before"
cp "$HOME/.codex/AGENTS.md" "$tmp/codex-before"

refuse_unusable_reference() { # <missing|empty|unreadable>
  local flag
  for flag in '' --check; do
    if "$fixture/bin/build-adapters.sh" ${flag:+"$flag"} >"$tmp/refusal.log" 2>&1; then
      fail "the build accepted a materials flow that is $1 (${flag:-install})"
    fi
    grep -Fq "$1 materials flow rule: $reference" "$tmp/refusal.log" ||
      fail "the refusal does not say the materials flow is $1 (${flag:-install}): $(cat "$tmp/refusal.log")"
  done
  cmp -s "$HOME/.claude/CLAUDE.md" "$tmp/claude-before" || fail "a refused build changed CLAUDE.md"
  cmp -s "$HOME/.codex/AGENTS.md" "$tmp/codex-before" || fail "a refused build changed AGENTS.md"
}

mv "$reference" "$tmp/reference-backup"
refuse_unusable_reference missing
cp "$tmp/reference-backup" "$reference"
: >"$reference"
refuse_unusable_reference empty
cp "$tmp/reference-backup" "$reference"
if [[ "$(id -u)" != 0 ]]; then
  chmod 000 "$reference"
  refuse_unusable_reference unreadable
  chmod 600 "$reference"
fi

echo "rule delivery tests: passed"
