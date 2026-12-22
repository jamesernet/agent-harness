#!/usr/bin/env bash
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
generator="${1:-$SRC/bin/build-adapters.sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-session-messages.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
fixture="$tmp/source with spaces"
mkdir -p "$fixture" "$tmp/home"
copy_source_tree "$SRC" "$fixture" bin rules standards claude
cp "$generator" "$fixture/bin/build-adapters.sh"
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"
git init -q "$fixture"
reference="$fixture/rules/session-messages.md"
printf '\nSession-messages-detail-sentinel\n' >>"$reference"
"$fixture/bin/build-adapters.sh" >/dev/null
python3 - "$fixture" "$HOME" <<'PY'
from pathlib import Path
import re
import sys
source, home = map(Path, sys.argv[1:])
for file in [home / '.claude/CLAUDE.md', home / '.codex/AGENTS.md']:
    text = file.read_text()
    match = re.search(r'\[session messages rule\]\(<([^>]+)>\)', text)
    assert match, f'{file.name}: no reachable session messages locator'
    target = Path(match.group(1))
    assert target.resolve() == (source / 'rules/session-messages.md').resolve()
    assert target.is_absolute() and target.is_file(), f'{file.name}: link does not resolve: {target}'
    assert 'Session-messages-detail-sentinel' in target.read_text()
    line = next(l for l in text.splitlines() if 'session messages rule](<' in l)
    for trigger in ('sending or answering a message between sessions', 'unsure what `<session>` to sign with', 'stop and report the missing reference'):
        assert trigger in line, f'{file.name}: the locator line lost: {trigger}'
    loaded = text + ''.join(Path(line[1:]).read_text() for line in text.splitlines() if line.startswith('@'))
    assert 'Session-messages-detail-sentinel' not in loaded, 'the session messages detail was loaded unconditionally'
PY
"$fixture/bin/build-adapters.sh" --check >/dev/null
cp "$HOME/.claude/CLAUDE.md" "$tmp/claude-before"
cp "$HOME/.codex/AGENTS.md" "$tmp/codex-before"

refuse_unusable_reference() {
  for flag in '' --check; do
    if "$fixture/bin/build-adapters.sh" ${flag:+"$flag"} >"$tmp/refusal.log" 2>&1; then
      echo "session messages test failed: unusable reference accepted ($flag)" >&2
      exit 1
    fi
  done
  cmp "$HOME/.claude/CLAUDE.md" "$tmp/claude-before"
  cmp "$HOME/.codex/AGENTS.md" "$tmp/codex-before"
}

mv "$reference" "$tmp/reference-backup"
refuse_unusable_reference
cp "$tmp/reference-backup" "$reference"
: >"$reference"
refuse_unusable_reference
cp "$tmp/reference-backup" "$reference"
if [[ "$(id -u)" != 0 ]]; then
  chmod 000 "$reference"
  refuse_unusable_reference
  chmod 600 "$reference"
fi
echo "Session messages delivery and fail-closed reference checks: passed"
