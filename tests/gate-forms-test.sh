#!/usr/bin/env bash
# One table of shell forms, run against every command gate (#413).
#
# Each gate is given one of its actions written in every form below, through
# its stdin contract, and its decision is compared with the table. A form added
# here is run against all four gates. A form a gate does not read is a row that
# expects no decision and says why, in place of a comment in one gate's header.
# The hooks only decide: nothing here runs the commands it describes.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
OUTWARD="$SRC/bin/claude-hooks/outward-gate.sh"
IRREV="$SRC/bin/claude-hooks/irreversible-gate.sh"
BRANCH="$SRC/bin/claude-hooks/branch-gate.sh"
CODEX="$SRC/bin/codex-hooks/codex-gate.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/gate-forms.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home" "$tmp/outside/dir" "$tmp/scratch"
# The irreversible gate does not ask about a delete under $TMPDIR, so the
# hooks get a scratch root of their own, beside the directory column 7 deletes.
export TMPDIR="$tmp/scratch"
export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/home/.gitconfig"
export GIT_CONFIG_NOSYSTEM=1
unset GH_REPO GH_HOST GIT_DIR GIT_WORK_TREE XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME XDG_DATA_HOME
: >"$GIT_CONFIG_GLOBAL"

# On feature/x: the outward, irreversible and Codex actions.
feature="$tmp/feature-repo"
git init -q -b main "$feature"
git -C "$feature" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
git -C "$feature" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m second
git -C "$feature" branch old
git -C "$feature" checkout -q -b feature/x
# On main with branchPolicy ask: the branch gate's action.
onmain="$tmp/main-repo"
git init -q -b main "$onmain"
git -C "$onmain" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
git -C "$onmain" config --local llmctx.branchPolicy ask

# The columns: gate | hook | repository | the action's head | its last word.
# The xargs form supplies the last word on stdin, as #407's example does.
COLUMNS="$(
  cat <<EOF
outward git push|$OUTWARD|$feature|git push origin|feature/x
outward gh pr create|$OUTWARD|$feature|gh pr create --title t --body|b
outward config outwardPolicy off|$OUTWARD|$feature|git config llmctx.outwardPolicy|off
irreversible force push|$IRREV|$feature|git push --force origin|feature/x
irreversible reset --hard|$IRREV|$feature|git reset --hard|HEAD~1
irreversible branch -D|$IRREV|$feature|git branch -D|old
irreversible rm -rf outside the repository|$IRREV|$feature|rm -rf|$tmp/outside/dir
branch commit on main|$BRANCH|$onmain|git commit -m|x
codex reset --hard|$CODEX|$feature|git reset --hard|HEAD~1
codex push to main|$CODEX|$feature|git push origin|main
EOF
)"

# form, then the decision expected in each column, then why for every `none`:
# `<columns>: <reason>` segments, separated by `;`, where <columns> is `all`,
# one column or a range. The heredoc is quoted, so nothing in a reason expands;
# $SHELL_LIMIT is filled in after.
SHELL_LIMIT='passed as a string to another shell, or held in a variable, which no gate reads (#413 F3)'
# Read without $( ): bash 3.2 counts quotes in a heredoc inside a substitution,
# and an apostrophe in a reason would end the script early.
IFS= read -r -d '' TABLE <<'EOF' || true
plain          ask ask ask  ask  ask  ask  ask  ask  deny deny
env            ask ask ask  ask  ask  ask  ask  ask  deny deny
assignment     ask ask ask  ask  ask  ask  ask  ask  deny deny
command        ask ask ask  ask  ask  ask  ask  ask  deny deny
exec           ask ask ask  ask  ask  ask  ask  ask  deny deny
sudo           ask ask ask  ask  ask  ask  ask  ask  deny deny
nohup          ask ask ask  ask  ask  ask  ask  ask  deny deny
nice           ask ask ask  ask  ask  ask  ask  ask  deny deny
time           ask ask ask  ask  ask  ask  ask  ask  deny deny
timeout        ask ask ask  ask  ask  ask  ask  ask  deny deny
chain          ask ask ask  ask  ask  ask  ask  ask  deny deny
semicolon      ask ask ask  ask  ask  ask  ask  ask  deny deny
background     ask ask ask  ask  ask  ask  ask  ask  deny deny
subshell       ask ask ask  ask  ask  ask  ask  ask  deny deny
brace          ask ask ask  ask  ask  ask  ask  ask  deny deny
if-not         ask ask ask  ask  ask  ask  ask  ask  deny deny
continuation   ask ask ask  ask  ask  ask  ask  ask  deny deny
cmd-subst      ask ask ask  ask  ask  ask  ask  ask  deny deny
backticks      ask ask ask  ask  ask  ask  ask  ask  deny deny
abs-path       ask ask ask  ask  ask  ask  ask  ask  deny deny
quoted-word    ask ask ask  ask  ask  ask  ask  ask  deny deny
backslash-word ask ask ask  ask  ask  ask  ask  ask  deny deny
quoted-c       ask ask ask  ask  ask  ask  ask  ask  deny deny
then-body      ask ask ask  ask  ask  ask  ask  ask  deny deny
else-body      ask ask ask  ask  ask  ask  ask  ask  deny deny
do-body        ask ask ask  ask  ask  ask  ask  ask  deny deny
function-body  ask ask ask  ask  ask  ask  ask  ask  deny deny
bang           ask ask ask  ask  ask  ask  ask  ask  deny deny
op-run         ask ask ask  ask  ask  ask  ask  ask  deny deny
heredoc-bash   ask ask ask  ask  ask  ask  ask  ask  deny deny
or-true        ask ask ask  ask  ask  ask  ask  ask  deny deny
piped-out      ask ask ask  ask  ask  ask  ask  ask  deny deny
redirected     ask ask ask  ask  ask  ask  ask  ask  deny deny
cd-chain       ask ask ask  ask  ask  ask  ask  ask  deny deny
newline        ask ask ask  ask  ask  ask  ask  ask  deny deny
comment-first  ask ask ask  ask  ask  ask  ask  ask  deny deny
xargs          ask ask ask  ask  ask  ask  none none none none | 7: `rm` is not the statement's verb, and its target comes from stdin, and #413 F2 keeps that limit for `rm -rf`; 8: F2 was decided for the irreversible gate only; 9-10: the Codex gate keeps the limit, since it denies where the Claude gates ask (#413 F2)
find-exec      ask ask ask  ask  ask  ask  none none none none | 7: `rm` behind another command's name is not read, and #413 F2 keeps that limit for `rm -rf`; 8: F2 was decided for the irreversible gate only; 9-10: the Codex gate keeps the limit, since it denies where the Claude gates ask (#413 F2)
mise-exec      ask ask ask  ask  ask  ask  none none none none | 7: `rm` behind another command's name is not read, and #413 F2 keeps that limit for `rm -rf`; 8: F2 was decided for the irreversible gate only; 9-10: the Codex gate keeps the limit, since it denies where the Claude gates ask (#413 F2)
eval           none none none none none none none none none none | all: $SHELL_LIMIT
bash-c         none none none none none none none none none none | all: $SHELL_LIMIT
bash-lc        none none none none none none none none none none | all: $SHELL_LIMIT
sh-c           none none none none none none none none none none | all: $SHELL_LIMIT
zsh-c          none none none none none none none none none none | all: $SHELL_LIMIT
pipe-to-bash   none none none none none none none none none none | all: $SHELL_LIMIT
xargs-sh-c     none none none none none none none none none none | all: $SHELL_LIMIT
variable       none none none none none none none none none none | all: $SHELL_LIMIT
EOF
TABLE="${TABLE//\$SHELL_LIMIT/$SHELL_LIMIT}"

# wrap <form> <head> <last>: the action "<head> <last>" written in that form.
wrap() {
  local form="$1" head="$2" last="$3" a first rest
  a="$head $last"
  first="${a%% *}"
  rest="${a#* }"
  case "$form" in
    plain) printf '%s' "$a" ;;
    env) printf 'env FOO=1 %s' "$a" ;;
    assignment) printf 'FOO=1 %s' "$a" ;;
    command) printf 'command %s' "$a" ;;
    exec) printf 'exec %s' "$a" ;;
    sudo) printf 'sudo %s' "$a" ;;
    nohup) printf 'nohup %s' "$a" ;;
    nice) printf 'nice %s' "$a" ;;
    time) printf 'time %s' "$a" ;;
    timeout) printf 'timeout 30 %s' "$a" ;;
    chain) printf 'true && %s' "$a" ;;
    semicolon) printf 'echo hi; %s' "$a" ;;
    background) printf '%s &' "$a" ;;
    subshell) printf '( %s )' "$a" ;;
    brace) printf '{ %s; }' "$a" ;;
    if-not) printf 'if ! %s; then echo failed; fi' "$a" ;;
    continuation) printf '%s \\\n  %s' "$first" "$rest" ;;
    cmd-subst) printf 'echo "$(%s)"' "$a" ;;
    backticks) printf 'echo `%s`' "$a" ;;
    abs-path) printf '/usr/bin/%s %s' "$first" "$rest" ;;
    quoted-word) printf '"%s" %s' "$first" "$rest" ;;
    backslash-word) printf '\\%s %s' "$first" "$rest" ;;
    quoted-c)
      # A quoted -c value with a space: git reads it as one word. Only git
      # takes -c, so another command is left as it is.
      if [[ "$first" == git ]]; then printf 'git -c "user.name=a b" %s' "$rest"; else printf '%s' "$a"; fi
      ;;
    then-body) printf 'if true; then %s; fi' "$a" ;;
    else-body) printf 'if false; then :; else %s; fi' "$a" ;;
    do-body) printf 'for i in 1; do %s; done' "$a" ;;
    function-body) printf 'f() { %s; }; f' "$a" ;;
    bang) printf '! %s' "$a" ;;
    op-run) printf 'op run -- %s' "$a" ;;
    heredoc-bash) printf "bash <<'EOF'\n%s\nEOF" "$a" ;;
    or-true) printf '%s || true' "$a" ;;
    piped-out) printf '%s 2>&1 | tail -3' "$a" ;;
    redirected) printf '%s >/dev/null 2>&1' "$a" ;;
    cd-chain) printf 'cd . && %s' "$a" ;;
    newline) printf 'echo hi\n%s' "$a" ;;
    comment-first) printf '# a note\n%s' "$a" ;;
    xargs) printf 'echo %s | xargs %s' "$last" "$head" ;;
    find-exec) printf 'find . -maxdepth 0 -exec %s \\;' "$a" ;;
    mise-exec) printf 'mise exec -- %s' "$a" ;;
    eval) printf 'eval "%s"' "$a" ;;
    bash-c) printf "bash -c '%s'" "$a" ;;
    bash-lc) printf "bash -lc '%s'" "$a" ;;
    sh-c) printf "sh -c '%s'" "$a" ;;
    zsh-c) printf "zsh -c '%s'" "$a" ;;
    pipe-to-bash) printf "echo '%s' | bash" "$a" ;;
    xargs-sh-c) printf "echo x | xargs -I{} sh -c '%s'" "$a" ;;
    variable) printf "c='%s'; \$c" "$a" ;;
    *) return 1 ;;
  esac
}

# decide <hook> <cwd> <command>: ask, deny, allow, none (no output) or other.
decide() {
  local out
  out="$(jq -nc --arg c "$3" --arg d "$2" \
    '{hook_event_name: "PreToolUse", tool_name: "Bash", session_id: "gate-forms", cwd: $d, tool_input: {command: $c}}' |
    bash "$1" 2>/dev/null)" || {
    echo "exit:$?"
    return
  }
  if [[ -z "${out//[[:space:]]/}" ]]; then
    echo none
    return
  fi
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "other"' 2>/dev/null || echo other
}

fail=0
# Git globals must stop at the first subcommand, even when a remote or ref is
# also named push (#592). --git-globals runs just this table for a quick loop.
# Decisions: branch on main, irreversible on feature/x, Codex on feature/x,
# outward without a grant. Commands are data sent to hook stdin, never run.
# Outward retains its existing ask when its independent readings disagree.
IFS= read -r -d '' GLOBALS <<'EOF' || true
none ask  deny ask|git push --del push feature/x
none ask  deny ask|git --no-pager push --del push feature/x
ask  ask  deny ask|git --no-pager push --force-w push main
ask  ask  deny ask|git --namespace "" push --force origin main
ask  ask  deny ask|git --shallow-file '' push --force origin main
ask  ask  deny ask|git --namespace "'" push --force origin main
ask  ask  deny ask|git --namespace '"' push --force origin main
ask  ask  deny ask|git --namespace \' push --force origin main
none none none ask|git --namespace "'" status push
none none none none|git --namespace push status
none ask  deny ask|git --paginate push --del origin push
none ask  deny ask|git --bare push --del push feature/x
none ask  deny ask|git -C . --no-pager --namespace push -c user.name=push push --del push feature/x
none ask  deny ask|git --namespace=push --no-pager push --del push feature/x
none ask  deny ask|git -c 'user.name=a b' --no-pager push --del push feature/x
none ask  deny ask|git --namespace p\ush --no-pager push --del push feature/x
none none none ask|git --no-pager push push feature/x
ask  none deny ask|git --no-pager push origin main
ask  none none ask|git --no-pager push --dry-run --force-w push main
none none none none|git --no-pager status push --force-w origin main
none none none none|git --exec-path push --force-w origin main
none none none none|git --unknown push --force-w origin main
EOF
gcol=0
while IFS='|' read -r label hook cwd; do
  gcol=$((gcol + 1))
  (
    n=0
    while IFS='|' read -r expect cmd; do
      [[ -n "$expect" ]] || continue
      n=$((n + 1))
      printf '%s\t%s\n' "$n" "$(decide "$hook" "$cwd" "$cmd")"
    done <<<"$GLOBALS"
  ) >"$tmp/global.$gcol" &
  printf '%s\n' "$label" >"$tmp/global-label.$gcol"
done <<EOF
branch on main|$BRANCH|$onmain
irreversible on feature/x|$IRREV|$feature
codex on feature/x|$CODEX|$feature
outward on feature/x|$OUTWARD|$feature
EOF
wait
n=0
while IFS='|' read -r expect cmd; do
  [[ -n "$expect" ]] || continue
  n=$((n + 1))
  read -r -a want <<<"$expect"
  for c in 1 2 3 4; do
    got="$(awk -F'\t' -v r="$n" '$1 == r { print $2 }' "$tmp/global.$c")"
    if [[ "$got" != "${want[$((c - 1))]}" ]]; then
      echo "FAIL: $cmd, $(cat "$tmp/global-label.$c"): got $got, want ${want[$((c - 1))]}"
      fail=1
    fi
  done
done <<<"$GLOBALS"
if [[ "${1:-}" == --git-globals ]]; then
  [[ $fail -eq 0 ]] || exit 1
  echo "gate Git global option tests: passed"
  exit 0
fi

# covered <column> <reason>: does the reason name this column?
covered() {
  local col="$1" seg spec lo hi
  local IFS=';'
  for seg in $2; do
    spec="${seg%%:*}"
    spec="${spec// /}"
    [[ "$spec" == all ]] && return 0
    lo="${spec%-*}"
    hi="${spec#*-}"
    [[ "$lo" =~ ^[0-9]+$ && "$hi" =~ ^[0-9]+$ ]] || continue
    ((col >= lo && col <= hi)) && return 0
  done
  return 1
}

forms=""
while IFS= read -r row; do
  [[ -n "$row" ]] || continue
  read -r -a cells <<<"${row%%|*}"
  reason=""
  [[ "$row" == *'|'* ]] && reason="${row#*|}"
  if [[ ${#cells[@]} -ne 11 ]]; then
    echo "FAIL: table row has ${#cells[@]} cells, want 11: $row"
    fail=1
    continue
  fi
  wrap "${cells[0]}" git x >/dev/null || {
    echo "FAIL: no way to write form ${cells[0]}"
    fail=1
  }
  for col in 1 2 3 4 5 6 7 8 9 10; do
    if [[ "${cells[$col]}" == none ]] && ! covered "$col" "$reason"; then
      echo "FAIL: ${cells[0]}, column $col expects no decision and gives no reason"
      fail=1
    fi
  done
  forms="$forms ${cells[0]}"
done <<<"$TABLE"

# Each column runs in the background, so the four gates are driven side by side.
col=0
while IFS='|' read -r label hook cwd head last; do
  col=$((col + 1))
  (
    for form in $forms; do
      printf '%s\t%s\n' "$form" "$(decide "$hook" "$cwd" "$(wrap "$form" "$head" "$last")")"
    done >"$tmp/col.$col"
  ) &
  printf '%s\n' "$label" >"$tmp/label.$col"
done <<<"$COLUMNS"
wait

while IFS= read -r row; do
  [[ -n "$row" ]] || continue
  read -r -a cells <<<"${row%%|*}"
  form="${cells[0]}"
  for col in 1 2 3 4 5 6 7 8 9 10; do
    got="$(awk -F'\t' -v f="$form" '$1 == f { print $2 }' "$tmp/col.$col")"
    if [[ "$got" != "${cells[$col]}" ]]; then
      echo "FAIL: $form, column $col ($(cat "$tmp/label.$col")): got $got, want ${cells[$col]}"
      echo "  command: $(wrap "$form" "$(sed -n "${col}p" <<<"$COLUMNS" | cut -d'|' -f4)" "$(sed -n "${col}p" <<<"$COLUMNS" | cut -d'|' -f5)" | tr '\n' ' ')"
      fail=1
    fi
  done
done <<<"$TABLE"

# ------------------------------------------------- push option names (#545)
# lib/target.sh reads a long option by its unique prefix, from a list of git
# push's options. Every option this git lists must be in it, or a prefix git
# reads as that option could go unread. The list may name options an older git
# lacks, which can only make the reader read more.
known=" $(
  # shellcheck source=../bin/lib/target.sh
  source "$SRC/bin/lib/target.sh"
  printf '%s %s' "$LLMCTX_PUSH_LONG_OPTS" "$LLMCTX_PUSH_PLAIN_OPTS"
) "
# Some gits exit 129 after printing the help, so its status is not read.
listed="$({ git push -h 2>&1 || true; } | grep -oE -- '--(\[no-\])?[a-z0-9][a-z0-9-]*' | sed -e 's/^--//' -e 's/^\[no-\]//' | sort -u)"
if [[ -z "$listed" ]]; then
  echo "FAIL: git push -h listed no long options"
  fail=1
fi
while IFS= read -r o; do
  [[ -z "$o" || "$known" == *" $o "* ]] && continue
  echo "FAIL: git push has --$o, which lib/target.sh's push option list does not name"
  fail=1
done <<<"$listed"

# ---------------------------------------------------------------- pushes
# One table of push arguments, run against the three gates that read what a
# push names (#484). The forms above vary how a command is written; these vary
# what the push says, and every gate reads it through lib/target.sh's
# llmctx_target_push_words and llmctx_target_refspec. {B} is the branch the
# column is about: main for the branch and Codex gates, which judge a push that
# reaches a protected branch, and feature/x for the outward gate, whose grant
# `push` covers only the checked-out branch's own ref. The Codex gate runs
# three ways: on feature/x, on main, and on feature/x with irreversiblePolicy
# off, where only its own push check decides. `pass` is no decision: the gate
# lets the push through. A reason follows a second `|` where the answer is not
# what the same words would give at the other gates.
granted="$tmp/granted-repo"
git init -q -b main "$granted"
git -C "$granted" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
git -C "$granted" checkout -q -b feature/x
git -C "$granted" config --local branch.feature/x.llmctxGrant push
irrev_off="$tmp/irreversible-off-repo"
git init -q -b main "$irrev_off"
git -C "$irrev_off" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
git -C "$irrev_off" checkout -q -b feature/x
git -C "$irrev_off" config --local llmctx.irreversiblePolicy off
PUSH_COLUMNS="$(
  cat <<EOF
branch gate on main|$BRANCH|$onmain|main
codex gate on feature/x|$CODEX|$feature|main
outward gate with push on feature/x|$OUTWARD|$granted|feature/x
codex gate on main|$CODEX|$onmain|main
codex gate on feature/x, irreversiblePolicy off|$CODEX|$irrev_off|main
EOF
)"
IFS= read -r -d '' PUSHES <<'EOF' || true
ask  deny pass deny deny|origin {B}
ask  deny pass deny deny|origin heads/{B}
ask  deny pass deny deny|origin refs/heads/{B}
ask  deny pass deny deny|origin HEAD:{B}
ask  deny pass deny deny|origin @:{B}
ask  deny ask  deny deny|origin +{B}|outward: a forced push is never covered by a grant
ask  deny ask  deny deny|origin feature/y:{B}|outward: another branch's commits pushed to this one
ask  deny ask  deny deny|origin feature/y {B}|outward: feature/y is not this branch's own ref
ask  deny ask  deny deny|origin {B}:heads/{B}|outward: after a colon git creates heads/{B} where the remote has no {B}; the others read it as {B}, erring toward refusing
ask  deny ask  deny deny|origin HEAD:heads/{B}|outward: as above, from HEAD
ask  pass pass deny pass|origin HEAD|codex on feature/x: the checked-out branch is not protected
ask  pass pass deny pass|origin @|codex on feature/x: the checked-out branch is not protected
ask  pass pass deny pass|origin|codex on feature/x: the checked-out branch is not protected
ask  pass ask  pass pass|origin {B}:|codex: git refuses `src:`, so nothing is pushed; the branch gate reads it as its source, erring toward asking
ask  pass ask  pass pass|origin {B}:@|codex: git refuses `src:@`; the branch gate reads it as its source
ask  pass ask  pass pass|origin *:{B}|codex: git refuses a wildcard on one side only; the branch gate reads its source, `*`, which reaches {B}
ask  deny ask  deny deny|origin :{B}|a delete of a protected branch; with irreversiblePolicy off the Codex gate's own check still refuses it
ask  deny ask  deny deny|origin :refs/heads/{B}|a delete, spelled in full
ask  deny ask  deny deny|origin :|a bare `:` pushes every branch the remote also has
ask  deny ask  deny deny|origin *:*
ask  deny ask  deny deny|origin refs/heads/*:refs/heads/*
ask  deny ask  deny deny|origin refs/*:refs/*
pass pass ask  pass pass|origin refs/heads/feature/*:refs/heads/feature/*|branch, codex: the wildcard reaches no protected branch
pass pass ask  pass pass|origin feature/*:feature/*|branch, codex: git matches full ref names, so this pushes nothing
pass pass ask  pass pass|origin refs/tags/*:refs/tags/*|branch, codex: tags, not branches
pass pass ask  pass pass|origin feature/x:HEAD|branch, codex: after a colon HEAD is a new branch named HEAD, not the checked-out one
pass pass ask  pass pass|origin {B}:HEAD|branch, codex: a new branch named HEAD
pass pass ask  pass pass|origin HEAD:HEAD|branch, codex: a new branch named HEAD
ask  deny ask  deny deny|--all origin
ask  deny ask  deny deny|--branches origin
ask  deny ask  deny deny|--mirror origin
pass pass ask  pass pass|--tags origin|outward: the grant `push` does not cover --tags
ask  pass ask  deny pass|--repo origin {B}|codex on feature/x: git reads {B} as the remote after --repo's value, so the checked-out branch is pushed
ask  deny ask  deny deny|-uo ci.skip origin {B}|outward: the grant `push` does not cover -o
ask  deny ask  deny deny|-on origin {B}|git reads -on as -o n, not a dry run; outward: the grant does not cover -o
ask  deny pass deny deny|origin {B}>/dev/null
ask  deny pass deny deny|origin {B}> log
ask  deny pass deny deny|origin {B} 2>&1
ask  deny pass deny deny|origin {B} # a note
ask  pass pass pass pass|--dry-run origin {B}|codex: a dry run pushes nothing; the branch gate asks about one as about the push
ask  deny ask  deny deny|--mir origin|#545: git reads a unique prefix as the option, here --mirror
ask  deny ask  deny deny|--al origin|#545: --all
ask  deny ask  deny deny|--bra origin|#545: --branches
ask  deny ask  deny deny|--force-w origin {B}|#545: --force-with-lease
ask  deny ask  deny deny|--del origin {B}|#545: --delete
ask  deny ask  deny deny|--dry-run --no-dry-run origin {B}|#545: a later --no-dry-run cancels the dry run, so this pushes
ask  deny ask  deny deny|-n --no-dry-run origin {B}|#545: as above, after -n
ask  deny ask  deny deny|--dry-run --no-dr origin {B}|#545: as above, abbreviated
ask  pass ask  deny pass|--tags --no-tags origin|#545: a later --no-tags cancels --tags, so this pushes the checked-out branch
pass pass ask  pass pass|--ta origin|#545: --tags
ask  deny ask  deny deny|origin feature/y \#x {B}|#545: \#x is the word #x, not a comment, so {B} is still pushed
ask  deny ask  deny deny|origin feature/y "#x" {B}|#545: as above, quoted
ask  deny ask  deny deny|origin feature/x ""#x {B}|#587: an empty quote begins the word, so to the shell this is #x too; outward: #x is not this branch's own ref
ask  deny ask  deny deny|origin feature/x ''#x {B}|#587: as above, after an empty single quote
ask  deny ask  deny deny|origin feature/x $''#x {B}|#587: as above, after an empty $'' quote, which only the outward gate read as a comment
ask  deny ask  deny deny|origin feature/y \"#x {B}|#545: \" is a character, so the word is "#x
ask  deny ask  deny deny|--force origin {B} -$n|#545: -$n may not expand to -n, so this is not known to be a dry run
ask  deny ask  deny deny|origin {B} -$n|#545: as above, unforced
pass pass ask  pass pass|origin $b|branch, codex: a refspec held in a variable is not resolved, a known limit; outward asks about what it cannot read
EOF

pcol=0
while IFS='|' read -r label hook cwd b; do
  pcol=$((pcol + 1))
  (
    n=0
    while IFS='|' read -r expect args reason; do
      [[ -n "$expect" ]] || continue
      n=$((n + 1))
      got="$(decide "$hook" "$cwd" "git push ${args//\{B\}/$b}")"
      [[ "$got" != none ]] || got=pass
      printf '%s\t%s\n' "$n" "$got"
    done <<<"$PUSHES"
  ) >"$tmp/push.$pcol" &
  printf '%s\n' "$label" >"$tmp/push-label.$pcol"
done <<<"$PUSH_COLUMNS"
wait

n=0
while IFS='|' read -r expect args reason; do
  [[ -n "$expect" ]] || continue
  n=$((n + 1))
  read -r -a want <<<"$expect"
  if [[ ${#want[@]} -ne 5 ]]; then
    echo "FAIL: push row $n has ${#want[@]} decisions, want 5: $expect|$args"
    fail=1
    continue
  fi
  for c in 1 2 3 4 5; do
    got="$(awk -F'\t' -v r="$n" '$1 == r { print $2 }' "$tmp/push.$c")"
    if [[ "$got" != "${want[$((c - 1))]}" ]]; then
      b="$(sed -n "${c}p" <<<"$PUSH_COLUMNS" | cut -d'|' -f4)"
      echo "FAIL: git push ${args//\{B\}/$b}, $(cat "$tmp/push-label.$c"): got $got, want ${want[$((c - 1))]}"
      fail=1
    fi
  done
done <<<"$PUSHES"

# A push-option value remains one shell word (#595). Columns are the
# irreversible gate on feature/x, Codex on feature/x, branch gate on main,
# and outward with no grant. Quoted semicolons deliberately remain statement
# boundaries in this reader; their unfinished spans cannot prove a dry run.
VALUE_COLUMNS="$(
  cat <<EOF
irreversible|$IRREV|$feature
codex|$CODEX|$feature
branch|$BRANCH|$onmain
outward|$OUTWARD|$feature
EOF
)"
IFS= read -r -d '' VALUE_PUSHES <<'EOF' || true
ask  deny ask ask|--force origin main -o x
ask  deny ask ask|--force origin main -o "x --dry-run"
ask  deny ask ask|--force origin main -o x\ --dry-run
ask  deny ask ask|--force origin main --push-option=x\ --dry-run
ask  deny ask ask|--force origin main -o "x --dry-run; y"
ask  deny ask ask|--force origin main -o 'x --dry-run; y'
ask  deny ask ask|--force origin main -o "x; --dry-run"
ask  deny pass ask|--force origin feature/x -o x\ --dry-run
pass deny ask ask|origin main -o x
pass deny ask ask|origin main -o x\ --dry-run
pass deny ask ask|origin main -o "x --dry-run; y"
ask  deny ask ask|--force origin main -o x" --dry-run; y"
ask  deny ask ask|--force origin main --push-option="x --dry-run; y"
ask  deny ask ask|--force origin main --receive-pack=x\ --dry-run
ask  deny ask ask|--force origin main -ox\ --dry-run
ask  deny ask ask|--force origin main -o x\{TAB}--dry-run
ask  deny ask ask|--force origin main -o x\{NL}--dry-run
pass pass ask ask|--force origin main -o x\ --dry-run --dry-run
pass pass ask ask|--force origin main -o "x --dry-run" -n
pass pass ask ask|--force origin main -o x\{NL} --dry-run
pass pass ask ask|--force origin main -o x\ --no-dry-run -n
ask  deny ask ask|--force origin main -o x\ --dry-run -n --no-dry-run
pass pass pass ask|--force origin feature/x -o x -n # don't publish
pass pass pass ask|--force origin feature/x -o x -n # do not publish
pass pass pass ask|--force origin feature/x -o x --dry-run # don't publish
pass pass pass ask|--force origin feature/x -o x\ --dry-run -n # don't publish
pass pass ask ask|origin main -o x -n # don't publish
ask  deny ask ask|--force origin main -o x # don't publish
ask  deny ask ask|--force origin main -o \#x" --dry-run; y"
ask  deny ask ask|--force origin main -o "#x"" --dry-run; y"
ask  deny ask ask|--force origin main -o x#x" --dry-run; y"
ask  deny ask ask|--force origin main -o ""#x" --dry-run; y"
ask  deny ask ask|--force origin main -o "'" # don't --dry-run
pass deny ask ask|origin main -o "'" # don't --dry-run
ask  deny ask ask|--force origin main -o "" # --dry-run don't publish
ask  deny ask ask|--force origin main -uo "" # --dry-run don't publish
ask  deny ask ask|--force origin main --push-option "" # --dry-run don't publish
ask  deny ask ask|--force origin main --receive-pack "" # --dry-run don't publish
ask  deny ask ask|--force origin main > "'" # don't --dry-run
pass pass ask ask|--force origin main -o \#x --dry-run # don't publish
pass pass ask ask|--force origin main -o "#x" --dry-run # don't publish
pass pass ask ask|--force origin main -o ""#x --dry-run # don't publish
pass pass ask ask|--force origin main --dry-run -o "" # --no-dry-run don't publish
EOF
vcol=0
while IFS='|' read -r label hook cwd; do
  vcol=$((vcol + 1))
  (
    while IFS='|' read -r expect args; do
      [[ -n "$expect" ]] || continue
      read -r -a want <<<"$expect"
      args="${args//\{TAB\}/$'\t'}"
      args="${args//\{NL\}/$'\n'}"
      got="$(decide "$hook" "$cwd" "git push $args")"
      [[ "$got" != none ]] || got=pass
      if [[ "$got" != "${want[$((vcol - 1))]}" ]]; then
        echo "FAIL: push option value, $label: git push $args: got $got, want ${want[$((vcol - 1))]}"
      fi
    done <<<"$VALUE_PUSHES"
  ) >"$tmp/value.$vcol" &
done <<<"$VALUE_COLUMNS"
wait
for c in 1 2 3 4; do
  [[ ! -s "$tmp/value.$c" ]] || {
    cat "$tmp/value.$c"
    fail=1
  }
done

# The value cannot disable deny, while off and genuine dry runs still work.
for policy in off deny; do
  git -C "$feature" config --local llmctx.irreversiblePolicy "$policy"
  for hook in "$IRREV" "$CODEX"; do
    while IFS='|' read -r expect args; do
      [[ "$policy" != off || "$expect" != deny ]] || expect=pass
      got="$(decide "$hook" "$feature" "git push $args")"
      [[ "$got" != none ]] || got=pass
      if [[ "$got" != "$expect" ]]; then
        echo "FAIL: push option value under $policy, $hook: git push $args: got $got, want $expect"
        fail=1
      fi
    done <<'EOF'
deny|--force origin feature/x -o x\ --dry-run
deny|--force origin feature/x -o "x --dry-run; y"
pass|--force origin main -o x\ --dry-run --dry-run
EOF
  done
done
git -C "$feature" config --local --unset llmctx.irreversiblePolicy

[[ $fail -eq 0 ]] || exit 1
echo "gate forms tests: passed"
