#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-skills-adoption-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
# Failed fixtures remain available at the path reported by fail().
cleanup() {
  local status=$?
  if [[ "$status" -eq 0 ]]; then
    rm -rf "$tmp"
  fi
}
trap cleanup EXIT
fixture="$tmp/source"
mkdir -p "$fixture/bin/lib" "$fixture/skills/owned/references/empty" "$fixture/skills/unselected"
cp "$SRC/bin/skills-install.sh" "$fixture/bin/"
cp "$SRC/bin/lib/skills.sh" "$SRC/bin/lib/accounts.sh" "$fixture/bin/lib/"
printf '%s\n' '# Owned skill' >"$fixture/skills/owned/SKILL.md"
printf '%s\n' 'reference' >"$fixture/skills/owned/references/space name.txt"
printf '%s\n' 'hidden' >"$fixture/skills/owned/.hidden"
printf '%s\n' '# Unselected skill' >"$fixture/skills/unselected/SKILL.md"
printf '%s\n' 'default|owned' 'other|unselected' >"$fixture/skills/bundles.conf"
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME

fail() {
  echo "skill adoption test failed: $* (fixtures: $tmp)" >&2
  exit 1
}

prepare_unmanaged() {
  test_home="$tmp/$mode-$1-home"
  destination="$test_home/.claude/skills/owned"
  mkdir -p "$test_home/.claude/skills/unselected" "$test_home/.claude/skills/local"
  printf '%s\n' 'unselected owner content' >"$test_home/.claude/skills/unselected/note"
  ln -s missing "$test_home/.claude/skills/local/owner-link"
  cp -R "$fixture/skills/owned" "$destination"
}

snapshot_targets() {
  local entry
  find "$test_home/.claude/skills" -print0 | while IFS= read -r -d '' entry; do
    LC_ALL=C ls -lid "$entry"
    if [[ -L "$entry" ]]; then
      readlink "$entry"
    elif [[ -f "$entry" ]]; then
      cat "$entry"
    fi
  done
}

assert_conflict() {
  local label="$1" status=0
  shift
  snapshot_targets >"$tmp/before"
  HOME="$test_home" "$@" "$fixture/bin/skills-install.sh" "${mode_args[@]}" >"$tmp/$mode-$label.log" 2>&1 || status=$?
  snapshot_targets >"$tmp/after"
  [[ "$status" -ne 0 ]] || fail "$label was adopted"
  grep -Fq "conflict: $destination is not managed" "$tmp/$mode-$label.log" || fail "$label did not report its conflict"
  cmp -s "$tmp/before" "$tmp/after" || fail "$mode $label changed selected or unselected owner entries"
}

for mode in copy dev; do
  mode_args=(--bundle default)
  [[ "$mode" != dev ]] || mode_args+=(--dev)

  prepare_unmanaged ignored-backup
  printf '%s\n' 'owner backup' >"$destination/references/local.bak"
  printf '%s\n' "GLOBIGNORE='*.bak'" >"$tmp/ignore-startup"
  assert_conflict ignored-backup env BASH_ENV="$tmp/ignore-startup"

  prepare_unmanaged nocasematch
  mv "$destination/.hidden" "$destination/rename-intermediate"
  mv "$destination/rename-intermediate" "$destination/.HIDDEN"
  printf '%s\n' 'shopt -s nocasematch' >"$tmp/nocase-startup"
  assert_conflict nocasematch env BASHOPTS=nocasematch BASH_ENV="$tmp/nocase-startup"

  # A case variant is reserved only when the filesystem aliases the actual
  # marker pathname. Case-sensitive filesystems cannot exercise that alias.
  printf '%s\n' 'owner metadata' >"$fixture/skills/owned/.LLMCTX-MANAGED.JSON"
  if [[ -e "$fixture/skills/owned/.llmctx-managed.json" ]]; then
    prepare_unmanaged marker-alias
    assert_conflict marker-alias
  else
    echo "skill adoption tests: skipped $mode marker alias (case-sensitive filesystem)"
  fi
  rm "$fixture/skills/owned/.LLMCTX-MANAGED.JSON"

  prepare_unmanaged readonly-globignore
  printf '%s\n' "readonly GLOBIGNORE='*.bak'" >"$tmp/readonly-startup"
  assert_conflict readonly-globignore env BASH_ENV="$tmp/readonly-startup"

  # The hash excludes symlinks, but adoption must preserve every owner entry.
  prepare_unmanaged broken-link
  ln -s missing "$destination/local-link"
  assert_conflict broken-link
  [[ -L "$destination/local-link" && "$(readlink "$destination/local-link")" == missing ]] ||
    fail "broken symlink was removed or changed"
  [[ ! -e "$destination/.llmctx-managed.json" ]] || fail "conflicting directory was marked managed"

  prepare_unmanaged nested-marker
  printf '%s\n' 'owner metadata' >"$destination/references/.llmctx-managed.json"
  assert_conflict nested-marker
  [[ "$(cat "$destination/references/.llmctx-managed.json")" == 'owner metadata' ]] ||
    fail "nested marker-named owner file was changed"

  prepare_unmanaged file-mode
  chmod u+x "$destination/SKILL.md"
  assert_conflict file-mode
  [[ -x "$destination/SKILL.md" ]] || fail "owner file permissions were changed"

  prepare_unmanaged directory-mode
  chmod go-rx "$destination/references/empty"
  assert_conflict directory-mode

  prepare_unmanaged root-mode
  chmod go-rx "$destination"
  assert_conflict root-mode

  prepare_unmanaged root-marker
  printf '%s\n' '{"managedBy":"someone-else"}' >"$destination/.llmctx-managed.json"
  assert_conflict root-marker

  # Matching source entries are still ambiguous when their types or names are
  # deliberately outside the supported adoption inventory.
  printf '%s\n' '{}' >"$fixture/skills/owned/.llmctx-managed.json"
  prepare_unmanaged matching-root-marker
  assert_conflict matching-root-marker
  rm "$fixture/skills/owned/.llmctx-managed.json"

  mkdir "$fixture/skills/owned/references/.llmctx-managed.json"
  prepare_unmanaged matching-nested-marker-directory
  assert_conflict matching-nested-marker-directory
  rmdir "$fixture/skills/owned/references/.llmctx-managed.json"

  ln -s SKILL.md "$fixture/skills/owned/source-link"
  prepare_unmanaged matching-symlink
  assert_conflict matching-symlink
  rm "$fixture/skills/owned/source-link"

  prepare_unmanaged empty-directory
  mkdir "$destination/owner-empty"
  assert_conflict empty-directory

  prepare_unmanaged regular-link
  ln -s SKILL.md "$destination/owner-link"
  assert_conflict regular-link

  prepare_unmanaged special-entry
  mkfifo "$destination/owner-pipe"
  assert_conflict special-entry

  prepare_unmanaged type-change
  rm "$destination/.hidden"
  mkdir "$destination/.hidden"
  assert_conflict type-change

  prepare_unmanaged name-change
  mv "$destination/.hidden" "$destination/rename-intermediate"
  mv "$destination/rename-intermediate" "$destination/.HIDDEN"
  assert_conflict name-change

  prepare_unmanaged newline-name
  printf '%s\n' 'owner' >"$destination/"$'owner\nnote'
  assert_conflict newline-name

  # A failed filesystem comparison must refuse adoption rather than fall back to
  # a partial hash or a directory replacement.
  prepare_unmanaged stat-failure
  mkdir -p "$tmp/stat-shim"
  printf '%s\n' '#!/usr/bin/env bash' 'exit 1' >"$tmp/stat-shim/stat"
  chmod +x "$tmp/stat-shim/stat"
  PATH="$tmp/stat-shim:$PATH" assert_conflict stat-failure

  # Genuine identical trees, including hidden files and empty directories, still
  # become managed in both modes. Later managed upgrades retain their contract.
  prepare_unmanaged identical
  HOME="$test_home" "$fixture/bin/skills-install.sh" "${mode_args[@]}" >"$tmp/$mode-identical.log" 2>&1 ||
    fail "$mode identical tree was refused"
  if [[ "$mode" == copy ]]; then
    jq -e '.managedBy == "jamesernet/llm-context" and .mode == "copy"' "$destination/.llmctx-managed.json" >/dev/null ||
      fail "identical tree was not marked managed"
    grep -Fq "adopted: $destination" "$tmp/$mode-identical.log" || fail "copy adoption was not reported"
    printf '%s\n' 'new managed bytes' >"$destination/old-note"
  else
    [[ -L "$destination" && "$(readlink "$destination")" == "$fixture/skills/owned" ]] || fail "identical tree was not linked"
  fi
  HOME="$test_home" "$fixture/bin/skills-install.sh" >"$tmp/$mode-upgrade.log" 2>&1 || fail "managed upgrade failed"
  [[ -f "$destination/.llmctx-managed.json" && ! -e "$destination/old-note" ]] || fail "managed upgrade was not applied"
  [[ "$(cat "$test_home/.claude/skills/unselected/note")" == 'unselected owner content' &&
  -L "$test_home/.claude/skills/local/owner-link" ]] || fail "successful adoption changed unselected owner entries"
done

# These inherited flags break the installer's catalogue globs before adoption.
# Exercise the library interface directly so matching empty directories reach
# the comparator under each flag, without changing catalogue startup semantics.
cp -R "$fixture/skills/owned" "$tmp/module-owned"
for inherited_flag in failglob noglob; do
  bash -c '
    set -euo pipefail
    source "$1"
    if [[ "$4" == failglob ]]; then shopt -s failglob; else set -f; fi
    llmctx_skill_adoption_matches "$2" "$3"
  ' adoption-flags "$fixture/bin/lib/skills.sh" "$fixture/skills/owned" "$tmp/module-owned" "$inherited_flag" \
    >"$tmp/$inherited_flag.log" 2>&1 || fail "$inherited_flag refused matching empty directories"
done

echo "skill adoption tests passed"
