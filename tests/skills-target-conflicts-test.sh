#!/usr/bin/env bash
set -euo pipefail

# llmctx_skill_target_conflicts is the check skills-install.sh refuses through,
# called directly, as a caller that sources bin/lib/skills.sh would call it
# before an install. Every case runs under the Bash on PATH and, where it is a
# different version, under macOS /bin/bash 3.2.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-target-conflicts.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "skill target conflicts test failed: $*" >&2
  exit 1
}

shells=(bash)
if [[ -x /bin/bash ]] &&
  [[ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" != "$(bash -c 'echo ${BASH_VERSINFO[0]}')" ]]; then
  shells+=(/bin/bash)
fi

printf '%s\n' extra owned >"$tmp/all"
printf '%s\n' owned >"$tmp/default"
cp "$tmp/all" "$tmp/all-again"

# Runs the check in a fresh shell with the installer's options, so a caller's
# set -euo pipefail is what the function meets. Stdout, then stderr, then the
# status go to the files named by the first argument.
check() {
  local out="$1"
  shift
  local status=0
  "$shell" -c 'set -euo pipefail; source "$1"; shift; llmctx_skill_target_conflicts "$@"' \
    _ "$SRC/bin/lib/skills.sh" "$@" >"$out.stdout" 2>"$out.stderr" || status=$?
  printf '%s\n' "$status" >"$out.status"
}

# Every path under the case's root, so a check that
# created a target or left a probe behind changes it.
snapshot() {
  find "$1" -print | LC_ALL=C sort
}

for shell in "${shells[@]}"; do
  name="$(basename "$shell")-$("$shell" -c 'echo ${BASH_VERSINFO[0]}')"
  root="$tmp/$name"
  mkdir -p "$root"

  # One physical directory, reached through a symlinked skills directory, with
  # different selections: reported, naming both accounts and both spellings.
  mkdir -p "$root/shared/skills" "$root/alias"
  ln -s "$root/shared/skills" "$root/alias/skills"
  snapshot "$root" >"$tmp/before"
  check "$tmp/symlink" claude/team "$root/shared/skills" "$tmp/all" \
    codex/team "$root/alias/skills" "$tmp/default"
  snapshot "$root" >"$tmp/after"
  [[ "$(cat "$tmp/symlink.status")" == 1 ]] || fail "$name: a shared target with different selections returned $(cat "$tmp/symlink.status")"
  grep -Fxq "error: conflicting skill selections for claude/team ($root/shared/skills) and codex/team ($root/alias/skills) share one skills target" \
    "$tmp/symlink.stderr" || fail "$name: the conflict message changed: $(cat "$tmp/symlink.stderr")"
  [[ ! -s "$tmp/symlink.stdout" ]] || fail "$name: the check printed to stdout"
  cmp -s "$tmp/before" "$tmp/after" || fail "$name: the check changed the filesystem"

  # Every conflicting pair is reported, not only the first. Three accounts on
  # one absent target, two of them alike: the two pairs with the odd one out.
  mkdir -p "$root/three"
  snapshot "$root" >"$tmp/before"
  check "$tmp/three" claude/a "$root/three/skills" "$tmp/all" \
    claude/b "$root/three/skills" "$tmp/all-again" \
    codex/c "$root/three/skills" "$tmp/default"
  snapshot "$root" >"$tmp/after"
  [[ "$(cat "$tmp/three.status")" == 1 ]] || fail "$name: three accounts on one target returned $(cat "$tmp/three.status")"
  [[ "$(grep -c 'share one skills target' "$tmp/three.stderr")" == 2 ]] ||
    fail "$name: expected two conflicting pairs: $(cat "$tmp/three.stderr")"
  grep -Fq 'claude/a' "$tmp/three.stderr" && grep -Fq 'claude/b' "$tmp/three.stderr" ||
    fail "$name: a conflicting pair is missing: $(cat "$tmp/three.stderr")"
  [[ ! -e "$root/three/skills" ]] || fail "$name: the check created an absent target"
  cmp -s "$tmp/before" "$tmp/after" || fail "$name: the three-account check changed the filesystem"

  # One shared directory with identical selections is not a conflict.
  check "$tmp/same" claude/team "$root/shared/skills" "$tmp/all" \
    codex/team "$root/alias/skills" "$tmp/all-again"
  [[ "$(cat "$tmp/same.status")" == 0 && ! -s "$tmp/same.stderr" ]] ||
    fail "$name: identical selections were reported: $(cat "$tmp/same.stderr")"

  # Distinct directories may hold different selections.
  mkdir -p "$root/left" "$root/right"
  check "$tmp/distinct" claude/team "$root/left/skills" "$tmp/all" \
    codex/team "$root/right/skills" "$tmp/default"
  [[ "$(cat "$tmp/distinct.status")" == 0 && ! -s "$tmp/distinct.stderr" ]] ||
    fail "$name: distinct targets were reported: $(cat "$tmp/distinct.stderr")"

  # Two absent spellings under one existing ancestor outside every target are
  # compared with a probe there: different names do not alias, so different
  # selections are fine, and the probe is gone afterwards.
  mkdir -p "$root/p"
  snapshot "$root" >"$tmp/before"
  check "$tmp/probe" claude/team "$root/p/A/skills" "$tmp/all" \
    codex/team "$root/p/B/skills" "$tmp/default"
  snapshot "$root" >"$tmp/after"
  [[ "$(cat "$tmp/probe.status")" == 0 && ! -s "$tmp/probe.stderr" ]] ||
    fail "$name: probed distinct spellings were reported: $(cat "$tmp/probe.stderr")"
  cmp -s "$tmp/before" "$tmp/after" || fail "$name: the probe changed the filesystem or was left behind"

  # One account, or none, has nothing to compare.
  check "$tmp/one" claude/team "$root/left/skills" "$tmp/all"
  [[ "$(cat "$tmp/one.status")" == 0 ]] || fail "$name: one account returned $(cat "$tmp/one.status")"
  check "$tmp/none"
  [[ "$(cat "$tmp/none.status")" == 0 ]] || fail "$name: no accounts returned $(cat "$tmp/none.status")"

  # A target that cannot be resolved is reported even when it is the only one,
  # since the install would refuse it.
  mkdir -p "$root/loop"
  ln -s y "$root/loop/x"
  ln -s x "$root/loop/y"
  check "$tmp/loop" claude/team "$root/loop/x/skills" "$tmp/all"
  [[ "$(cat "$tmp/loop.status")" == 1 ]] || fail "$name: an unresolvable lone target returned $(cat "$tmp/loop.status")"
  grep -Fq 'too many symlinks' "$tmp/loop.stderr" || fail "$name: the unresolvable target gave no reason"

  # Two absent spellings whose only existing ancestor lies inside a selected
  # target cannot be compared without probing inside it: reported, never probed.
  mkdir -p "$root/home/.claude/skills"
  snapshot "$root" >"$tmp/before"
  check "$tmp/unsafe" claude/team "$root/home/.claude/skills/Upper/skills" "$tmp/all" \
    codex/team "$root/home/.claude/skills/Lower/skills" "$tmp/default" \
    claude/default "$root/home/.claude/skills" "$tmp/default"
  snapshot "$root" >"$tmp/after"
  [[ "$(cat "$tmp/unsafe.status")" == 1 ]] || fail "$name: an uncomparable pair returned $(cat "$tmp/unsafe.status")"
  grep -Fxq "error: cannot compare skills targets for claude/team ($root/home/.claude/skills/Upper/skills) and codex/team ($root/home/.claude/skills/Lower/skills)" \
    "$tmp/unsafe.stderr" || fail "$name: the cannot-compare message changed: $(cat "$tmp/unsafe.stderr")"
  grep -Fq 'cannot safely compare' "$tmp/unsafe.stderr" || fail "$name: the unsafe probe gave no reason"
  ! grep -Fq 'share one skills target' "$tmp/unsafe.stderr" || fail "$name: an uncomparable pair was also reported as a conflict"
  cmp -s "$tmp/before" "$tmp/after" || fail "$name: the uncomparable check changed the filesystem"

  # Arguments come in threes.
  check "$tmp/odd" claude/team "$root/left/skills"
  [[ "$(cat "$tmp/odd.status")" == 2 ]] || fail "$name: a short argument list returned $(cat "$tmp/odd.status")"

  [[ -z "$(find "$root" -name '.llmctx-target-probe.*' -print)" ]] || fail "$name: a probe was left behind"
  printf 'skill target conflicts (%s): passed\n' "$name"
done

echo 'skill target conflicts tests passed'
