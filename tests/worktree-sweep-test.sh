#!/usr/bin/env bash
set -euo pipefail

# Cover for `bin/worktree.sh sweep` (#397): remote branches that a merged pull
# request left behind. The sweep reads and prints; it never deletes. For each
# branch that meets every condition it prints the one line the owner's caller
# may run, `git push --force-with-lease=<branch>:<sha> origin :<branch>`.
#
# Every remote here is a bare repository under $tmp, and `gh` is a shim on PATH
# that answers `pr list` from a fixture, so no test reaches GitHub or a real
# remote. HOME, XDG_CONFIG_HOME, TMPDIR and the global Git config are pointed
# into $tmp as well.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
WT="$SRC/bin/worktree.sh"
GATE="$SRC/bin/claude-hooks/irreversible-gate.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-worktree-sweep-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"
export HOME="$tmp/home"
export XDG_CONFIG_HOME="$tmp/xdg"
export TMPDIR="$tmp/tmpdir"
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$TMPDIR"

fail() {
  echo "worktree-sweep test failed: $*" >&2
  exit 1
}

gitc() { # gitc <dir> <args...>
  local dir="$1"
  shift
  git -C "$dir" -c user.email=t@example.com -c user.name=t "$@"
}

# --- fixtures -------------------------------------------------------------------

origin="$tmp/origin.git"
git init -q --bare -b main "$origin"

repo="$tmp/org/demo"
mkdir -p "$repo"
git -C "$repo" init -q -b main
gitc "$repo" commit -q --allow-empty -m "root"
printf '%s\n' '{"schemaVersion":1,"protectedBranches":["main","release"]}' >"$repo/.llmctx.json"
git -C "$repo" add .llmctx.json
gitc "$repo" commit -q -m "policy"
git -C "$repo" remote add origin "$origin"
git -C "$repo" push -q -u origin main

# A branch that exists on the remote only: commit-tree, then push the commit.
remote_branch() { # remote_branch <branch> <msg> -> prints the pushed sha
  local tree sha
  tree="$(git -C "$repo" rev-parse 'main^{tree}')"
  sha="$(gitc "$repo" commit-tree -p main -m "$2" "$tree")"
  git -C "$repo" push -q origin "$sha:refs/heads/$1"
  printf '%s\n' "$sha"
}
move_remote_branch() { # move_remote_branch <branch> -> a new tip, pushed
  local tree sha
  tree="$(git -C "$repo" rev-parse 'main^{tree}')"
  sha="$(gitc "$repo" commit-tree -p "$(git -C "$origin" rev-parse "refs/heads/$1")" -m "later" "$tree")"
  git -C "$repo" push -q origin "$sha:refs/heads/$1"
  printf '%s\n' "$sha"
}

sha_merged="$(remote_branch feature/merged "merged")"
sha_moved_old="$(remote_branch feature/moved "moved")"
move_remote_branch feature/moved >/dev/null
sha_closed="$(remote_branch feature/closed "closed")"
sha_parent="$(remote_branch feature/parent "parent")"
sha_child="$(remote_branch feature/child "child")"
sha_local="$(remote_branch feature/local "local")"
git -C "$repo" branch -q feature/local "$sha_local"
sha_release="$(remote_branch release "release")"
remote_branch feature/no-pr "no pr" >/dev/null
remote_branch feature/open "open" >/dev/null
sha_reopened="$(remote_branch feature/reopened "reopened")"
# An older pull request from this head into release is still open; a newer one
# into main merged at the tip.
sha_backport="$(remote_branch feature/backport "backport")"
# origin's default branch, merged at its tip but not in the protected list.
sha_develop="$(remote_branch develop "develop")"
git -C "$origin" symbolic-ref HEAD refs/heads/develop
# A name that would run a command if the printed line were pasted unquoted.
quoted='feat$(id)'
sha_quoted="$(remote_branch "$quoted" "quoted")"
# Merged at the tip into a stack parent that is no longer on origin: once this
# branch goes, no branch on origin holds the work.
sha_into_gone="$(remote_branch feature/into-gone "into gone")"
# Merged at the tip into a branch that is still on origin, so the work survives.
sha_into_live="$(remote_branch feature/into-live "into live")"
# Pull requests merged at the tip, and a newer one closed unmerged listed between
# them: the newest decides, wherever it sits in the listing.
sha_renewed="$(remote_branch feature/renewed "renewed")"

# The fake gh answers `pr list` from the fixture, or fails when told to.
mkdir -p "$tmp/fakebin"
prs="$tmp/prs.json"
cat >"$tmp/fakebin/gh" <<SHIM
#!/bin/sh
if [ -e "$tmp/gh-fails" ]; then echo "gh: not logged in" >&2; exit 1; fi
case "\$1 \$2" in
  "pr list") cat "$prs" ;;
  *) echo "fake gh: unexpected args: \$*" >&2; exit 99 ;;
esac
SHIM
chmod +x "$tmp/fakebin/gh"

jq -n --arg merged "$sha_merged" --arg old "$sha_moved_old" --arg closed "$sha_closed" \
  --arg parent "$sha_parent" --arg local "$sha_local" --arg release "$sha_release" \
  --arg child "$sha_child" --arg reopened "$sha_reopened" --arg backport "$sha_backport" \
  --arg develop "$sha_develop" --arg quoted "$sha_quoted" --arg qname "$quoted" \
  --arg into_gone "$sha_into_gone" --arg into_live "$sha_into_live" --arg renewed "$sha_renewed" '[
  {headRefName: "feature/merged",   number: 1,  state: "MERGED", headRefOid: $merged,   baseRefName: "main"},
  {headRefName: "feature/moved",    number: 2,  state: "MERGED", headRefOid: $old,      baseRefName: "main"},
  {headRefName: "feature/closed",   number: 3,  state: "CLOSED", headRefOid: $closed,   baseRefName: "main"},
  {headRefName: "feature/parent",   number: 4,  state: "MERGED", headRefOid: $parent,   baseRefName: "main"},
  {headRefName: "feature/child",    number: 5,  state: "OPEN",   headRefOid: $child,    baseRefName: "feature/parent"},
  {headRefName: "feature/local",    number: 6,  state: "MERGED", headRefOid: $local,    baseRefName: "main"},
  {headRefName: "release",          number: 7,  state: "MERGED", headRefOid: $release,  baseRefName: "main"},
  {headRefName: "feature/open",     number: 8,  state: "OPEN",   headRefOid: "ffffffffffffffffffffffffffffffffffffffff", baseRefName: "main"},
  {headRefName: "feature/reopened", number: 9,  state: "MERGED", headRefOid: $reopened, baseRefName: "main"},
  {headRefName: "feature/reopened", number: 10, state: "OPEN",   headRefOid: $reopened, baseRefName: "main"},
  {headRefName: "feature/backport", number: 11, state: "OPEN",   headRefOid: $backport, baseRefName: "release"},
  {headRefName: "feature/backport", number: 12, state: "MERGED", headRefOid: $backport, baseRefName: "main"},
  {headRefName: "develop",          number: 13, state: "MERGED", headRefOid: $develop,  baseRefName: "main"},
  {headRefName: $qname,             number: 14, state: "MERGED", headRefOid: $quoted,   baseRefName: "main"},
  {headRefName: "feature/into-gone", number: 15, state: "MERGED", headRefOid: $into_gone, baseRefName: "feature/gone"},
  {headRefName: "feature/into-live", number: 16, state: "MERGED", headRefOid: $into_live, baseRefName: "feature/no-pr"},
  {headRefName: "feature/renewed",  number: 17, state: "MERGED", headRefOid: $renewed,  baseRefName: "main"},
  {headRefName: "feature/renewed",  number: 19, state: "CLOSED", headRefOid: $renewed,  baseRefName: "main"},
  {headRefName: "feature/renewed",  number: 18, state: "MERGED", headRefOid: $renewed,  baseRefName: "main"}
]' >"$prs"

run_sweep() { # run_sweep [args...] -> stdout and stderr in $out, status in $sweep_rc
  sweep_rc=0
  out="$(cd "$repo" && PATH="$tmp/fakebin:$PATH" "$WT" sweep "$@" 2>&1)" || sweep_rc=$?
}
remote_state() { git -C "$origin" for-each-ref --format='%(objectname) %(refname)' refs/heads; }

before="$(remote_state)"
run_sweep
[[ "$sweep_rc" -eq 0 ]] || fail "sweep exited $sweep_rc: $out"

row() { # row <branch> -> the report row for it
  printf '%s\n' "$out" | grep -E "^(DELETE|KEEP) +$1( |\$)" || true
}
line_for() { # line_for <branch> -> printed delete lines for it
  printf '%s\n' "$out" | grep -F "origin :$1" || true
}

# --- the eligible branch --------------------------------------------------------

[[ "$(row feature/merged)" == DELETE* ]] || fail "feature/merged not DELETE: $(row feature/merged)"
want_line="git push --force-with-lease=feature/merged:$sha_merged origin :feature/merged"
[[ "$(line_for feature/merged)" == "$want_line" ]] ||
  fail "delete line for feature/merged: got '$(line_for feature/merged)', want '$want_line'"
[[ "$(remote_state)" == "$before" ]] || fail "the sweep changed the remote"

# --- every branch gets a row; each kept one shows no line ------------------------

for b in main release feature/merged feature/moved feature/closed feature/parent feature/child \
  feature/local feature/no-pr feature/open feature/reopened feature/backport develop \
  feature/into-gone feature/into-live feature/renewed; do
  [[ -n "$(row "$b")" ]] || fail "no row for $b"
done
[[ "$(printf '%s\n' "$out" | grep -cE '^(DELETE|KEEP) ')" -eq 17 ]] ||
  fail "expected one row for each of the 17 remote branches: $out"

kept() { # kept <branch> <reason-fragment>
  [[ "$(row "$1")" == KEEP* ]] || fail "$1 is not KEEP: $(row "$1")"
  [[ "$(row "$1")" == *"$2"* ]] || fail "$1 row lacks '$2': $(row "$1")"
  [[ -z "$(line_for "$1")" ]] || fail "a delete line was printed for $1: $(line_for "$1")"
}
kept feature/moved "tip moved"
kept feature/closed "closed unmerged"
kept feature/parent "open pull request #5 is based on it"
kept feature/local "delete it first with git branch -d feature/local"
kept release "protected"
kept main "protected"
kept feature/no-pr "no pull request"
kept feature/open "is open"
# Any open pull request from the head keeps it, newer (#10) or older (#11).
kept feature/reopened "pull request #10 is open"
kept feature/backport "pull request #11 is open"
kept develop "default branch"
kept feature/into-gone "merged into feature/gone, which is not on origin"
kept feature/renewed "pull request #19 closed unmerged"
[[ "$(row feature/into-live)" == DELETE* ]] ||
  fail "a branch merged into a base still on origin is not DELETE: $(row feature/into-live)"
quoted_row="$(printf '%s\n' "$out" | grep -F " $quoted " || true)"
[[ "$quoted_row" == KEEP* && "$quoted_row" == *"needs shell quoting"* ]] ||
  fail "a name that needs quoting is not KEEP: $quoted_row"
[[ -z "$(line_for "$quoted")" ]] || fail "a delete line was printed for $quoted"
[[ "$(printf '%s\n' "$out" | grep -c 'origin :')" -eq 2 ]] || fail "expected exactly two delete lines: $out"

# --- the lease is the checked tip ------------------------------------------------

# The printed line, run against this test's own bare remote, deletes the branch;
# the same line after the branch moved is refused and the branch stays.
line="$(line_for feature/merged)"
moved="$(move_remote_branch feature/merged)"
if (cd "$repo" && eval "$line") >/dev/null 2>&1; then
  fail "the leased delete succeeded after the branch moved"
fi
[[ "$(git -C "$origin" rev-parse refs/heads/feature/merged)" == "$moved" ]] ||
  fail "the leased delete removed or moved a branch whose tip changed"
git -C "$repo" push -q --force origin "$sha_merged:refs/heads/feature/merged"
(cd "$repo" && eval "$line") >/dev/null 2>&1 || fail "the leased delete failed on the true tip"
git -C "$origin" rev-parse --verify -q refs/heads/feature/merged >/dev/null &&
  fail "the leased delete left feature/merged on the remote"

# --- the irreversible gate asks on exactly the printed line -----------------------

scratch_root="$tmp/scratch-root"
mkdir -p "$scratch_root"
decision="$(jq -nc --arg c "$line" --arg d "$repo" '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}' |
  TMPDIR="$scratch_root" bash "$GATE" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision // "allow"')"
[[ "$decision" == ask ]] || fail "the gate answered '$decision' on the printed line: $line"

# --- a failed, missing or truncated gh listing deletes nothing --------------------

restore_remote() { git -C "$repo" push -q origin "$sha_merged:refs/heads/feature/merged"; }
restore_remote
touch "$tmp/gh-fails"
run_sweep
[[ "$sweep_rc" -eq 0 ]] || fail "a failed gh listing should still report, exit $sweep_rc: $out"
[[ -z "$(printf '%s\n' "$out" | grep 'origin :' || true)" ]] || fail "gh failed but a delete line was printed: $out"
[[ "$(row feature/merged)" == *"gh pr list failed: gh: not logged in"* ]] || fail "gh failure not named: $(row feature/merged)"
[[ "$(printf '%s\n' "$out" | grep -cE '^KEEP ')" -eq 17 ]] || fail "gh failed but not every branch is KEEP: $out"
rm -f "$tmp/gh-fails"

all_kept() { # all_kept <reason-fragment> <what>
  [[ -z "$(printf '%s\n' "$out" | grep 'origin :' || true)" ]] || fail "$2 but a delete line was printed: $out"
  [[ "$(row feature/merged)" == *"$1"* ]] || fail "$2 not named: $(row feature/merged)"
  [[ "$(printf '%s\n' "$out" | grep -cE '^KEEP ')" -eq 17 ]] || fail "$2 but not every branch is KEEP: $out"
}
cp "$prs" "$tmp/prs-good.json"
# Multiple valid JSON values are not one complete GitHub listing. A populated
# first array must not make the sweep suggest deletions after another value.
printf '[]\n' >>"$prs"
run_sweep
[[ "$sweep_rc" -eq 0 ]] || fail "an unread gh listing should still report, exit $sweep_rc: $out"
all_kept "did not return a JSON array" "gh returned a populated array followed by another array"
for invalid in empty whitespace two-empty-arrays populated-then-object malformed trailing-garbage; do
  case "$invalid" in
    empty) : >"$prs" ;;
    whitespace) printf ' \n\t' >"$prs" ;;
    two-empty-arrays) printf '[]\n[]\n' >"$prs" ;;
    populated-then-object)
      cp "$tmp/prs-good.json" "$prs"
      printf '{}\n' >>"$prs"
      ;;
    malformed) printf '[{' >"$prs" ;;
    trailing-garbage)
      cp "$tmp/prs-good.json" "$prs"
      printf 'garbage\n' >>"$prs"
      ;;
  esac
  run_sweep
  [[ "$sweep_rc" -eq 0 ]] || fail "an unread gh listing should still report ($invalid), exit $sweep_rc: $out"
  all_kept "did not return a JSON array" "gh returned $invalid"
done
printf '{}\n' >"$prs"
run_sweep
all_kept "did not return a JSON array" "gh returned an object"
# A single empty array is a complete listing, with the normal no-PR reason.
printf '[]\n' >"$prs"
run_sweep
[[ "$sweep_rc" -eq 0 ]] || fail "an empty gh array should report, exit $sweep_rc: $out"
all_kept "no pull request has this head" "gh returned one empty array"
cp "$tmp/prs-good.json" "$prs"

# A policy that does not resolve could be hiding a protected branch.
git -C "$repo" config llmctx.profile bogus
run_sweep
all_kept "repository policy did not resolve" "the policy failed"
# The committed list still counts (#484): release is kept as protected.
kept release "protected"
git -C "$repo" config --unset llmctx.profile

cp "$prs" "$tmp/prs-small.json"
jq -n '[range(0; 1000) | {headRefName: "x\(.)", number: (. + 100), state: "OPEN", headRefOid: "0", baseRefName: "main"}]' >"$prs"
run_sweep
[[ -z "$(printf '%s\n' "$out" | grep 'origin :' || true)" ]] || fail "gh truncated but a delete line was printed: $out"
[[ "$(row feature/merged)" == *"may be truncated"* ]] || fail "truncation not named: $(row feature/merged)"
cp "$tmp/prs-small.json" "$prs"

# --- it takes no arguments, and the remote is unchanged ---------------------------

before="$(remote_state)"
run_sweep --apply
[[ "$sweep_rc" -ne 0 ]] || fail "sweep accepted --apply"
[[ "$(remote_state)" == "$before" ]] || fail "a sweep run changed the remote"

echo "worktree-sweep test passed"
