#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=fixtures/copy-source-tree.sh
source "$SCRIPT_DIR/fixtures/copy-source-tree.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-source-copy.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "source copy test failed: $*" >&2
  exit 1
}

repo="$tmp/source with spaces"
copy="$tmp/copy with spaces"
mkdir -p "$repo/templates/teams/example/.venv" "$repo/build" "$repo/bin"
git init -q "$repo"
printf '.venv/\nbuild/\n' >"$repo/.gitignore"
printf 'required source\n' >"$repo/bin/tool.sh"
printf 'generated environment\n' >"$repo/templates/teams/example/.venv/poison"
printf 'generated build output\n' >"$repo/build/poison"
git -C "$repo" add .gitignore bin/tool.sh

copy_source_tree "$repo" "$copy"
cmp "$repo/bin/tool.sh" "$copy/bin/tool.sh" || fail "required source was lost"
[[ ! -e "$copy/templates/teams/example/.venv" ]] ||
  fail "source snapshot copied the ignored generated environment"
[[ ! -e "$copy/build" ]] || fail "source snapshot copied ignored build output"

# Working-tree content wins over the index or HEAD, including new files.
printf 'removed source\n' >"$repo/removed.txt"
printf 'old path\n' >"$repo/old-name.txt"
printf 'file replaced by directory\n' >"$repo/replaced"
git -C "$repo" add removed.txt old-name.txt replaced
git -C "$repo" -c user.name=test -c user.email=test@example.com commit -q -m baseline
printf 'staged change\n' >"$repo/bin/tool.sh"
git -C "$repo" add bin/tool.sh
printf 'unstaged change\n' >"$repo/bin/tool.sh"
chmod +x "$repo/bin/tool.sh"
printf 'leading name\n' >"$repo/-leading-name"
printf 'new source\n' >"$repo/bin/new source.sh"
printf 'tracked despite ignore\n' >"$repo/kept.local"
printf '*.local\n' >>"$repo/.gitignore"
git -C "$repo" add -f kept.local
git -C "$repo" mv old-name.txt renamed.txt
rm "$repo/removed.txt" "$repo/replaced"
mkdir -p "$repo/replaced/.venv"
printf 'replacement source\n' >"$repo/replaced/source.txt"
printf 'generated environment\n' >"$repo/replaced/.venv/poison"
odd_name=$'odd\nname.md'
printf 'unusual path\n' >"$repo/$odd_name"
ln -s missing-target "$repo/broken-link"
git init -q "$repo/nested"
printf 'nested repository\n' >"$repo/nested/source.txt"
git -C "$repo/nested" add source.txt
git -C "$repo/nested" -c user.name=test -c user.email=test@example.com commit -q -m nested

copy_source_tree "$repo" "$tmp/working"
for path in bin/tool.sh 'bin/new source.sh' kept.local renamed.txt replaced/source.txt '-leading-name' "$odd_name"; do
  cmp "$repo/$path" "$tmp/working/$path" || fail "working-tree source changed: $path"
done
[[ -x "$tmp/working/bin/tool.sh" ]] || fail "snapshot lost executable source mode"
[[ ! -e "$tmp/working/removed.txt" && ! -e "$tmp/working/old-name.txt" ]] ||
  fail "snapshot resurrected deleted or renamed source"
[[ ! -e "$tmp/working/replaced/.venv" ]] || fail "snapshot recursively copied a directory entry"
[[ ! -e "$tmp/working/nested" && ! -e "$tmp/working/.git" ]] || fail "snapshot copied repository metadata or a nested repo"
[[ -L "$tmp/working/broken-link" && "$(readlink "$tmp/working/broken-link")" == missing-target ]] ||
  fail "snapshot lost a dangling source symlink"

# A fixture can construct its own ignored content; copying source must not
# remove it or replace it with the source checkout's generated output.
mkdir -p "$copy/templates/teams/example/.venv"
printf 'fixture-owned\n' >"$copy/templates/teams/example/.venv/owned"
copy_source_tree "$repo" "$copy"
[[ -f "$copy/templates/teams/example/.venv/owned" && ! -e "$copy/templates/teams/example/.venv/poison" ]] ||
  fail "source snapshot changed the fixture's own ignored files"

# A Git hook's exported repository variables must not select another index,
# and the snapshot must not unset those variables in its caller.
foreign="$tmp/foreign"
git init -q "$foreign"
printf 'foreign source\n' >"$foreign/foreign.txt"
git -C "$foreign" add foreign.txt
export GIT_DIR="$foreign/.git" GIT_WORK_TREE="$foreign" GIT_INDEX_FILE="$foreign/.git/index"
status=0
copy_source_tree "$repo" "$tmp/from-hook" 2>"$tmp/hook.err" || status=$?
[[ "$status" == 0 && -f "$tmp/from-hook/bin/tool.sh" ]] ||
  fail "snapshot followed the hook's inherited Git context: $(cat "$tmp/hook.err")"
[[ "$GIT_DIR" == "$foreign/.git" && "$GIT_WORK_TREE" == "$foreign" && "$GIT_INDEX_FILE" == "$foreign/.git/index" ]] ||
  fail "snapshot changed the caller's Git context"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

# Some consumers need only named source paths, not the whole checkout.
copy_source_tree "$repo" "$tmp/scoped" bin renamed.txt
[[ -f "$tmp/scoped/bin/tool.sh" && -f "$tmp/scoped/renamed.txt" ]] ||
  fail "scoped snapshot lost requested source"
[[ ! -e "$tmp/scoped/.gitignore" && ! -e "$tmp/scoped/kept.local" ]] ||
  fail "scoped snapshot copied unrequested source"

# Every test that snapshots source goes through copy_source_tree. A recursive
# cp takes what Git ignores under the source too, and two came back within a
# day of the others being moved (#371). Only a copy from $SRC is recognised.
raw="$(grep -lE 'cp[[:space:]]+-[A-Za-z]*[Rra][A-Za-z]*[[:space:]].*\$[{]?SRC[}]?/' "$SCRIPT_DIR"/*.sh || true)"
[[ -z "$raw" ]] || fail "a test copies source with a recursive cp, not copy_source_tree: $raw"

echo "source copy tests: passed"
