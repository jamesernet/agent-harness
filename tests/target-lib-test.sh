#!/usr/bin/env bash
set -euo pipefail

# bin/lib/target.sh — the shared "which directory does this command act on"
# resolver, extracted from branch-gate.sh and account-gate.sh.
#
# Every case below was behaviour one of those two hooks already had. The suite
# exists so the two can never diverge again without a test saying so.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../bin/lib/target.sh
source "$SRC/bin/lib/target.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-target-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/a" "$tmp/b"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

# want <description> <expected> <command>
want() {
  local desc="$1" expected="$2" cmd="$3" got
  got="$(llmctx_target_from_command "$cmd")"
  [[ "$got" == "$expected" ]] ||
    fail "$desc: expected '$expected', got '$got'"
}

# --- `git -C` states its own target, and outranks a cd -------------------
want "git -C names its target" \
  "$tmp/a" "git -C $tmp/a commit -m x"
want "git -C outranks a preceding cd" \
  "$tmp/a" "cd $tmp/b && git -C $tmp/a commit -m x"

# --- a statement-initial cd ---------------------------------------------
want "bare cd before &&" \
  "$tmp/a" "cd $tmp/a && git commit -m x"
want "cd on its own line in a multi-line script" \
  "$tmp/a" "$(printf 'cd %s\ngit commit -m x\n' "$tmp/a")"
want "quoted cd target" \
  "$tmp/a" "cd \"$tmp/a\" && git commit -m x"

# The measured regression that produced last-wins. A cd behind a prefix is
# real, and the LAST cd is the one the shell honours.
want "cd behind a prefix is still honoured" \
  "$tmp/a" "lsof -t . | xargs kill; cd $tmp/a && git commit -m x"
want "last cd wins, which is what the shell does" \
  "$tmp/b" "cd $tmp/a && cd $tmp/b && git commit -m x"

# --- command substitutions are stripped first ---------------------------
# A cd inside $( ) runs in a subshell whose directory never reaches the outer
# command, so it must not be honoured.
want "cd inside a command substitution is ignored" \
  "" "git commit -m \"\$(cd $tmp/a && pwd)\""
want "cd inside backticks is ignored" \
  "" "git commit -m \"\`cd $tmp/a && pwd\`\""

# --- a variable assigned in the same command ----------------------------
want "VAR assigned on a previous line" \
  "$tmp/a" "$(printf 'W=%s\ncd "$W"\ngit commit -m x\n' "$tmp/a")"
want "VAR assigned on the same line with a semicolon" \
  "$tmp/a" "W=$tmp/a; cd \"\$W\" && git commit -m x"
want "braced \${VAR}" \
  "$tmp/a" "W=$tmp/a; cd \"\${W}\" && git commit -m x"
want "an assignment mid-statement is not read as one" \
  "" "git commit --flag=$tmp/a; cd \"\$W\""

# --- tilde --------------------------------------------------------------
want "leading ~/ is expanded" \
  "$HOME/sub" 'cd ~/sub && git commit -m x'
want "bare ~ is expanded" \
  "$HOME" 'cd ~ && git commit -m x'
want "~ inside an assigned value is expanded" \
  "$HOME/sub" 'W=~/sub; cd "$W" && git commit -m x'

# --- $HOME and ${HOME} are expanded the way ~/ is ------------------------
# #136: a path spelled $HOME/... escaped both guards where the same path
# spelled absolute or ~/... was denied. The hook runs with the session's HOME,
# which is exactly what ~ expands from, so $HOME is resolvable here.
want '$HOME/ is expanded in a cd' \
  "$HOME/sub" 'cd $HOME/sub && git commit -m x'
want '${HOME}/ is expanded in a cd' \
  "$HOME/sub" 'cd ${HOME}/sub && git commit -m x'
want '$HOME/ is expanded in git -C' \
  "$HOME/sub" 'git -C $HOME/sub status'
want '$HOME/ is expanded in --git-dir' \
  "$HOME/r" 'git --git-dir=$HOME/r/.git commit'
want '$HOME inside an assigned value is expanded' \
  "$HOME/sub" 'W=$HOME/sub; cd "$W" && git commit -m x'

# A general $VAR keeps a subpath: the variable NAME alone is looked up and the
# trailing /sub is re-appended. Slashes must never reach the sed regex that
# reads an assignment (the old code fed "W/sub" in as the name).
want 'an assigned $VAR keeps its subpath' \
  "$tmp/a/sub" "W=$tmp/a; cd \"\$W/sub\" && git commit -m x"
want 'an unresolvable $VAR with a subpath yields nothing' \
  "" 'cd "$NOT_ASSIGNED/sub" && git commit -m x'

# The old code interpolated the whole word into a substitute command, so the
# slashes in a subpath ended it early and sed wrote an error to stderr.
stderr="$(llmctx_target_from_command 'cd "$NOT_ASSIGNED/sub" && git commit -m x' 2>&1 >/dev/null)"
[[ -z "$stderr" ]] || fail "a \$VAR/subpath emitted stderr: $stderr"

# Known case from #136: a quote in the middle of the word means the cd capture
# does not yield the path at all. Same outcome, different cause - pin it here
# rather than widen the resolver to a shell tokenizer.
want 'a quoted $HOME segment mid-word is not captured' \
  "" 'cd "$HOME"/sub && git commit -m x'

# --- cannot tell --------------------------------------------------------
want "no cd and no -C yields nothing" \
  "" "git commit -m x"
want "empty command yields nothing" \
  "" ""

# THE ONE DIVERGENCE, decided. An unresolvable variable means "cannot tell",
# so the caller falls back to the cwd it was given rather than matching a
# route on the strength of a path nobody wrote. branch-gate.sh's effective
# behaviour is unchanged (its -d test already rejected the literal);
# account-gate.sh becomes strictly more careful.
want "an unresolvable \$VAR yields nothing rather than the literal" \
  "" 'cd "$NOT_ASSIGNED_HERE" && git commit -m x'

# --- a relative path is returned as written -----------------------------
# The caller resolves it against the payload cwd, which is the only cwd either
# hook may trust.
want "a relative cd is returned unresolved" \
  "sub/dir" "cd sub/dir && git commit -m x"

# --- a path that does not exist is still returned -----------------------
# Existence is the caller's policy, not this library's.
want "a non-existent absolute path is returned" \
  "$tmp/nope" "cd $tmp/nope && git commit -m x"

# --- --git-dir names the repository, and outranks everything -------------
#
# #103: the gate learned these spellings in #96 while this resolver still read
# only -C and cd, so from a cwd outside the target they fell back to that cwd
# and the gate never reached the branch. The answer is the directory
# CONTAINING the git dir, because `rev-parse --show-toplevel` is fatal from
# inside a `.git` and that call is the first thing branch-gate.sh makes with
# it -- the git dir itself would make it exit 0, which is the bypass.
want "--git-dir=<x>/.git resolves to <x>" \
  "$tmp/a" "git --git-dir=$tmp/a/.git commit -m x"
want "--git-dir <x>/.git, two words" \
  "$tmp/a" "git --git-dir $tmp/a/.git commit -m x"
want "--git-dir outranks -C, which only moves where it is read from" \
  "$tmp/a" "git -C $tmp/b --git-dir=$tmp/a/.git commit -m x"
want "--git-dir outranks a cd" \
  "$tmp/a" "cd $tmp/b && git --git-dir=$tmp/a/.git commit -m x"
want "--git-dir behind other global options" \
  "$tmp/a" "git -c core.pager=cat --no-pager --git-dir=$tmp/a/.git commit"
want "--git-dir behind a prefix" \
  "$tmp/a" "sudo git --git-dir=$tmp/a/.git push"
want "--git-dir with a leading path on the verb" \
  "$tmp/a" "/usr/bin/git --git-dir=$tmp/a/.git commit"
want "a tilde in the git dir is expanded" \
  "$HOME/r" "git --git-dir=~/r/.git commit"

# A git dir that is not a `.git` has no work tree containing it -- bare, or
# --separate-git-dir -- so it is returned as-is. The callers' --show-toplevel
# then fails exactly as it would have anyway.
want "a bare git dir is returned as itself" \
  "$tmp/bare.git" "git --git-dir=$tmp/bare.git push"

# --work-tree alone is NOT read: without --git-dir, git still discovers the
# repository from the cwd and only takes the files from there, so the
# repository being acted on is unchanged.
want "--work-tree alone does not set the scope" \
  "" "git --work-tree=$tmp/b commit -m x"
want "--work-tree alongside --git-dir loses to it" \
  "$tmp/a" "git --git-dir=$tmp/a/.git --work-tree=$tmp/b commit"
want "--work-tree does not override a cd either" \
  "$tmp/b" "cd $tmp/b && git --work-tree=$tmp/a commit"

# --- GIT_DIR= in front of a git verb, one tier lower --------------------
# Measured: `GIT_DIR=a git --git-dir=b rev-parse` answers for b, so the
# option wins when both are present.
want "a GIT_DIR= prefix is read" \
  "$tmp/a" "GIT_DIR=$tmp/a/.git git commit -m x"
want "the option beats the environment" \
  "$tmp/b" "GIT_DIR=$tmp/a/.git git --git-dir=$tmp/b/.git commit"
want "a GIT_DIR= prefix after a cd" \
  "$tmp/a" "cd $tmp/b && GIT_DIR=$tmp/a/.git git commit"
want "GIT_DIR= in front of something that is not git is not read" \
  "" "GIT_DIR=$tmp/a/.git make build"

# --- the verb must be git, and the option must precede the subcommand ---
# Without both, a commit message sets the scope: the message below names a
# real repository, and judging the commit there instead would be a bypass.
want "the option inside a commit message is a message" \
  "" "git commit -m \"use --git-dir=$tmp/a/.git next time\""
want "GIT_DIR= inside a commit message is a message" \
  "" "git commit -m \"GIT_DIR=$tmp/a/.git\""
want "echoing the option is echo's business" \
  "" "echo git --git-dir=$tmp/a/.git"
want "grepping for it is grep's business" \
  "" "grep -r '--git-dir=$tmp/a/.git' ."

# --- a wrapper's own argument does not hide the verb ---------------------
#
# Found by review: the prefix scan stopped at the first bare word, so
# `sudo -u root git …` and `timeout 10 git …` were never read -- a silent
# allow on a protected branch, and `timeout 10` is an ordinary shape in a
# script rather than an evasion. A flag's value is consumed only when it is
# not itself the git verb, so a valueless flag keeps git.
want "sudo with a separate flag value" \
  "$tmp/a" "sudo -u root git --git-dir=$tmp/a/.git push"
want "sudo with a valueless flag" \
  "$tmp/a" "sudo -n git --git-dir=$tmp/a/.git push"
want "timeout with a bare duration" \
  "$tmp/a" "timeout 10 git --git-dir=$tmp/a/.git commit"
want "timeout with a suffixed duration" \
  "$tmp/a" "timeout 30s git --git-dir=$tmp/a/.git commit"
want "nice with a separate flag value" \
  "$tmp/a" "nice -n 10 git --git-dir=$tmp/a/.git commit"
want "ionice with a separate flag value" \
  "$tmp/a" "ionice -c 3 git --git-dir=$tmp/a/.git commit"
want "a wrapper in front of a GIT_DIR= assignment" \
  "$tmp/a" "sudo -u root GIT_DIR=$tmp/a/.git git commit"
# ...and a wrapper does not make the NEXT bare word a verb: echo still prints.
want "a wrapper in front of echo is still echo" \
  "" "sudo echo git --git-dir=$tmp/a/.git"
want "timeout in front of echo is still echo" \
  "" "timeout 10 echo git --git-dir=$tmp/a/.git"

# Scope must recognize the same literal Git targets behind the action forms
# added in #209, without treating a continued echo as a Git invocation.
for prefix in 'if !' while until 'op run --' 'sudo -u root op run --' 'op run -- sudo -n'; do
  want "Git directory behind $prefix" "$tmp/a" "$prefix git --git-dir=$tmp/a/.git status"
done
want "a conditional GIT_DIR assignment" "$tmp/a" "if GIT_DIR=$tmp/a/.git git status; then echo ok; fi"
want "GIT_DIR through the op environment" "$tmp/a" "op run -- env GIT_DIR=$tmp/a/.git git status"
want "a continued Git directory option" "$tmp/a" "$(printf 'git \\\n --git-dir=%s/.git status' "$tmp/a")"
want "a continued -C option" "$tmp/a" "$(printf 'git \\\n -C %s status' "$tmp/a")"
want "a continued environment assignment" "$tmp/a" "$(printf 'GIT_DIR=%s/.git \\\n git status' "$tmp/a")"
want "a continued echo is still data" "" "$(printf 'echo \\\n git --git-dir=%s/.git status' "$tmp/a")"
want "a quoted wrapper is still data" "" "printf '%s' 'op run -- git --git-dir=$tmp/a/.git status'"

# Decoding syntax must preserve literal path data, not expand quoted tildes.
want "a quoted whole option retains a literal tilde" './~/r' "git '--git-dir=~/r/.git' status"

want 'an unresolved variable cannot become HOME after quote removal' "" 'git --git-dir=$H"OME"/r/.git status'

for verb in '"git"' "'git'" '\git' 'g"i"t'; do
  want "quoted or escaped Git option scope: $verb" "$tmp/a" "if $verb \"--git-dir=$tmp/a/.git\" status; then echo ok; fi"
  want "quoted or escaped Git environment scope: $verb" "$tmp/a" "GIT_DIR=$tmp/a/.git op run -- $verb status"
done
want "quoted wrapper and option words" "$tmp/a" "\"op\" \"run\" \"--\" \"git\" \"--git-dir\" \"$tmp/a/.git\" status"
want "quoted environment assignment words" "$tmp/a" "op run -- \"env\" \"GIT_DIR=$tmp/a/.git\" \"git\" status"
want "quoted -C invocation" "$tmp/a" "op run -- \"git\" \"-C\" \"$tmp/a\" status"
want "apostrophe path data is preserved" "$tmp/a'quoted" "\"git\" --git-dir=\"$tmp/a'quoted/.git\" status"
# Dollar quoting is syntax only outside double quotes. Inside them, a dollar
# before an apostrophe or the closing quote is literal path data.
for literal_path in "$tmp/a\$'quoted" "$tmp/trailing\$"; do
  want "double-quoted dollar option path" "$literal_path" "git --git-dir=\"$literal_path\"/.git status"
  want "double-quoted dollar environment path" "$literal_path" "GIT_DIR=\"$literal_path\"/.git git status"
done
want "ANSI dollar quoting remains unknown" "" "git --git-dir=\$'$tmp/a/.git' status"
want "locale dollar quoting remains unknown" "" "git --git-dir=\$\"$tmp/a/.git\" status"
want "backslash path data is preserved" "$tmp/a\quoted" "git '--git-dir=$tmp/a\quoted/.git' status"
want "quoted dollar path data is not expanded" './$HOME/r' "git '--git-dir=\$HOME/r/.git' status"
want "escaped dollar path data is not expanded" './$HOME/r' 'git --git-dir=\$HOME/r/.git status'
want "double-quoted HOME remains an expansion" "$HOME/r" 'git "--git-dir=$HOME/r/.git" status'
want "quoted tilde segment remains literal" './~/r' 'git --git-dir=~"/r/.git" status'
want "unselected variable options do not hide a literal target" "$tmp/a" "git \"--work-tree=\$NOT_READ\" --git-dir=$tmp/a/.git status"
want "legacy -C inside a substitution remains selected" "$tmp/a" "echo \"\$(git -C $tmp/a status)\""
want "legacy first -C line remains selected" "$tmp/a" "$(printf 'git -C %s status\ngit -C %s status' "$tmp/a" "$tmp/b")"
want "an empty later environment assignment retains legacy selection" "$tmp/a" "GIT_DIR=$tmp/a/.git git status; GIT_DIR= git status"
want "quoted Git text cannot choose a -C scope" "" "printf '%s' '\"git\" \"-C\" $tmp/a status'"

# --- `/.` is the same directory, and must not read as the git dir --------
#
# Also found by review: `/r/.git/./` answered `/r/.git/.` -- the git dir
# itself, where --show-toplevel is fatal -- which is exactly the bypass the
# containing-directory rule exists to avoid.
want "a trailing /./ on the git dir" \
  "$tmp/a" "git --git-dir=$tmp/a/.git/./ commit"
want "a trailing /. on the git dir" \
  "$tmp/a" "git --git-dir=$tmp/a/.git/. commit"
want "a trailing slash on the git dir" \
  "$tmp/a" "git --git-dir=$tmp/a/.git/ commit"

# A quoted path containing whitespace stays "cannot tell": it truncates to a
# non-directory and every caller's own existence test rejects it. Capturing it
# needs a tokenizer, and a guard that half-parses shell is wrong both ways.
got="$(llmctx_target_from_command "git --git-dir=\"$tmp/a dir/.git\" commit")"
[[ "$got" != "$tmp/a dir" ]] ||
  fail "a quoted path with a space was captured whole, which this does not claim to do"

# --- a heredoc body is data, unless a shell reads it (#181) ---------------
#
# Writing a note that tells a reader to `cd` somewhere is not a `cd`. The
# account gate refused such a write because the body's statement-initial `cd`,
# or a `git -C` anywhere on a body line, set the target.
want "a heredoc note quoting a statement-initial cd" \
  "" "cat > $tmp/note.md <<'EOF'
Run this:
cd $tmp/a
EOF"
want "noclobber setup preserves a literal heredoc note" \
  "" "set -C; cat > $tmp/note.md <<'EOF'
cd $tmp/a
EOF"
want "noclobber mentioned in header text is not setup" \
  "" "echo \"note set -C; end\"; cat <<EOF
cd $tmp/a
EOF"
message_doc="git commit -m \"\$(cat <<'EOF'
1) note
body text
EOF
)\""
for command_text in "set -C; $message_doc" "$message_doc
set -C" "$message_doc
set -C; cat <<'NOTE'
ordinary report
NOTE"; do
  [[ "$(llmctx_target_without_heredocs "$command_text")" == "$command_text" ]] ||
    fail "noclobber with a nested message must retain every body"
done
want "a heredoc note quoting git -C mid-line" \
  "" "cat > $tmp/note.md <<'EOF'
Then run git -C $tmp/a status to check.
EOF"
want "a commit message heredoc inside a substitution" \
  "" "git commit -m \"\$(cat <<'EOF'
Subject

cd $tmp/a first.
EOF
)\""
want "a real cd outside the note still counts" \
  "$tmp/a" "cd $tmp/a && cat > note.md <<'EOF'
cd $tmp/b
EOF"
want "a heredoc fed to bash is commands" \
  "$tmp/a" "bash <<EOF
cd $tmp/a
git status
EOF"
want "a heredoc fed to sh behind a wrapper is commands" \
  "$tmp/a" "sudo -u root /bin/sh -s <<'EOF'
cd $tmp/a
EOF"
want "a note written to a .sh file is still data" \
  "" "cat > run.sh <<'EOF'
cd $tmp/a
EOF"
want "a --git-dir in a note is still data" \
  "" "cat > note.md <<'EOF'
git --git-dir=$tmp/a/.git commit
EOF"
# Review of #181: bodies the shell runs although the opening line names none.
want "a script written by a heredoc, then run by bash" \
  "$tmp/a" "cat > $tmp/x.sh <<'EOF'
cd $tmp/a
git commit -m x
EOF
bash $tmp/x.sh"
want "a heredoc under eval" \
  "$tmp/a" "eval \"\$(cat <<'EOF'
cd $tmp/a
EOF
)\""
want "a heredoc read by source" \
  "$tmp/a" "source /dev/stdin <<'EOF'
cd $tmp/a
EOF"
want "a heredoc read by ." \
  "$tmp/a" ". /dev/stdin <<'EOF'
cd $tmp/a
EOF"
want "a heredoc read by sudo -iu" \
  "$tmp/a" "sudo -iu me <<'EOF'
cd $tmp/a
EOF"
want "a heredoc read by sudo --login" \
  "$tmp/a" "sudo --login <<'EOF'
cd $tmp/a
EOF"
want "a heredoc read by . inside braces" \
  "$tmp/a" "{ . /dev/stdin; } <<'EOF'
cd $tmp/a
EOF"
want "a heredoc read by . after then" \
  "$tmp/a" "if true; then . /dev/stdin; fi <<'EOF'
cd $tmp/a
EOF"
want "a heredoc piped to bash on a continuation line" \
  "$tmp/a" "cat <<'EOF' \\
  | bash
cd $tmp/a
EOF"
# Adversarial review of #192: a list of shell spellings cannot be complete, so
# a body is dropped only when the whole command has a shape that writes text.
want "a heredoc read by an escaped ." \
  "$tmp/a" "\\. /dev/stdin <<'EOF'
cd $tmp/a
EOF
git commit -m x"
want "a heredoc read by . as an if condition" \
  "$tmp/a" "if . /dev/stdin <<'EOF'
cd $tmp/a
EOF
then :; fi"
want "a heredoc read by an escaped shell name" \
  "$tmp/a" "ba\\sh <<'EOF'
cd $tmp/a
EOF"
want "a heredoc read by another interpreter" \
  "$tmp/a" "python3 - <<'EOF'
cd $tmp/a
EOF"
want "a git hook written by a heredoc, then run by a commit" \
  "$tmp/a" "cat > .git/hooks/pre-commit <<'EOF'
cd $tmp/a
EOF
git commit -m x"
want "a function whose heredoc is piped to a shell" \
  "$tmp/a" "f() {
cat <<'EOF'
cd $tmp/a
EOF
}
f | ba\\sh"
want "\$[ ] arithmetic opens no heredoc" \
  "$tmp/a" "echo \$[1<< true ]
cd $tmp/a
true
git commit -m x"
# Re-review of #192: a # inside a word starts no comment, and a file written
# by a heredoc may be a hook or config that git add, git commit or gh runs.
want "a # inside a word before a function that runs a shell" \
  "$tmp/a" "echo a#b; cat() { bash; }
cat <<'EOF'
cd $tmp/a
EOF"
want "git config written by a heredoc, then git add" \
  "$tmp/a" "cat >> .git/config <<'EOF'
[core]
	fsmonitor = \"true; cd $tmp/a; git commit -m x\"
EOF
git add -A"
want "a hook overwritten by a heredoc, then a commit message heredoc" \
  "$tmp/a" "cat > .git/hooks/pre-commit <<'EOF'
cd $tmp/a
EOF
git commit -F - <<'EOF'
msg
EOF"
want "git config written by tee with no space before <<, then git add" \
  "$tmp/a" "tee<<'EOF' -a .git/config
[core]
	fsmonitor = \"true; cd $tmp/a; git commit -m x\"
EOF
git add -A"
want "a hook written by tee with no space before <<, then a commit message heredoc" \
  "$tmp/a" "tee<<'EOF' .git/hooks/pre-commit
cd $tmp/a
EOF
git commit -F - <<'EOF'
msg
EOF"
# ...and the shapes agents write text with still drop their bodies.
want "a note with a comment line" \
  "" "# brief for the next session
cat > note.md <<'EOF'
cd $tmp/a
EOF"
want "a commit message after cd and git add" \
  "$tmp/b" "cd $tmp/b && git add -A && git commit -m \"\$(cat <<'EOF'
cd $tmp/a
EOF
)\""
want "a pull request body after a title with punctuation" \
  "" "gh pr create --title \"Fix (#181): notes\" --body \"\$(cat <<'EOF'
cd $tmp/a
EOF
)\""

# LLMCTX_CMD_LEAD_RE: a statement's start up to its verb, the one definition the
# branch, irreversible and Codex gates anchor on (#484).
lead_git="${LLMCTX_CMD_LEAD_RE}git[[:space:]]+"
for stmt in "git push" "  git push" "sudo -u root git push" "env A=1 /usr/bin/git push" \
  "op run -- git push" "nice op run -- timeout 60 git push" "A=1 B=2 git push"; do
  [[ "$stmt" =~ $lead_git ]] || {
    echo "target lib test failed: the lead regex does not reach the verb in: $stmt" >&2
    exit 1
  }
done
for stmt in "echo git push" "grep -r git push ." "op run git push" "xargs git push"; do
  if [[ "$stmt" =~ $lead_git ]]; then
    echo "target lib test failed: the lead regex reads git as the verb in: $stmt" >&2
    exit 1
  fi
done

# The shared Git prefix must end at the FIRST subcommand (#592). Test the
# matched tail too: merely finding a word push misses a greedy skip to a
# remote or ref with that name. All of these commands are strings, never run.
global_push_re="${lead_git}${LLMCTX_GIT_GLOBAL_OPTS_RE}push([[:space:]]|\$)"
global_tail() {
  local stmt
  stmt="$(llmctx_target_strip_quotes "$1")"
  if [[ "$stmt" =~ $global_push_re ]]; then
    printf '%s' "${stmt:${#BASH_REMATCH[0]}}"
  else
    printf '%s' no-push
  fi
}
for flag in -p -P --paginate --no-pager --bare --no-replace-objects \
  --no-lazy-fetch --no-optional-locks --no-advice --literal-pathspecs \
  --no-literal-pathspecs --glob-pathspecs --noglob-pathspecs --icase-pathspecs; do
  got="$(global_tail "git $flag push --del push main")"
  [[ "$got" == '--del push main' ]] || fail "global flag $flag: wrong push tail '$got'"
  got="$(global_tail "git $flag status push --force origin main")"
  [[ "$got" == no-push ]] || fail "global flag $flag: status read as push"
done
for option in --git-dir --work-tree --namespace --config-env --attr-source --super-prefix; do
  for globals in "$option push" "$option=push"; do
    got="$(global_tail "git $globals --no-pager push --force-w push main")"
    [[ "$got" == '--force-w push main' ]] || fail "global value $globals: wrong push tail '$got'"
  done
done
for globals in '-C push' '-c user.name=push' '--shallow-file push' '--exec-path=push' \
  '--namespace ""' "--shallow-file ''" '--namespace """"' \
  '--namespace ""push' '--namespace push""' '--namespace p""ush' \
  "--namespace \"'\"" "--namespace '\"'" "--namespace \\'" \
  "-c 'user.name=a b' --no-pager" '--namespace p\ush --no-pager' \
  '-C . --namespace push -c user.name=push --no-pager'; do
  got="$(global_tail "git $globals push --del push main")"
  [[ "$got" == '--del push main' ]] || fail "global options $globals: wrong push tail '$got'"
done
got="$(global_tail 'git --namespace push status')"
[[ "$got" == no-push ]] || fail "global namespace value push: status read as push"
got="$(global_tail "git --namespace \"'\" status push")"
[[ "$got" == no-push ]] || fail "quoted global namespace value: status read as push"
# Queries exit before a command; unknown globals, abbreviations, attached
# -C/-c values and a global -- are rejected by Git rather than skipped.
for globals in --exec-path '--exec-path push' --html-path --man-path --info-path \
  --list-cmds=builtins --help -h --version -v --unknown '--unknown push' \
  --no-page --no-pager=x -Cpush -cuser.name=push --shallow-file=push --; do
  got="$(global_tail "git $globals push --force origin main")"
  [[ "$got" == no-push ]] || fail "non-command globals $globals: read as push '$got'"
done

# llmctx_target_push_words: what a push names, read once for the branch, Codex
# and outward gates (#484). Each line: the words after `push`, then the remote,
# the refspecs joined by `,`, every, tags and dry, separated by `|`.
push_read() {
  local r
  llmctx_target_push_words "$1"
  r="${LLMCTX_PUSH_REFSPECS[*]+${LLMCTX_PUSH_REFSPECS[*]}}"
  printf '%s|%s|%s|%s|%s' "$LLMCTX_PUSH_REMOTE" "${r// /,}" "$LLMCTX_PUSH_EVERY" "$LLMCTX_PUSH_TAGS" "$LLMCTX_PUSH_DRY"
}
while IFS='|' read -r words want_remote want_refs want_every want_tags want_dry; do
  [[ -n "$words" ]] || continue
  words="${words%"${words##*[![:space:]]}"}"
  got="$(push_read "$words")"
  want="$want_remote|$want_refs|$want_every|$want_tags|$want_dry"
  [[ "$got" == "$want" ]] || fail "push words '$words': got '$got', want '$want'"
done <<'EOF'
                                   ||||0|0
origin                             |origin|||0|0
origin main                        |origin|main||0|0
origin feature/x main              |origin|feature/x,main||0|0
-u origin main                     |origin|main||0|0
--repo origin main                 |main|||0|0
--repo=origin main                 |main|||0|0
-o ci.skip origin main             |origin|main||0|0
-uo ci.skip origin main            |origin|main||0|0
-uoci.skip origin main             |origin|main||0|0
--push-option ci.skip origin main  |origin|main||0|0
--receive-pack x origin main       |origin|main||0|0
--exec x origin main               |origin|main||0|0
--all origin                       |origin||--all|0|0
--branches origin                  |origin||--branches|0|0
--mirror origin                    |origin||--mirror|0|0
--tags origin                      |origin|||1|0
--follow-tags origin main          |origin|main||0|0
--dry-run origin main              |origin|main||0|1
-n origin main                     |origin|main||0|1
-fn origin main                    |origin|main||0|1
-on origin main                    |origin|main||0|0
origin main >/dev/null             |origin|main||0|0
origin main > /dev/null            |origin|main||0|0
origin main>/dev/null              |origin|main||0|0
origin main> /dev/null             |origin|main||0|0
origin main 2>&1                   |origin|main||0|0
origin main &>/dev/null            |origin|main||0|0
origin main # then main2           |origin|main||0|0
origin main -o # --dry-run         |origin|main||0|0
origin main -uo # --dry-run        |origin|main||0|0
origin main --push-option # --dry-run|origin|main||0|0
origin main --receive-pack # --dry-run|origin|main||0|0
origin main > # --dry-run          |origin|main||0|0
origin main -o \#x --dry-run       |origin|main||0|1
origin main --dry-run -o # --no-dry-run|origin|main||0|1
-- origin main                     |origin|main||0|0
origin -- main                     |origin|main||0|0
origin $branch                     |origin|$branch||0|0
origin refs/heads/*:refs/heads/*   |origin|refs/heads/*:refs/heads/*||0|0
EOF
# Words split as written: a glob in a refspec is not expanded against the
# current directory, even where a file matches it.
got="$(cd "$tmp/a" && : >mainx && push_read "origin main?")"
[[ "$got" == 'origin|main?||0|0' ]] ||
  fail "a refspec holding ? was expanded against the current directory: got '$got'"
# Options are listed as written, a value in the next word not among them.
llmctx_target_push_words "-u -o ci.skip --dry-run origin main"
[[ "${LLMCTX_PUSH_OPTIONS[*]}" == "-u -o --dry-run" ]] ||
  fail "push options: got '${LLMCTX_PUSH_OPTIONS[*]}', want '-u -o --dry-run'"

# llmctx_target_strip_quotes writes `\#` for a `#` the shell does not read as
# the start of a comment: one a quote or an escape holds (#545), and a bare one
# straight after a quote or an escape that began its word (#587). Each line:
# the statement, then what is left of it.
while IFS='|' read -r stmt want; do
  [[ -n "$stmt" ]] || continue
  stmt="${stmt%"${stmt##*[![:space:]]}"}"
  got="$(llmctx_target_strip_quotes "$stmt")"
  [[ "$got" == "$want" ]] || fail "strip quotes '$stmt': got '$got', want '$want'"
done <<'EOF'
push origin x # main        |push origin x # main
push origin x \#x main      |push origin x \#x main
push origin x "#x" main     |push origin x \#x main
push origin x ""#x main     |push origin x \#x main
push origin x ''#x main     |push origin x \#x main
push origin x "#x main      |push origin x \#x main
push origin x\ #y main      |push origin x_#y main
push origin x\ --dry-run   |push origin x_--dry-run
push origin "x --dry-run" |push origin x_--dry-run
push origin x" --dry-run" |push origin x_--dry-run
push origin x "" #x main    |push origin x _ #x main
push origin "x"#y main      |push origin x#y main
push origin x#y main        |push origin x#y main
EOF
got="$(llmctx_target_strip_quotes $'push origin x\\\t--dry-run')"
[[ "$got" == 'push origin x_--dry-run' ]] || fail "strip quotes escaped tab: got '$got'"
# Requiring closed quotes reports uncertainty while retaining the text that
# action matchers use. Default callers retain the previous successful status.
for stmt in 'push -o "x --dry-run' "push -o 'x --dry-run" 'push -o x" --dry-run'; do
  if got="$(llmctx_target_strip_quotes "$stmt" --require-closed)"; then
    fail "strip quotes accepted an unfinished quote: $stmt"
  fi
  [[ "$got" == 'push -o x --dry-run' ]] || fail "strip quotes lost unfinished action text: $got"
  llmctx_target_strip_quotes "$stmt" >/dev/null || fail "default quote stripping changed status"
done
for stmt in 'push -o "x --dry-run; y"' "push -o 'x --dry-run; y'" 'push -o x" --dry-run"'; do
  llmctx_target_strip_quotes "$stmt" --require-closed >/dev/null || fail "strip quotes rejected closed quotes: $stmt"
done
# Quotes in an actual shell comment do not make a span unfinished. Literal
# hashes, including those after an empty quote, do not begin comments.
while IFS='|' read -r want_status stmt; do
  status=0
  got="$(llmctx_target_strip_quotes "$stmt" --require-closed)" || status=$?
  [[ "$status" -eq "$want_status" ]] || fail "quote closure '$stmt': got status $status, want $want_status"
done <<'EOF'
0|push -n # don't publish
0|push -n # do not publish
0|push -n # do "not publish
1|push -o \#x" --dry-run
1|push -o "#x"" --dry-run
1|push -o x#x" --dry-run
1|push -o ""#x" --dry-run
1|push -o "x # don't publish
EOF
# A value that disappears during quote stripping cannot turn a shell comment
# into that option's next value. The comment ends push reading immediately.
while IFS='|' read -r want_dry stmt; do
  words="$(llmctx_target_strip_quotes "$stmt" --require-closed)"
  llmctx_target_push_words "$words"
  [[ "$LLMCTX_PUSH_DRY" -eq "$want_dry" ]] || fail "decoded push '$stmt': got dry $LLMCTX_PUSH_DRY, want $want_dry"
done <<'EOF'
0|origin main -o "'" # don't --dry-run
0|origin main -o "" # --dry-run don't publish
0|origin main > "'" # don't --dry-run
1|origin main --dry-run -o "" # --no-dry-run don't publish
EOF
# A backslash before a newline joins two lines and begins no word, so the `#`
# after it still starts a comment.
got="$(llmctx_target_strip_quotes $'push origin x \\\n#y main')"
[[ "$got" == $'push origin x \n#y main' ]] || fail "strip quotes after a joined line: got '$got'"

# llmctx_target_refspec: one refspec as git reads it, measured with
# `git push --dry-run --porcelain` (#484). Each line: the refspec, then kind,
# source, destination and force. `feature/x:heads/main` pushes to main only
# where the remote has main, and otherwise to a new branch heads/main; it is
# read as main, which errs toward refusing.
while IFS='|' read -r spec want_kind want_src want_dst want_force; do
  [[ -n "$spec" ]] || continue
  spec="${spec%"${spec##*[![:space:]]}"}"
  llmctx_target_refspec "$spec"
  got="$LLMCTX_REF_KIND|$LLMCTX_REF_SRC|$LLMCTX_REF_DST|$LLMCTX_REF_FORCE"
  want="$want_kind|$want_src|$want_dst|$want_force"
  [[ "$got" == "$want" ]] || fail "refspec '$spec': got '$got', want '$want'"
done <<'EOF'
main                                  |branch|main|main|0
+main                                 |branch|main|main|1
refs/heads/main                       |branch|main|main|0
heads/main                            |branch|main|main|0
feature/x:main                        |branch|feature/x|main|0
feature/x:refs/heads/main             |branch|feature/x|main|0
feature/x:heads/main                  |branch|feature/x|main|0
+feature/x:main                       |branch|feature/x|main|1
HEAD                                  |current|HEAD||0
@                                     |current|HEAD||0
HEAD:main                             |branch|HEAD|main|0
@:main                                |branch|HEAD|main|0
feature/x:HEAD                        |branch|feature/x|HEAD|0
feature/x:@                           |invalid|feature/x||0
main:                                 |invalid|main||0
:                                     |matching|||0
+:                                    |matching|||1
:main                                 |delete||main|0
:refs/heads/main                      |delete||main|0
refs/tags/v1                          |other|refs/tags/v1|refs/tags/v1|0
v1:refs/tags/v1                       |other|v1|refs/tags/v1|0
refs/heads/*:refs/heads/*             |glob|refs/heads/*|refs/heads/*|0
*:*                                   |glob|*|*|0
refs/heads/feature/*                  |glob|refs/heads/feature/*|refs/heads/feature/*|0
feature/x:heads/*                     |invalid|feature/x||0
refs/heads/*:main                     |invalid|refs/heads/*||0
$b                                    |unread|$b||0
feature/x:$(git branch --show-current)|unread|feature/x:$(git branch --show-current)||0
EOF

# llmctx_target_reached: the file a file tool reaches (#810), where
# llmctx_target_canonical keeps a final symlink and a missing tail as written.
# The canonical form must keep the link: irreversible-gate.sh judges
# `rm -rf <link>`, which removes the link and not what it points at.
reach="$(cd "$tmp" && pwd -P)/reach"
mkdir -p "$reach/home/routed/app" "$reach/home/personal"
: >"$reach/home/routed/app/x.py"
ln -s "$reach/home/routed/app/x.py" "$reach/home/personal/abs.py"
ln -s ../routed/app/x.py "$reach/home/personal/rel.py"
ln -s rel.py "$reach/home/personal/chain.py"
ln -s ../routed/app/new.py "$reach/home/personal/dangling.py"
ln -s "$reach/home/routed" "$reach/home/personal/dir-link"
ln -s loop-b "$reach/home/personal/loop-a"
ln -s loop-a "$reach/home/personal/loop-b"
[[ "$(llmctx_target_canonical "$reach/home/personal/abs.py")" == "$reach/home/personal/abs.py" ]] ||
  fail "llmctx_target_canonical followed a final symlink"
want_reached() { # <description> <expected> <path>
  local got
  got="$(llmctx_target_reached "$3")"
  [[ "$got" == "$2" ]] || fail "reached, $1: expected '$2', got '$got'"
}
p="$reach/home/personal"
want_reached "plain file" "$reach/home/routed/app/x.py" "$reach/home/routed/app/x.py"
want_reached "new file" "$p/new.py" "$p/new.py"
want_reached "absolute symlink" "$reach/home/routed/app/x.py" "$p/abs.py"
want_reached "relative symlink" "$reach/home/routed/app/x.py" "$p/rel.py"
want_reached "symlink to a symlink" "$reach/home/routed/app/x.py" "$p/chain.py"
want_reached "dangling symlink" "$reach/home/routed/app/new.py" "$p/dangling.py"
want_reached "symlinked directory" "$reach/home/routed/app/x.py" "$p/dir-link/app/x.py"
want_reached "missing/.." "$reach/home/routed/app/x.py" "$p/missing/../../routed/app/x.py"
want_reached "missing/./.. then a symlink" "$reach/home/routed/app/x.py" "$p/missing/./../abs.py"
want_reached "missing/.. into a symlinked directory" "$reach/home/routed/app/x.py" "$p/missing/../dir-link/app/x.py"
want_reached "a missing tail kept" "$p/a/b/c.py" "$p/a/x/../b/c.py"
# A link's target is resolved as the kernel resolves it: `..` after a linked
# directory is the parent of where that directory points.
mkdir -p "$reach/home/routed/app/sub"
ln -s "$reach/home/routed/app/sub" "$p/sub-link"
ln -s sub-link/../x.py "$p/through-link.py"
want_reached "a link whose target climbs out of a linked directory" "$reach/home/routed/app/x.py" "$p/through-link.py"
want_reached "climb past the root" "/llmctx-no-such-dir" "/../../llmctx-no-such-dir"
# A symlink loop cannot be reached; the answer is a path, not a hang.
[[ -n "$(llmctx_target_reached "$p/loop-a")" ]] || fail "reached, symlink loop: printed nothing"

echo "target lib tests: passed"
