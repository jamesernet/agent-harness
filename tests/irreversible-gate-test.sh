#!/usr/bin/env bash
set -euo pipefail

# bin/claude-hooks/irreversible-gate.sh — the second tenant on the policy
# ladder. Driven through its real stdin contract, like the branch-gate suite.
#
# Half of this file is false-positive cases. A guard that is wrong on ordinary
# work gets switched off, and then it protects nothing — so "this must NOT
# fire" is as much the contract as "this must".

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOK="$SRC/bin/claude-hooks/irreversible-gate.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-irrev-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'rm -rf "$tmp"' EXIT

export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/home/.gitconfig"
mkdir -p "$HOME"
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "irreversible-gate test failed: $*" >&2
  exit 1
}

repo="$tmp/repo"
mkdir -p "$repo/sub" "$tmp/outside"
git init --quiet "$repo"
git -C "$repo" config user.email t@example.com
git -C "$repo" config user.name T

outside_repo="$tmp/plain" # a directory that is NOT a git repository
mkdir -p "$outside_repo"

payload() { # <cwd> <command>
  jq -nc --arg c "$2" --arg d "$1" \
    '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}'
}

# Empty output IS the allow case — the hook prints nothing when it has no
# opinion — so emptiness is checked before jq, which would otherwise print
# nothing for nothing and never reach its own default.
# The hook treats paths under $TMPDIR as scratch, and this test's fixtures live
# under the real one -- so the hook is given a scratch root of its own, and the
# fixtures stay "outside". On Linux the real one is /tmp; a hook that also
# called a literal /tmp scratch read every fixture here as scratch, on CI only.
scratch_root="$tmp/scratch-root"
mkdir -p "$scratch_root"
decide() { # <cwd> <command> -> allow|ask|deny
  local out
  out="$(payload "$1" "$2" | TMPDIR="$scratch_root" bash "$HOOK" 2>/dev/null || true)"
  if [[ -z "${out//[[:space:]]/}" ]]; then
    echo allow
    return
  fi
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || echo allow
}

want() { # <expected> <description> <cwd> <command>
  local expected="$1" desc="$2" got
  got="$(decide "$3" "$4")"
  [[ "$got" == "$expected" ]] ||
    fail "$desc: expected $expected, got $got  [cmd: $4]"
}

# The literal is split so this test file can itself be edited by an agent
# without the guard under test matching its own source.
PF="git"" push --force"
RH="git"" reset --hard"

# ============================ MUST FIRE ============================
# Default policy is `ask`, from the built-in, with nothing configured.
want ask "force push" "$repo" "$PF origin main"
want ask "force push as an if condition" "$repo" "if $PF origin main; then echo ok; fi"
want ask "force push behind op run" "$repo" "op run -- $PF origin main"
want ask "force push with a continued flag" "$repo" "$(printf 'git push \\\n --force origin main')"
want ask "short -f force push" "$repo" "git"" push -f origin main"
want ask "force-with-lease" "$repo" "git"" push --force-with-lease origin main"
want ask "hard reset" "$repo" "$RH HEAD~3"
want ask "filter-branch" "$repo" "git"" filter-branch --tree-filter x HEAD"
want ask "force branch delete" "$repo" "git"" branch -D feature/x"
want ask "remote branch delete" "$repo" "git"" push origin --delete feature/x"
want ask "colon refspec delete" "$repo" "git"" push origin :feature/x"
# The line `worktree.sh sweep` prints (#397): a leased push whose refspec deletes.
want ask "leased colon refspec delete" "$repo" "git"" push --force-with-lease=feature/x:0123456789abcdef0123456789abcdef01234567 origin :feature/x"
want ask "rm -rf outside repo" "$repo" "rm -rf $tmp/outside"
want ask "rm -rf \$HOME" "$repo" 'rm -rf "$HOME"'
want ask "rm -rf / " "$repo" "rm -rf /"
want ask "rm -rf ~" "$repo" "rm -rf ~"

# Behind a prefix, and as a later statement — the shared statement splitter.
want ask "force push after &&" "$repo" "git"" fetch && $PF origin main"
want ask "force push after ;" "$repo" "echo hi; $PF origin main"

# The same command shapes must cover other destructive actions too (#209).
for action in "$PF origin main" "$RH HEAD~3" "git branch -D feature/x" "rm -rf $tmp/outside"; do
  want ask "negated if condition" "$repo" "if ! $action; then echo failed; fi"
  want ask "while condition" "$repo" "while $action; do break; done"
  want ask "until condition" "$repo" "until $action; do break; done"
  want ask "op run wrapper" "$repo" "op run -- $action"
done
# A Git action among a statement's unquoted words that the gate does not read
# as the command, such as one behind a command the prefix list does not know:
# the gate cannot tell what runs, so it asks, as the outward gate does
# (#413 F2). Text in quotes is text.
want ask "force push behind xargs" "$repo" "echo feature/x | xargs $PF origin"
want ask "hard reset behind mise exec" "$repo" "mise exec -- $RH HEAD~1"
want ask "force branch delete behind find -exec" "$repo" "find . -maxdepth 0 -exec git"" branch -D old \\;"
want ask "bulk delete of merged branches" "$repo" "git"" branch --merged | grep -v main | xargs git"" branch -D"
want ask "an unquoted mention asks, the cost the outward gate also takes" "$repo" "echo $RH HEAD~1"
want allow "a double-quoted mention is text" "$repo" "echo \"$RH HEAD~1\""
want allow "a single-quoted mention is text" "$repo" "echo '$RH HEAD~1'"
want allow "a safe Git verb behind xargs" "$repo" "echo x | xargs git"" log -1"
want allow "a trailing comment that mentions a Git action" "$repo" "git"" status # do not $RH"
want allow "a comment line that mentions a Git action" "$repo" "$(printf '# delete merged branches with git branch -D\ngit branch --merged')"
want ask "a # after an escaped space is part of a word, not a comment" "$repo" "echo old | xargs -I\\ # git"" branch -D \\ #"
# A quoted span with no space in it is spelling, as the outward gate reads it,
# and a quoted global-option value with a space stays one word (#413 slice 4).
want ask "a quoted git behind mise exec" "$repo" "mise exec -- \"git\" reset --hard HEAD~1"
want ask "a quoted git behind xargs" "$repo" "git"" branch --merged | grep -v main | xargs \"git\" branch -D"
want ask "a quoted flag behind mise exec" "$repo" "mise exec -- git"" reset \"--hard\" HEAD~1"
want ask "a quoted -c value with a space" "$repo" "git"" -c \"user.name=a b\" reset --hard"
want ask "a single-quoted -c value with a space" "$repo" "git"" -c 'user.name=a b' reset --hard"
want ask "a quoted -C directory with a space" "$repo" "git"" -C \"a b\" reset --hard"
want ask "a quoted --git-dir with a space" "$repo" "git"" --git-dir \"a b/.git\" reset --hard"
want allow "a whole command quoted as one word is not git" "$repo" "\"git reset\" --hard"
# An escaped quote inside double quotes does not close them, so the words
# after it are not glued into one.
want ask "an escaped quote in a push option" "$repo" "git"" push -o \"msg=\\\"a\\\"\" --force origin \"main\""
want ask "an escaped quote in a -c value" "$repo" "git"" -c user.name=\"A \\\"B\\\" C\" push --force origin main"
want allow "rm -rf behind find keeps its limit" "$repo" "find $tmp/outside -maxdepth 0 -exec rm -rf {} \\;"
want ask "continued git verb" "$repo" "$(printf 'git \\\npush --force origin main')"
want ask "an escaped backslash does not continue the line" "$repo" "$(printf '%s\n%s' 'echo \\' "$PF origin main")"
want allow "op run dry-run push" "$repo" "op run -- $PF --dry-run origin main"
want allow "wrapper named inside quoted text" "$repo" "printf '%s' 'op run -- $PF origin main'"
want allow "a continued command inside a heredoc is data" "$repo" "cat <<'EOF'
git push \\
 --force origin main
EOF"

# A newly recognized action must select its literal target's policy, even
# when the session repository deliberately disables its own gate.
strict_repo="$tmp/strict-target"
git init --quiet -b main "$strict_repo"
git -C "$strict_repo" -c core.hooksPath=/dev/null -c user.name=T -c user.email=t@example.com \
  commit --quiet --allow-empty -m base
git -C "$strict_repo" checkout --quiet -b feature/x
git -C "$strict_repo" -c core.hooksPath=/dev/null -c user.name=T -c user.email=t@example.com \
  commit --quiet --allow-empty -m unmerged
git -C "$strict_repo" checkout --quiet main
printf '%s\n' '{"schemaVersion":1,"irreversiblePolicy":"deny"}' >"$strict_repo/.llmctx.json"
printf '%s\n' '{"schemaVersion":1,"irreversiblePolicy":"off"}' >"$repo/.llmctx.json"
strict_action="git --git-dir=$strict_repo/.git branch -D feature/x"
want deny "literal Git directory uses target policy" "$repo" "$strict_action"
want deny "condition keeps Git directory target policy" "$repo" "if $strict_action; then echo ok; fi"
want deny "wrapper keeps Git directory target policy" "$repo" "op run -- $strict_action"
want deny "continued Git directory uses target policy" "$repo" "$(printf 'git \\\n --git-dir=%s/.git branch -D feature/x' "$strict_repo")"
want deny "negated condition keeps target policy" "$repo" "if ! $strict_action; then echo ok; fi"
want deny "while keeps target policy" "$repo" "while $strict_action; do break; done"
want deny "until keeps target policy" "$repo" "until $strict_action; do break; done"
want deny "conditional GIT_DIR keeps target policy" "$repo" "if GIT_DIR=$strict_repo/.git git branch -D feature/x; then echo ok; fi"
want deny "wrapped GIT_DIR keeps target policy" "$repo" "op run -- env GIT_DIR=$strict_repo/.git git branch -D feature/x"
want deny "continued -C keeps target policy" "$repo" "$(printf 'git \\\n -C %s branch -D feature/x' "$strict_repo")"
want allow "a read in the strict target remains a read" "$repo" "op run -- git --git-dir=$strict_repo/.git status"
# Literal quote and escape spelling must not switch back to session policy.
want deny "quoted Git keeps target policy" "$repo" "if \"git\" --git-dir=$strict_repo/.git reset --hard HEAD; then echo ok; fi"
want deny "escaped Git keeps target policy" "$repo" "op run -- \\git --git-dir=$strict_repo/.git reset --hard HEAD"
want deny "quoted wrapper words keep target policy" "$repo" "\"op\" \"run\" \"--\" git --git-dir=$strict_repo/.git reset --hard HEAD"
want deny "quoted option word keeps target policy" "$repo" "op run -- git \"--git-dir=$strict_repo/.git\" reset --hard HEAD"
# Under deny the cannot-tell rule refuses, an unquoted mention included, as the
# outward gate does under its own deny; quoting the text avoids it (#413).
want deny "under deny an unquoted mention is refused" "$strict_repo" "echo $RH HEAD~1"
want allow "under deny a quoted mention is text" "$strict_repo" "echo \"$RH HEAD~1\""
want deny "quoted environment wrapper keeps target policy" "$repo" "op run -- \"env\" GIT_DIR=$strict_repo/.git \"git\" reset --hard HEAD"
want deny "quoted -C invocation keeps target policy" "$repo" "op run -- \"git\" \"-C\" \"$strict_repo\" reset --hard HEAD"
want allow "quoted Git read remains a read" "$repo" "op run -- \"git\" \"--git-dir=$strict_repo/.git\" status"
want allow "quoted command text remains data" "$repo" "printf '%s' 'op run -- \"git\" --git-dir=$strict_repo/.git reset --hard HEAD'"
# Only the hook JSON sees action strings; the fixture commands below are reads.
# Both Git-directory forms must preserve dollars that are literal in quotes.
for literal_repo in "$tmp/strict\$'quoted" "$tmp/strict\$"; do
  git init --quiet "$literal_repo"
  printf '%s\n' '{"schemaVersion":1,"irreversiblePolicy":"deny"}' >"$literal_repo/.llmctx.json"
  want deny "double-quoted dollar option keeps target policy" "$repo" "git --git-dir=\"$literal_repo\"/.git reset --hard HEAD"
  want deny "double-quoted dollar environment keeps target policy" "$repo" "GIT_DIR=\"$literal_repo\"/.git git reset --hard HEAD"
  want allow "double-quoted dollar option read remains a read" "$repo" "git --git-dir=\"$literal_repo\"/.git status"
  want allow "double-quoted dollar environment read remains a read" "$repo" "GIT_DIR=\"$literal_repo\"/.git git status"
done
git -C "$strict_repo" show-ref --verify --quiet refs/heads/feature/x ||
  fail "hook inputs changed the fixture branch"
rm -f "$repo/.llmctx.json"

# ======================= MUST NOT FIRE =======================
# Ordinary work. Each of these firing is what would get the hook removed.
want allow "plain push" "$repo" "git"" push origin feature/x"
want allow "plain commit" "$repo" "git"" commit -m x"
want allow "soft reset" "$repo" "git"" reset --soft HEAD~1"
want allow "plain reset" "$repo" "git"" reset HEAD~1"
want allow "safe branch delete" "$repo" "git"" branch -d feature/x"
want allow "branch list" "$repo" "git"" branch -a"
want allow "rebase is not matched" "$repo" "git"" rebase main"
want allow "amend is not matched" "$repo" "git"" commit --amend --no-edit"
want allow "rm -rf inside repo" "$repo" "rm -rf $repo/node_modules"
want allow "rm -rf relative inside" "$repo" "rm -rf node_modules"
want allow "rm -rf sub inside" "$repo" "rm -rf sub/dist"
want allow "rm single file" "$repo" "rm $tmp/outside/f"
want allow "non-recursive rm -f" "$repo" "rm -f $tmp/outside/f"

# The flag must be a word, not a substring of an argument.
want allow "branch named -force" "$repo" "git"" push origin feature/force-rework"
want allow "message mentioning it" "$repo" "git"" commit -m 'no --force here'"

# The verb must be git's, not a quoted mention inside another command.
want allow "echoing the command" "$repo" "echo '$PF origin main'"
want allow "grepping for it" "$repo" "grep -r 'reset --hard' ."

# A force push inside a command substitution still pushes. The first version
# allowed this on the grounds that a subshell isolates the outer command — true
# of its working directory and variables, false of its side effects — and
# pinned the bypass as a must-allow case. Retired deliberately, not quietly.
want ask "force push in \$( )" "$repo" "echo \"\$($PF origin main)\""
want ask "force push in backticks" "$repo" "echo \`$PF origin main\`"

# Prefixes a shell allows in front of the verb (review of PR #77, finding 1).
want ask "sudo rm -rf /" "$repo" "sudo rm -rf /"
want ask "/bin/rm -rf /" "$repo" "/bin/rm -rf /"
want ask "sudo force push" "$repo" "sudo $PF origin main"
want ask "env prefix" "$repo" "env GIT_TRACE=1 $PF origin main"
want ask "assignment prefix" "$repo" "GIT_TRACE=1 $PF origin main"
want ask "command prefix" "$repo" "command rm -rf $tmp/outside"
want ask "/bin/rm outside repo" "$repo" "/bin/rm -rf $tmp/outside"
want allow "/bin/rm inside repo" "$repo" "/bin/rm -rf $repo/node_modules"

# The second review's bypasses: a prefix flag with a separate value, a shell
# keyword or brace in front of the verb, a quote glued to the path, another
# user's home, and --prune.
want ask "sudo -u root" "$repo" "sudo -u root rm -rf /"
want ask "sudo -n -u root force push" "$repo" "sudo -n -u root $PF origin main"
want ask "brace group" "$repo" "{ $PF origin main; }"
want ask "if/then" "$repo" "if true; then $PF origin main; fi"
want ask "for/do" "$repo" "for r in a; do $PF \$r main; done"
want ask "negated" "$repo" "! $PF origin main"
want ask "case arm" "$repo" "case x in a) $PF origin main;; esac"
want ask "quote before the slash" "$repo" 'rm -rf "$HOME"/'
want ask "quoted root" "$repo" "rm -rf '/'"
want ask "another user's home" "$repo" "rm -rf ~root" # a user that exists; ~someone is a literal directory
want ask "push --prune" "$repo" "git"" push --prune origin"
# Git takes any unique prefix of a long option as that option, and a later
# --no-dry-run cancels a dry run (#545). Measured with git 2.98.0.
want ask "abbreviated --delete" "$repo" "git"" push --del origin feature/x"
want ask "abbreviated --force-with-lease" "$repo" "git"" push --force-w origin main"
want ask "abbreviated --force-if-includes" "$repo" "git"" push --force-i origin main"
want ask "abbreviated --mirror" "$repo" "git"" push --mir origin"
want ask "abbreviated --prune" "$repo" "git"" push --pru origin"
want ask "a dry run cancelled by --no-dry-run" "$repo" "git"" push --dry-run --no-dry-run --force origin main"
want ask "-n cancelled by --no-dry-run" "$repo" "git"" push -n --no-dry-run --force origin main"
want ask "a dry run cancelled by an abbreviated --no-dry-run" "$repo" "git"" push --dry-run --no-dr --force origin main"
want allow "an abbreviated --dry-run" "$repo" "git"" push --dr --force origin main"
want allow "a dry run after --no-dry-run" "$repo" "git"" push --no-dry-run --dry-run --force origin main"
want allow "a keyword inside an argument" "$repo" "git"" commit -m 'then do it'"
# ${HOME} is expanded like $HOME, and the braces are not statement separators:
# $tmp/home/../repo is the test repository, so this resolves inside it.
want allow "braces inside a path" "$repo" 'rm -rf ${HOME}/../repo/node_modules'
want ask "braces, outside" "$repo" 'rm -rf ${HOME}/Documents'
# Handed to another interpreter: the header names this as the stated limit.
want allow "eval is not evaluated" "$repo" "eval '$PF origin main'"
want allow "bash -c is not evaluated" "$repo" "bash -c '$PF origin main'"

# The third review's bypasses.
want ask "nice prefix" "$repo" "nice -n 5 rm -rf /"
want ask "time prefix" "$repo" "time rm -rf /"
want ask "timeout prefix" "$repo" "timeout 30 rm -rf /"
want ask "doas prefix" "$repo" "doas $PF origin main"
want ask "escaped verb" "$repo" "\\$PF origin main"
# An escaped space joins one command word; it does not separate git and push.
# Only printf sees these arguments; the action below is data sent to the gate.
verb_words="$(printf '<%s>' git\ push)"
[[ "$verb_words" == '<git push>' ]] || fail "escaped command-word space: $verb_words"
want allow "escaped space keeps one command word" "$repo" "git\\ push --force origin main"
want ask "quoted verb" "$repo" "\"git\" push --force origin main"
want ask "single-quoted verb" "$repo" "'git' push --force origin main"
want ask "push --mirror" "$repo" "git"" push --mirror origin"
want ask "branch -M" "$repo" "git"" branch -M main"
want ask "branch --force move" "$repo" "git"" branch --force main HEAD~5"
want ask "branch -f move" "$repo" "git"" branch -f main HEAD~5"
want ask "update-ref -d" "$repo" "git"" update-ref -d refs/heads/main"
want ask "reflog expire now" "$repo" "git"" reflog expire --expire=now --all"
want ask "gc prune now" "$repo" "git"" gc --prune=now"
want allow "branch -m rename" "$repo" "git"" branch -m old new"
want allow "plain gc" "$repo" "git"" gc"
want allow "plain reflog expire" "$repo" "git"" reflog expire"
want allow "update-ref set" "$repo" "git"" update-ref refs/heads/x HEAD"
# A target built from a variable or a substitution is not judged either way:
# the hook never evaluates shell, and the first version resolved the literal
# text against the repository and called "$(pwd)/../.." inside it.
want allow "variable target" "$repo" 'rm -rf "$BUILD_DIR"'
want allow "substitution target" "$repo" 'rm -rf "$(pwd)/../.."'
want allow "variable verb is a stated limit" "$repo" "g=git; \$g push --force origin main"
# A directory literally named ~something, inside the repository, is not a home.
mkdir -p "$repo/~literal-dir"
want allow "a literal ~ directory" "$repo" "rm -rf '~literal-dir'"
want allow "a literal ~ directory, unquoted path" "$repo" "rm -rf ~literal-dir-that-is-no-user"

# The fourth review: false positives on ordinary work, which is the class
# that gets a guard switched off.
git -C "$repo" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
git -C "$repo" worktree add -q "$tmp/sibling-wt" -b feature/sibling
mkdir -p "$tmp/sibling-wt/node_modules" "$HOME/.cache/pip" "$scratch_root/build"
want allow "a sibling worktree of the same repository" "$repo" "rm -rf $tmp/sibling-wt/node_modules"
want allow "a sibling worktree, relative" "$repo" "rm -rf ../sibling-wt/node_modules"
want allow "under TMPDIR" "$repo" "rm -rf $scratch_root/build"
want allow "under ~/.cache" "$repo" "rm -rf ~/.cache/pip"
want allow "under \$HOME/.cache" "$repo" 'rm -rf $HOME/.cache/pip'
want ask "a home subpath that is not scratch" "$repo" "rm -rf ~/Documents"
want ask "\$HOME/<subpath> is known by name" "$repo" 'rm -rf $HOME/Documents'
want ask "a scratch ROOT itself" "$repo" "rm -rf $scratch_root"
want allow "a heredoc body mentioning a force push" "$repo" "cat > notes.md <<'EOF'
$PF origin main
EOF"
want allow "an indented heredoc body" "$repo" "cat > notes.md <<-EOF
	rm -rf /
	EOF"
want ask "a force push AFTER a heredoc" "$repo" "cat > notes.md <<'EOF'
hello
EOF
$PF origin main"
# A body a shell reads is commands, not data (#181).
want ask "a force push in a heredoc fed to bash" "$repo" "bash <<'EOF'
$PF origin main
EOF"
want ask "a force push in a heredoc piped to sh" "$repo" "cat <<'EOF' | sh
$PF origin main
EOF"
want ask "a force push in a heredoc read by sudo -iu" "$repo" "sudo -iu deploy <<'EOF'
$PF origin main
EOF"
want ask "a force push in a heredoc read by . inside braces" "$repo" "{ . /dev/stdin; } <<'EOF'
$PF origin main
EOF"
want ask "a force push in a heredoc read by an escaped ." "$repo" "\\. /dev/stdin <<'EOF'
$PF origin main
EOF"
want ask "a force push after \$[ ] arithmetic" "$repo" "echo \$[1<< true ]
$PF origin main
true"

# Text that only LOOKS like a heredoc (#190). Each of these used to open a body
# that never closed, so every later line went unjudged.
want ask "after a here-string" "$repo" "cat <<<foo
$PF origin main"
want ask "after a quoted here-string" "$repo" "cat <<<\"foo\"
$PF origin main"
want ask "after a bit shift" "$repo" "x=\$((1 << n))
$PF origin main"
want ask "after quoted text naming a heredoc" "$repo" "echo \"use <<EOF here\"
$PF origin main"
want ask "after a comment naming a heredoc" "$repo" "# don't use <<EOF here
$PF origin main"
want ask "after a delimiter that is not one identifier" "$repo" "cat <<'END-A'
x
END-A
$PF origin main"
want ask "an unclosed heredoc" "$repo" "cat <<EOF
$PF origin main"
# A lookalike must not borrow the closing line of a real heredoc further down.
want ask "between quoted text and a real heredoc" "$repo" "grep -n '<<EOF' notes.md
$PF origin main
cat > notes.md <<EOF
x
EOF"
want ask "between a here-string and a real heredoc" "$repo" "cat <<<EOF
$PF origin main
cat > notes.md <<EOF
x
EOF"
want ask "after two heredocs on one line" "$repo" "cat <<A <<B
x
A
y
B
$PF origin main"
want ask "on the continued line that opens a heredoc" "$repo" "cat <<EOF && \\
$PF origin main
x
EOF"
want ask "after a quote that spans the line opening a heredoc" "$repo" "cat > f <<EOF && echo \"subject

body\" && $PF origin main
notes
EOF"
want ask "after a substitution that spans the line opening a heredoc" "$repo" "cat > f <<EOF && git commit -m \"\$(cat <<'MSG'
subject
MSG
)\" && $PF origin main
notes
EOF"
want ask "after backticks that span the line opening a heredoc" "$repo" "cat > f <<EOF && echo \`
true\` && $PF origin main
notes
EOF"
want ask "after a heredoc whose substitution closes on its own line" "$repo" "x=\$(cat <<EOF)
$PF origin main
EOF"
want ask "after EOF) with another heredoc further down" "$repo" "git commit -m \"\$(cat <<'EOF'
subject
EOF)\" && $PF origin main
gh pr create --body \"\$(cat <<'EOF'
body
EOF
)\""
want ask "after a quote inside \${…} and quoted text naming a heredoc" "$repo" "x=\"\${y//\"'\"/}\"
echo '<<EOF'
$PF origin main
cat > notes.md <<EOF
x
EOF"
want ask "after EOF ) with another heredoc further down" "$repo" "git commit -m \"\$(cat <<'EOF'
subject
EOF )\" && $PF origin main
gh pr create --body \"\$(cat <<'EOF'
body
EOF
)\""
want ask "after a double quote inside \${…} and quoted text naming a heredoc" "$repo" "x=\"\${y//'\"'/}\"
echo \"\${x}\" | awk '{print \$1}'
echo \"use <<EOF\"
$PF origin main
cat > notes.md <<EOF
x
EOF"
want ask "after the first of two heredocs in one substitution" "$repo" "echo \"\$(cat <<A - <<B
one
A)\"; $PF origin main
two
B"
# ...and real bodies stay data, in the shapes agents write.
want allow "a commit message from a heredoc" "$repo" "git commit -m \"\$(cat <<'EOF'
Don't run $PF
$PF origin main
EOF
)\""
want allow "a pull request body with a code block" "$repo" "gh pr create --body \"\$(cat <<'EOF'
run(
    args,
)
$PF origin main
EOF
)\""
want allow "a hyphenated delimiter's body" "$repo" "cat > notes.md <<'END-A'
$PF origin main
END-A"
want allow "both bodies of two heredocs" "$repo" "cat <<A <<B
$PF origin main
A
$PF origin main
B"
want allow "a body after a quoted apostrophe" "$repo" "echo \"don't\" && cat > notes.md <<EOF
$PF origin main
EOF"
want allow "dry-run force push" "$repo" "git"" push --dry-run --force origin main"
want allow "dry-run -n force push" "$repo" "git"" push -n -f origin main"
want ask "a variable after a dash is not known to be -n" "$repo" "git"" push --force origin main -\$n"
want ask "as above, braced" "$repo" "git"" push --force origin main -\${n}"

# Flag spellings git accepts (finding 3).
want ask "clustered -fu" "$repo" "git"" push -fu origin main"
want ask "clustered -uf" "$repo" "git"" push -uf origin main"
want ask "+refspec" "$repo" "git"" push origin +main"
want ask "clustered -fd" "$repo" "git"" push -fd origin feature/x"
want ask "--force --delete on branch" "$repo" "git"" branch --force --delete feature/x"
want ask "--delete --force on branch" "$repo" "git"" branch --delete --force feature/x"
want ask "-d -f on branch" "$repo" "git"" branch -d -f feature/x"

# git's global options between `git` and the subcommand (finding 6) -- the
# fragment lib/target.sh defines for both hooks, so `-C <dir>` is a spelling
# the gate sees and not only a scope the resolver understands.
want ask "-C then force push" "$repo" "git"" -C $repo push --force origin main"
want ask "--no-pager then hard reset" "$repo" "git"" --no-pager reset --hard HEAD~3"
want ask "-c then force push" "$repo" "git"" -c core.pager=cat push --force origin main"
want ask "-P then -f" "$repo" "git"" -P push -f origin main"
want ask "--git-dir= then filter-repo" "$repo" "git"" --git-dir=$repo/.git filter-repo --force"
want allow "-C then plain push" "$repo" "git"" -C $repo push origin feature/x"
want allow "--no-pager then log" "$repo" "git"" --no-pager log --oneline"

# A remote-tracking ref is undone by `git fetch` (finding 7).
want allow "-rd is recoverable" "$repo" "git"" branch -rd origin/stale"
want allow "-r -d is recoverable" "$repo" "git"" branch -r -d origin/stale"
want allow "-rD is recoverable" "$repo" "git"" branch -rD origin/stale"

# Trailing slash spellings of root and home (finding 5).
want ask "rm -rf ~/" "$repo" "rm -rf ~/"
want ask "rm -rf //" "$repo" "rm -rf //"
want ask "rm -rf /." "$repo" "rm -rf /."
want ask "rm -rf /.. " "$repo" "rm -rf /.."
want ask "rm -rf \$HOME/" "$repo" 'rm -rf "$HOME/"'
want ask "rm -rf ~/ with no repo" "$outside_repo" "rm -rf ~/"

# Outside a repository only the catastrophic targets are judged — the stated
# limit in the hook's header.
want allow "rm -r in a plain dir" "$outside_repo" "rm -rf $tmp/outside"
want ask "rm -rf / with no repo" "$outside_repo" "rm -rf /"

# Not Bash at all. An Edit or a Write cannot force-push, so the hook has no
# opinion and prints nothing.
got="$(jq -nc --arg d "$repo" '{tool_name: "Edit", cwd: $d, tool_input: {file_path: "/x"}}' |
  bash "$HOOK" 2>/dev/null || true)"
[[ -z "${got//[[:space:]]/}" ]] || fail "an Edit must not be judged, got: $got"

# ======================= THE LADDER =======================
git config --global llmctx.irreversiblePolicy deny
want deny "global deny applies" "$repo" "$PF origin main"
want deny "deny applies to a negated condition" "$repo" "if ! $PF origin main; then echo failed; fi"
want deny "deny applies behind op run" "$repo" "op run -- $PF origin main"
git config --global llmctx.irreversiblePolicy off
want allow "global off applies" "$repo" "$PF origin main"

# remind is honestly degraded to ask: reminding once and then allowing every
# destructive command that follows protects nothing.
git config --global llmctx.irreversiblePolicy remind
want ask "remind behaves as ask" "$repo" "$PF origin main"
# ...and unlike the branch gate's remind, it fires EVERY time rather than once.
want ask "remind fires again" "$repo" "$PF origin main"
git config --global --unset llmctx.irreversiblePolicy

# Repo-local git config outranks global.
git config --global llmctx.irreversiblePolicy deny
git -C "$repo" config llmctx.irreversiblePolicy ask
want ask "repo-local outranks global" "$repo" "$PF origin main"
git -C "$repo" config --unset llmctx.irreversiblePolicy
git config --global --unset llmctx.irreversiblePolicy

# Committed policy is read.
cat >"$repo/.llmctx.json" <<'JSON'
{"schemaVersion": 1, "profile": "personal", "irreversiblePolicy": "deny"}
JSON
want deny "committed policy is read" "$repo" "$PF origin main"
want deny "committed policy is read from a subdirectory" "$repo/sub" "$PF origin main"

# Every configurable tier uses the same diagnostic fallback; reads stay reads.
for source in git-local repo-policy git-global; do
  rm -f "$repo/.llmctx.json"
  case "$source" in
    git-local) git -C "$repo" config llmctx.irreversiblePolicy sometimes ;;
    repo-policy) printf '%s\n' '{"schemaVersion":1,"irreversiblePolicy":"sometimes"}' >"$repo/.llmctx.json" ;;
    git-global) git config --global llmctx.irreversiblePolicy sometimes ;;
  esac
  want ask "invalid $source policy asks" "$repo" "$PF origin main"
  want allow "invalid $source policy does not prompt for reads" "$repo" 'git status'
  invalid_reason="$(payload "$repo" "$PF origin main" | TMPDIR="$scratch_root" bash "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
  [[ "$invalid_reason" == *sometimes* && "$invalid_reason" == *"$source"* ]] ||
    fail "invalid $source policy reason omitted its value or source: $invalid_reason"
  [[ "$source" != git-local ]] || git -C "$repo" config --unset llmctx.irreversiblePolicy
done
# A valid higher tier still wins over the invalid global value.
git -C "$repo" config llmctx.irreversiblePolicy off
want allow "valid local off overrides invalid global policy" "$repo" "$PF origin main"
git -C "$repo" config llmctx.irreversiblePolicy deny
want deny "valid local deny overrides invalid global policy" "$repo" "$PF origin main"
git -C "$repo" config --unset llmctx.irreversiblePolicy
git config --global --unset llmctx.irreversiblePolicy

# Explicit invalid committed values must not fall through to a global off.
# null still means unset, so it retains that lower-priority value.
git config --global llmctx.irreversiblePolicy off
for encoded_value in false '""' null; do
  printf '{"schemaVersion":1,"irreversiblePolicy":%s}\n' "$encoded_value" >"$repo/.llmctx.json"
  expected=ask
  [[ "$encoded_value" != null ]] || expected=allow
  want "$expected" "committed $encoded_value preserves explicit-value precedence" "$repo" "$PF origin main"
  if [[ "$encoded_value" != null ]]; then
    invalid_reason="$(payload "$repo" "$PF origin main" | TMPDIR="$scratch_root" bash "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
    [[ "$invalid_reason" == *"$encoded_value"* && "$invalid_reason" == *repo-policy* ]] ||
      fail "committed $encoded_value reason omitted its value or source: $invalid_reason"
  fi
done
rm -f "$repo/.llmctx.json"
git config --global --unset llmctx.irreversiblePolicy

# A genuinely missing tool still fails open before attempting policy parsing.
mkdir -p "$tmp/no-jq"
payload "$repo" "$PF origin main" >"$tmp/no-jq-input.json"
without_jq="$(PATH="$tmp/no-jq" "$BASH" "$HOOK" <"$tmp/no-jq-input.json")"
[[ -z "$without_jq" ]] || fail "missing jq no longer fails open"

# ...but a typo in an UNRELATED key does not switch this gate off (finding 4).
# llmctx_policy_resolve validates every key and returns 1 on a bad
# branchPolicy; this hook resolves its own key on its own.
cat >"$repo/.llmctx.json" <<'JSON'
{"schemaVersion": 1, "branchPolicy": "stirct"}
JSON
want ask "a typo in branchPolicy does not disable this gate" "$repo" "$PF origin main"
cat >"$repo/.llmctx.json" <<'JSON'
{"schemaVersion": 1, "branchPolicy": "stirct", "irreversiblePolicy": "deny"}
JSON
want deny "a typo in branchPolicy does not hide an explicit deny" "$repo" "$PF origin main"
rm -f "$repo/.llmctx.json"

# The default is `ask` for BOTH profiles, deliberately unlike branchPolicy,
# which derives its default from the profile.
for prof in personal client; do
  printf '{"schemaVersion": 1, "profile": "%s"}\n' "$prof" >"$repo/.llmctx.json"
  want ask "default is ask under profile=$prof" "$repo" "$PF origin main"
done
rm -f "$repo/.llmctx.json"

# ======================= THE PAYLOAD =======================
out="$(payload "$repo" "$PF origin main" | bash "$HOOK")"
printf '%s' "$out" | jq -e '.hookSpecificOutput.hookEventName == "PreToolUse"' >/dev/null ||
  fail "the hook event name is wrong"
reason="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
grep -q 'force push' <<<"$reason" || fail "the reason does not name the finding"
grep -q 'irreversiblePolicy = ask (source: built-in)' <<<"$reason" ||
  fail "the reason does not report the policy and its source: $reason"
grep -q "$repo" <<<"$reason" || fail "the reason does not name the repository"

# The hook never exits non-zero, whatever it decides — a guard that returns a
# failure wedges the tool call instead of answering it.
st=0
payload "$repo" "$PF origin main" | bash "$HOOK" >/dev/null || st=$?
[[ "$st" -eq 0 ]] || fail "the hook exited $st when denying"

# ...and anything unexpected allows rather than erroring -- and says nothing
# on stderr either: jq's own parse error used to leak before the ERR trap ran.
for bad in 'not json at all' '' '{' '{"tool_name":"Bash"}' '{"tool_name":"Bash","tool_input":{}}'; do
  st=0
  out="$(printf '%s' "$bad" | bash "$HOOK" 2>"$tmp/bad.err")" || st=$?
  [[ "$st" -eq 0 ]] || fail "the hook exited $st on payload: $bad"
  [[ -z "${out//[[:space:]]/}" ]] || fail "did not fail open on payload: $bad"
  [[ ! -s "$tmp/bad.err" ]] || fail "wrote to stderr on payload '$bad': $(cat "$tmp/bad.err")"
done

echo "irreversible policy tests: passed"
