#!/usr/bin/env bash
set -euo pipefail

# Renaming a Claude hook file. The settings merge keeps any local entry naming a
# script this repository does not ship, which is right for a hand-written hook
# and wrong for our own previous name: after a rename the old entry would stay
# registered beside the new one, in every account. bin/claude-hooks/retired.conf
# lists the names that used to be ours. This takes an account as an earlier
# release left it through an install and checks that the old entry goes, the
# shim v0.10.0 left at the old name goes, a file there that is not that shim is
# left for doctor to report, nothing foreign is lost, and --check tells the
# states apart.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
RETIRED="$SRC/bin/claude-hooks/retired.conf"

# Installs into throwaway homes; see tests/build-adapters-test.sh.
export LLMCTX_ALLOW_WORKTREE_INSTALL=1
unset CLAUDE_CONFIG_DIR

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-hook-rename.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "hook-rename test failed: $*" >&2
  exit 1
}

[[ -f "$RETIRED" ]] || fail "missing $RETIRED"
pairs="$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$RETIRED" || true)"
if [[ -z "$pairs" ]]; then
  echo "hook-rename tests: no retired hooks, nothing to prove"
  exit 0
fi

# --- the list itself --------------------------------------------------------
# A retired name still shipped would be installed and dropped in one run; a
# successor that is missing or unregistered would leave the check switched off
# once the old entry goes.
while IFS='|' read -r old new; do
  [[ -n "$old" && -n "$new" ]] || fail "malformed line in retired.conf: $old|$new"
  [[ ! -e "$SRC/bin/claude-hooks/$old" ]] || fail "$old is retired and still shipped"
  [[ -f "$SRC/bin/claude-hooks/$new" ]] || fail "$old was retired in favour of $new, which is not shipped"
  jq -e --arg n "/$new" \
    '[.hooks[][]?.hooks[]?.command | select(endswith($n))] | length == 1' \
    "$SRC/claude/settings.json" >/dev/null ||
    fail "$new is not registered exactly once in claude/settings.json"
done <<<"$pairs"

first_old="${pairs%%|*}"

# --- reading the list --------------------------------------------------------
# A line the reader drops is a rename the installer never hears about, and the
# old registration then stays beside its successor. A final line with no newline
# is one way to lose a line: `read` fills its variables and still reports
# failure. A line with no successor is malformed and must go the other way: it
# is skipped rather than acted on.
# shellcheck source=bin/lib/accounts.sh
source "$SRC/bin/lib/accounts.sh"
printf '# comment\n\none.sh|uno.sh\nno-successor.sh\ntwo.sh|dos.sh' >"$tmp/list.conf"
got="$(llmctx_retired_hooks "$tmp/list.conf")"
[[ "$got" == $'one.sh|uno.sh\ntwo.sh|dos.sh' ]] ||
  fail "the list reader returned $(printf '%q' "$got")"

build() { # <home> [args...]
  local home="$1"
  shift
  HOME="$home" GIT_CONFIG_GLOBAL="$home/.gitconfig" "$SRC/bin/build-adapters.sh" "$@"
}
commands() { # <home> -> every registered hook command that is a plain string
  jq -r '[.hooks[][]?.hooks[]?.command | select(type == "string")][]' "$1/.claude/settings.json"
}
registered() { # <home> <basename> -> how many times it is registered
  commands "$1" | grep -c "/hooks/$2\$" || true
}
hooks_detail() { # <home> -> the detail of doctor's claude-hooks check
  HOME="$1" GIT_CONFIG_GLOBAL="$1/.gitconfig" "$SRC/bin/doctor.sh" --json >"$tmp/doctor.json" 2>/dev/null || true
  jq -r '[.checks[] | select(.id == "claude-hooks") | .detail] | join(" ")' "$tmp/doctor.json"
}
names() { # <detail> <basename> -> whether doctor's detail names the file
  case " $1 " in
    *" $2 "* | *" $2;"*) return 0 ;;
  esac
  return 1
}

# The shim v0.10.0 left at each old name for one release, byte for byte as it
# wrote it. Line 2 is the marker an install recognises it by.
v0100_shim() { # <old> <new>
  cat <<EOF
#!/usr/bin/env bash
# llmctx-retired-hook
# $1 was renamed to $2. This file exists so that a session started before the
# rename, which still holds this path, keeps reaching the check. It is meant to
# last one release, and a later one removes it. Nothing new should name this path.
exec "\$(dirname "\${BASH_SOURCE[0]}")/$2" "\$@"
EOF
}

# An account as an earlier release left it: this repository's settings with
# each successor spelled by its old name, a file at each old name, and four
# things that are nobody's business but the account owner's. v0.10.0 left the
# shim at an old name; a release before the rename left the script itself.
previous_account() { # <home> shim|script
  local home="$1" kind="$2" json old new
  mkdir -p "$home/.claude/hooks"
  : >"$home/.gitconfig"
  # shellcheck disable=SC2016  # a literal $HOME is what a rendered settings file holds
  json="$(sed 's|{{CLAUDE_CONFIG_DIR}}|$HOME/.claude|g' "$SRC/claude/settings.json")"
  while IFS='|' read -r old new; do
    json="$(sed "s|/hooks/$new\"|/hooks/$old\"|" <<<"$json")"
    if [[ "$kind" == shim ]]; then
      v0100_shim "$old" "$new" >"$home/.claude/hooks/$old"
    else
      printf '#!/usr/bin/env bash\necho previous-release\n' >"$home/.claude/hooks/$old"
    fi
    chmod +x "$home/.claude/hooks/$old"
  done <<<"$pairs"
  # shellcheck disable=SC2016
  jq --arg old "\$HOME/.claude/hooks/$first_old" '
    .theme = "dark"
    | .hooks.PreToolUse += [
        {matcher: "Bash", hooks: [{type: "command", command: "$HOME/.claude/hooks/local-guard.sh"}]},
        {matcher: "Write", hooks: [
          {type: "command", command: "$HOME/.claude/hooks/shared-guard.sh"},
          {type: "command", command: $old}]},
        {matcher: "Edit", hooks: [{type: "command", command: ["$HOME/.claude/hooks/array-guard.sh", "--strict"]}]}
      ]' <<<"$json" >"$home/.claude/settings.json"
}

# --- before the install: drift, not somebody else's hook ---------------------
# The shim and the old registration are both ours, so --check names them and
# doctor does not send the reader to delete them by hand.
home="$tmp/upgrade"
previous_account "$home" shim
build "$home" --check >"$tmp/check.out" 2>&1 && fail "--check passed an account holding the v0.10.0 shims"
while IFS='|' read -r old new; do
  grep -q "drift: .*/hooks/$old (retired" "$tmp/check.out" || fail "--check did not name the shim at $old: $(cat "$tmp/check.out")"
done <<<"$pairs"
detail="$(hooks_detail "$home")"
[[ -n "$detail" ]] || fail "doctor reported no claude-hooks check"
while IFS='|' read -r old new; do
  if names "$detail" "$old"; then fail "doctor reported the shim at $old as an unmanaged hook: $detail"; fi
done <<<"$pairs"

# --- the install -------------------------------------------------------------
build "$home" >/dev/null 2>"$tmp/err" || fail "the install failed: $(cat "$tmp/err")"

while IFS='|' read -r old new; do
  [[ "$(registered "$home" "$old")" == 0 ]] || fail "retired $old is still registered after the install"
  [[ "$(registered "$home" "$new")" == 1 ]] || fail "$new is registered $(registered "$home" "$new") times, expected once"
  [[ -x "$home/.claude/hooks/$new" ]] || fail "$new was not installed"
  [[ ! -e "$home/.claude/hooks/$old" ]] || fail "the shim at $old was left in place"
done <<<"$pairs"

commands "$home" | grep '/hooks/local-guard.sh$' >/dev/null || fail "a foreign hook entry was lost"
commands "$home" | grep '/hooks/shared-guard.sh$' >/dev/null ||
  fail "a foreign hook sharing a group with a retired one was lost with it"
jq -e '[.hooks.PreToolUse[].hooks[].command | select(type == "array")] | length == 1' \
  "$home/.claude/settings.json" >/dev/null || fail "a foreign hook with an array command was lost"
jq -e '.theme == "dark"' "$home/.claude/settings.json" >/dev/null || fail "an undeclared local key was lost"

# A rebuild changes nothing more.
before="$(commands "$home")"
build "$home" >/dev/null 2>&1
[[ "$(commands "$home")" == "$before" ]] || fail "a second build changed the registered hooks"

# --- --check, and doctor, after the install ---------------------------------
build "$home" --check >/dev/null 2>&1 || fail "--check reported drift straight after the install"
detail="$(hooks_detail "$home")"
while IFS='|' read -r old new; do
  if names "$detail" "$old"; then fail "doctor named $old after the install: $detail"; fi
done <<<"$pairs"

# An old registration coming back, say with a copied settings file, is drift.
# shellcheck disable=SC2016
jq --arg old "\$HOME/.claude/hooks/$first_old" \
  '.hooks.PreToolUse += [{matcher: "Bash", hooks: [{type: "command", command: $old}]}]' \
  "$home/.claude/settings.json" >"$tmp/settings.json"
cp "$tmp/settings.json" "$home/.claude/settings.json"
build "$home" --check >"$tmp/check.out" 2>&1 && fail "--check passed a settings file that registers a retired hook"
grep -q 'drift: .*settings.json' "$tmp/check.out" || fail "--check did not name the settings file: $(cat "$tmp/check.out")"
build "$home" >/dev/null 2>&1
build "$home" --check >/dev/null 2>&1 || fail "a build did not clear the drift it was pointed at"
[[ "$(registered "$home" "$first_old")" == 0 ]] || fail "a build left the returning registration of $first_old"

# --- a file at an old name that is not the shim ------------------------------
# An account that skipped v0.10.0 holds the old script itself. Nothing proves
# that file is ours, so an install drops its registration and leaves the file,
# --check does not call it drift, and doctor names it for the owner to remove.
older="$tmp/older"
previous_account "$older" script
build "$older" >/dev/null 2>"$tmp/err" || fail "the install over the old scripts failed: $(cat "$tmp/err")"
while IFS='|' read -r old new; do
  [[ "$(registered "$older" "$old")" == 0 ]] || fail "retired $old is still registered over the old script"
  grep -q 'previous-release' "$older/.claude/hooks/$old" || fail "an install removed $old, which was not the shim"
done <<<"$pairs"
build "$older" --check >"$tmp/check.out" 2>&1 || fail "--check called a file a build would leave drift: $(cat "$tmp/check.out")"
detail="$(hooks_detail "$older")"
while IFS='|' read -r old new; do
  names "$detail" "$old" || fail "doctor did not report the old script at $old: $detail"
done <<<"$pairs"

# --- a registration the merge cannot see keeps its shim ---------------------
# The merge only rewrites events this repository ships and reads a command's
# last path segment as its name, so an owner's entry under another event, or
# with an argument, survives it. Pruning the shim under it would leave that entry
# naming a missing file, so the shim stays, the install says why, and once the
# owner removes the entry the next install prunes it.
for shape in event argument shell; do
  odd="$tmp/odd-$shape"
  previous_account "$odd" shim
  case "$shape" in
    event)
      add='.hooks.Stop = [{hooks: [{type: "command", command: $old}]}]'
      remove='del(.hooks.Stop)'
      ;;
    argument)
      add='.hooks.PreToolUse += [{matcher: "Read", hooks: [{type: "command", command: ($old + " --strict")}]}]'
      remove='.hooks.PreToolUse |= map(select(.matcher != "Read"))'
      ;;
    shell) # bash -c '<path>;'
      add='.hooks.PreToolUse += [{matcher: "Grep", hooks: [{type: "command", command: ("bash -c \u0027" + $old + ";\u0027")}]}]'
      remove='.hooks.PreToolUse |= map(select(.matcher != "Grep"))'
      ;;
  esac
  # shellcheck disable=SC2016
  jq --arg old "\$HOME/.claude/hooks/$first_old" "$add" "$odd/.claude/settings.json" >"$tmp/settings.json"
  cp "$tmp/settings.json" "$odd/.claude/settings.json"
  build "$odd" >/dev/null 2>"$tmp/err" || fail "the install with an entry by $shape failed: $(cat "$tmp/err")"
  [[ -f "$odd/.claude/hooks/$first_old" ]] ||
    fail "an install pruned the shim at $first_old while an entry by $shape still named it"
  grep -q "kept: .*/hooks/$first_old" "$tmp/err" || fail "the install did not say why it kept $first_old: $(cat "$tmp/err")"
  # A build cannot clear it, so --check must not call it drift; it says why instead.
  build "$odd" --check >"$tmp/check.out" 2>&1 ||
    fail "--check called the shim a build keeps for an entry by $shape drift: $(cat "$tmp/check.out")"
  grep -q "kept: .*/hooks/$first_old" "$tmp/check.out" ||
    fail "--check did not say why the shim at $first_old stays: $(cat "$tmp/check.out")"
  jq "$remove" "$odd/.claude/settings.json" >"$tmp/settings.json"
  cp "$tmp/settings.json" "$odd/.claude/settings.json"
  build "$odd" >/dev/null 2>&1 || fail "the install after removing the entry by $shape failed"
  [[ ! -e "$odd/.claude/hooks/$first_old" ]] ||
    fail "the shim at $first_old outlived the entry by $shape that kept it"
done

# --- an account that never had the old file gets nothing there --------------
fresh="$tmp/fresh"
mkdir -p "$fresh/.claude"
: >"$fresh/.gitconfig"
build "$fresh" >/dev/null 2>&1 || fail "the fresh-account build failed"
while IFS='|' read -r old new; do
  [[ ! -e "$fresh/.claude/hooks/$old" ]] || fail "a fresh account was given a file at $old"
done <<<"$pairs"

# --- a name the owner declared as theirs is left alone -----------------------
# llmctx.accountHook says "this script is mine". If it happens to carry a name
# this repository retired, neither the file nor its registration is ours to
# touch, even when the file carries the shim's marker.
kept="$tmp/kept"
previous_account "$kept" shim
git config --file "$kept/.gitconfig" --add llmctx.accountHook "$first_old"
build "$kept" >/dev/null 2>&1 || fail "the declared-hook build failed"
[[ -f "$kept/.claude/hooks/$first_old" ]] || fail "a declared hook was removed"
[[ "$(registered "$kept" "$first_old")" -ge 1 ]] || fail "a declared hook's registration was dropped"

echo "hook-rename tests: passed"
