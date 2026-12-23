#!/usr/bin/env bash
set -euo pipefail
# Deliverable standards reach an agent as a link in each tool adapter, never as
# loaded content. This checks the link, that nothing is inlined, that every
# standard on disk is linked, that shared policy agrees across the standards,
# and that the build refuses one it cannot read.
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
generator="${1:-$SRC/bin/build-adapters.sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-standards.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
fixture="$tmp/source with spaces"
mkdir -p "$fixture" "$tmp/home"
copy_source_tree "$SRC" "$fixture" bin rules standards claude
cp "$generator" "$fixture/bin/build-adapters.sh"
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
git init -q "$fixture"
reference="$fixture/standards/visualization.md"
printf '\nStandard-detail-sentinel\n' >>"$reference"
"$fixture/bin/build-adapters.sh" >/dev/null
grep -Fq 'For an ordinary review, read sections 1–8 and 10.' "$fixture/standards/findings-and-evidence.md" ||
  {
    echo 'standards test failed: findings task entry does not route ordinary reviews'
    exit 1
  }
grep -Fq 'A sketch reads sections 1–3 and applicable hard failures in' "$fixture/standards/written-deliverables.md" ||
  {
    echo 'standards test failed: written-deliverables task entry does not route ordinary reviews'
    exit 1
  }
grep -Fq 'A sketch still follows all applicable' "$fixture/standards/findings-and-evidence.md" ||
  {
    echo 'standards test failed: sketch obligations are omitted from task entry'
    exit 1
  }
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
    text = standard.read_text()
    # A standard on main is the recommended default; none carries a status (#536).
    assert not re.search(r'^\*\*STATUS:', text, re.M), f'{standard.name}: carries a status line'
    version = re.search(r'^\*\*Version (\d+\.\d+)\.\*\*$', text, re.M)
    assert version, f'{standard.name}: no version line'
    rows = [line for line in index.splitlines() if line.startswith('|') and f']({standard.name})' in line]
    assert len(rows) == 1, f'{standard.name}: not exactly one index row'
    assert f'| {version[1]} |' in rows[0], f'{standard.name}: index row does not match its version line'
# Compare shared policy after collapsing line wrapping. Item 3's opening
# sentence and item 7 use subject-specific nouns; examples and tier obligations
# belong to each standard and are deliberately outside this comparison.
def words(text):
    return ' '.join(text.split())

subject_openers = {
    'visualization.md': 'A format, notation, legend or label convention that a skill or a formal notation prescribes.',
    'findings-and-evidence.md': 'A format, scale or label set that a skill or a formal method prescribes.',
    'written-deliverables.md': 'A structure or format a skill or a formal method prescribes.',
    'accessibility.md': 'A conformance method or test procedure that a skill or a formal method prescribes.',
    'security.md': 'A procedure or control set that a skill or a formal method prescribes.',
}
shared = {}
for name, opener in subject_openers.items():
    text = (standards / name).read_text()
    scopes = re.findall(r'^## 1\. Scope and what wins\n(.*?)(?=^## |\Z)', text, re.M | re.S)
    assert len(scopes) == 1, f'{name}: expected one shared precedence section'
    entries = re.findall(r'^(\d+)\. ([^\n]+(?:\n   [^\n]+)*)', scopes[0], re.M)
    assert [number for number, _ in entries] == list('1234567'), f'{name}: shared precedence must have ordered entries 1–7'
    precedence = [words(entry) for _, entry in entries]
    assert precedence[2].partition('.')[0] + '.' == opener, f'{name}: shared precedence item 3 changed'
    defaults = "The renderer's defaults." if name == 'visualization.md' else "A tool's defaults."
    assert precedence[6] == defaults, f'{name}: shared precedence item 7 changed'
    precedence[2] = 'A skill or formal method.'
    precedence[6] = "A tool's defaults."

    invariants = re.findall(r'^Never overridden, at any level: [^\n]+(?:\n[^\n]+)*', text, re.M)
    assert len(invariants) == 1, f'{name}: expected one shared never-overridden paragraph'

    if name == 'findings-and-evidence.md':
        assert '[written deliverables](written-deliverables.md#2-tiers)' in scopes[0], f'{name}: shared tier authority missing'
        tiers = re.findall(r'^- \*\*(\w+):\*\* ([^\n]+(?:\n  [^\n]+)*)', scopes[0], re.M)
        promotion = 'A sketch is at the working tier the moment it is saved.'
        assert words(scopes[0]).count(promotion) == 1, f'{name}: shared tier promotion missing or repeated'
    else:
        sections = re.findall(r'^## 2\. Tiers\n(.*?)(?=^## |\Z)', text, re.M | re.S)
        assert len(sections) == 1, f'{name}: expected one shared tiers section'
        rows = [line.split('|')[1:-1] for line in sections[0].splitlines() if line.startswith('|')]
        assert len(rows) == 5 and all(len(row) == 3 for row in rows), f'{name}: expected one three-tier table'
        tiers = [(words(row[0]), words(row[1])) for row in rows[2:]]
        promotion = 'The moment a sketch is saved to a file, a ticket or a document, it is at the working tier.'
        assert words(sections[0]).count(promotion) == 1, f'{name}: shared tier promotion missing or repeated'
    assert [tier for tier, _ in tiers] == ['Sketch', 'Working', 'Deliverable'], f'{name}: shared tier names or order changed'
    meanings = []
    for tier, description in tiers:
        description = words(description).lower()
        if tier == 'Working':
            if name == 'findings-and-evidence.md':
                description = description.replace('. ' + promotion.lower(), '', 1)
                description = description.replace('saved with the work, in ', 'saved with the work: ', 1)
            suffix = ', public or not'
            if name == 'visualization.md' and description.endswith(suffix):
                description = description[:-len(suffix)]
        if tier == 'Deliverable':
            description = re.split(r': |, such as ', description, maxsplit=1)[0]
        meanings.append(description.rstrip('.'))
    shared[name] = (precedence, words(invariants[0]), meanings)

reference = 'written-deliverables.md'
for name, blocks in shared.items():
    for label, actual, expected in zip(('precedence', 'never-overridden paragraph', 'tier meanings'), blocks, shared[reference]):
        assert actual == expected, f'{name}: shared {label} differs from {reference}'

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
        if target.name == 'accessibility.md':
            assert 'user interface' in line and 'web page' in line, f'{file.name}: link does not say when to read it'
        if target.name == 'security.md':
            assert 'trust boundary' in line and 'secrets' in line, f'{file.name}: link does not say when to read it'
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
