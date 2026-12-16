#!/usr/bin/env bash
set -euo pipefail

# Cover for `worktree.sh session-name` (#312): a session is named
# <scope>-<unit>-<slug> after the branch it works on, so it can be found and
# messaged by what it holds. The scope is the repository's local
# llmctx.sessionCode, else the repository name with everything but letters and
# digits removed.
#
# Every case runs under `bash` from PATH and, where it exists, under /bin/bash,
# which on macOS is 3.2 and is what a launch helper may call it with.
#
# Isolation: every repository here is created under $tmp.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
WT="$SRC/bin/worktree.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-session-name-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "session-name test failed: $*" >&2
  exit 1
}

shells=(bash)
[[ -x /bin/bash ]] && shells+=(/bin/bash)

# The repository name carries a capital, a dot and a hyphen, which the fallback
# scope drops.
repo="$tmp/org/My-Repo.x"
mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" -c user.email=t@example.com -c user.name=t \
  commit -q --allow-empty -m "root"

# expect <dir> <expected> [<branch>]
expect() {
  local dir="$1" want="$2" sh got
  shift 2
  for sh in "${shells[@]}"; do
    got="$(cd "$dir" && "$sh" "$WT" session-name "$@")" ||
      fail "$sh: session-name $* exited non-zero"
    [[ "$got" == "$want" ]] || fail "$sh: session-name $* gave '$got', wanted '$want'"
  done
}

# Unset code: the repository name, letters and digits only, lowercased.
expect "$repo" myrepox-305-grab-claims-first feature/305-grab-claims-first

# A code in global config is not the repository's and is ignored.
git config --global llmctx.sessionCode glob
expect "$repo" myrepox-305-grab-claims-first feature/305-grab-claims-first

# From a linked worktree the fallback is still the main checkout's name, not
# the worktree directory's.
(cd "$repo" && "$WT" new feature/9-linked >/dev/null 2>&1)
expect "$tmp/org/My-Repo.x-worktrees/feature-9-linked" myrepox-9-linked

# Set code.
git -C "$repo" config llmctx.sessionCode ah
expect "$repo" ah-305-grab-claims-first feature/305-grab-claims-first

# fix/ and an unnumbered branch: the prefix goes, the rest is kept.
expect "$repo" ah-266-wait-for-first-frame fix/266-wait-for-first-frame
expect "$repo" ah-org-profile-pattern feature/org-profile-pattern

# Capitals and other characters become lowercase words.
expect "$repo" ah-312-abc-def feature/312-ABC_def

# Past 32 characters, whole words come off the end: 32 is kept whole, 33 is
# not, and the scope, the unit and one slug word always stay.
expect "$repo" ah-312-abcdefghij-klmnopqrst-uvw feature/312-abcdefghij-klmnopqrst-uvw
expect "$repo" ah-312-abcdefghij-klmnopqrst feature/312-abcdefghij-klmnopqrst-uvwx
expect "$repo" ah-312-a-very-long-branch-name \
  feature/312-a-very-long-branch-name-that-keeps-going
expect "$repo" ah-312-abcdefghijklmnopqrstuvwxyz0123 \
  feature/312-abcdefghijklmnopqrstuvwxyz0123-more

# No argument: the current branch, from inside a linked worktree, which still
# reads the repository's own code.
(cd "$repo" && "$WT" new feature/77-from-inside >/dev/null 2>&1)
expect "$tmp/org/My-Repo.x-worktrees/feature-77-from-inside" ah-77-from-inside

# A detached HEAD has no branch to name the session after: refused, with the
# reason, and nothing on stdout.
git -C "$repo" checkout -q --detach
for sh in "${shells[@]}"; do
  status=0
  out="$(cd "$repo" && "$sh" "$WT" session-name 2>"$tmp/err")" || status=$?
  [[ "$status" -ne 0 ]] || fail "$sh: a detached HEAD was named '$out'"
  [[ -z "$out" ]] || fail "$sh: a refused name still printed '$out'"
  grep -q 'detached' "$tmp/err" || fail "$sh: the refusal gave no reason: $(cat "$tmp/err")"
done

# A branch with nothing to name, or a code with nothing in it, is refused
# rather than printing "ah-" or "-305-…", and the reason says which.
# refused <reason-pattern> <args...>
refused() {
  local want="$1" sh status out
  shift
  for sh in "${shells[@]}"; do
    status=0
    out="$(cd "$repo" && "$sh" "$WT" session-name "$@" 2>"$tmp/err")" || status=$?
    [[ "$status" -ne 0 && -z "$out" ]] || fail "$sh: session-name $* was named '$out'"
    grep -q "$want" "$tmp/err" || fail "$sh: session-name $* gave the wrong reason: $(cat "$tmp/err")"
  done
}
refused 'leaves nothing' feature/---
git -C "$repo" config llmctx.sessionCode -- --
refused 'leaves no scope' feature/305-x

echo "session-name tests: passed"
