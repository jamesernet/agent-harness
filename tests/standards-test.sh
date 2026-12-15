#!/usr/bin/env bash
set -euo pipefail
# Deliverable standards reach an agent as a link in each tool adapter, never as
# loaded content. This checks the link, that nothing is inlined, that every
# standard on disk is linked, and that the build refuses one it cannot read.
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
generator="${1:-$SRC/bin/build-adapters.sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-standards.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
fixture="$tmp/source with spaces"
mkdir -p "$fixture" "$tmp/home"
cp -R "$SRC/bin" "$SRC/rules" "$SRC/standards" "$SRC/claude" "$fixture/"
cp "$generator" "$fixture/bin/build-adapters.sh"
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
git init -q "$fixture"
reference="$fixture/standards/visualization.md"
printf '\nStandard-detail-sentinel\n' >>"$reference"
"$fixture/bin/build-adapters.sh" >/dev/null
python3 - "$fixture" "$HOME" <<'PY'
from pathlib import Path
import re
import sys
source, home = map(Path, sys.argv[1:])
standards = source / 'standards'
on_disk = {p.resolve() for p in standards.glob('*.md') if p.name != 'README.md'}
assert on_disk, 'fixture has no standards'
index = (standards / 'README.md').read_text()
for standard in on_disk:
    status = re.search(r'^\*\*STATUS: (\w+)\.\*\* Version (\d+\.\d+)\.$', standard.read_text(), re.M)
    assert status, f'{standard.name}: no status line'
    rows = [line for line in index.splitlines() if line.startswith('|') and f']({standard.name})' in line]
    assert len(rows) == 1, f'{standard.name}: not exactly one index row'
    assert f'| {status[1]}, {status[2]} |' in rows[0], f'{standard.name}: index row does not match its status line'
for file in [home / '.claude/CLAUDE.md', home / '.codex/AGENTS.md']:
    text = file.read_text()
    assert text.count('## Deliverable standards') == 1, f'{file.name}: section missing or repeated'
    section = text.split('## Deliverable standards', 1)[1].split('\n## ', 1)[0]
    assert 'cannot be read' in section, f'{file.name}: no instruction for an unreadable standard'
    assert '`docs/standards/`' in section, f'{file.name}: no instruction to read the project differences'
    linked = set()
    for line in section.splitlines():
        match = re.search(r'\]\(<([^>]+)>\)', line)
        if not match:
            continue
        target = Path(match.group(1))
        assert target.is_file() and target.stat().st_size, f'{file.name}: link does not resolve: {target}'
        assert target.resolve().parent == standards.resolve(), f'{file.name}: link leaves standards/: {target}'
        linked.add(target.resolve())
        if target.name == 'visualization.md':
            assert 'chart' in line and 'diagram' in line, f'{file.name}: link does not say when to read it'
        if target.name == 'findings-and-evidence.md':
            assert 'finding' in line and 'severity' in line, f'{file.name}: link does not say when to read it'
        if target.name == 'written-deliverables.md':
            assert 'report' in line and 'proposal' in line, f'{file.name}: link does not say when to read it'
    assert linked == on_disk, f'{file.name}: linked {sorted(linked)} but standards/ holds {sorted(on_disk)}'
    imports = [line[1:] for line in text.splitlines() if line.startswith('@')]
    assert not any('/standards/' in path for path in imports), f'{file.name}: a standard is imported'
    loaded = text + ''.join(Path(path).read_text() for path in imports)
    assert 'Standard-detail-sentinel' not in loaded, f'{file.name}: a standard was loaded unconditionally'
PY
"$fixture/bin/build-adapters.sh" --check >/dev/null
cp "$HOME/.claude/CLAUDE.md" "$tmp/claude-before"
cp "$HOME/.codex/AGENTS.md" "$tmp/codex-before"

refuse_unusable_standard() {
  for flag in '' --check; do
    if "$fixture/bin/build-adapters.sh" ${flag:+"$flag"} >"$tmp/refusal.log" 2>&1; then
      echo "standards test failed: unusable standard accepted ($flag)" >&2
      exit 1
    fi
  done
  cmp "$HOME/.claude/CLAUDE.md" "$tmp/claude-before"
  cmp "$HOME/.codex/AGENTS.md" "$tmp/codex-before"
}

mv "$reference" "$tmp/reference-backup"
refuse_unusable_standard
cp "$tmp/reference-backup" "$reference"
: >"$reference"
refuse_unusable_standard
cp "$tmp/reference-backup" "$reference"
if [[ "$(id -u)" != 0 ]]; then
  chmod 000 "$reference"
  refuse_unusable_standard
  chmod 600 "$reference"
fi
echo "standards tests: passed"
