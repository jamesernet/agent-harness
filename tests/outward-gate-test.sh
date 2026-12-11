#!/usr/bin/env bash
set -euo pipefail

# bin/claude-hooks/outward-gate.sh — the gate on `git push` and `gh` writes
# (ADR-004, #89). Driven through its real stdin contract, like the other gates.
#
# Three kinds of case, and the third is as much the contract as the first two:
# a covered command with no grant asks, the same command with the matching
# grant is silent, and a command the gate does not cover is silent whatever is
# granted. The gate runs before every Bash call.
#
# The hook must run under macOS /bin/bash 3.2 as well as a modern bash, so on a
# machine that has both this file runs twice: once with the bash on PATH and
# once with /bin/bash.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOK="$SRC/bin/claude-hooks/outward-gate.sh"
GATE_BASH="${GATE_BASH:-bash}"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-outward-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/home/.gitconfig"
export GIT_CONFIG_NOSYSTEM=1
unset GH_REPO GH_HOST GIT_DIR GIT_WORK_TREE
mkdir -p "$HOME"
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "outward-gate test failed ($("$GATE_BASH" -c 'echo "bash $BASH_VERSION"')): $*" >&2
  exit 1
}

B="feature/x" # the branch every grant in this file is written for
repo="$tmp/repo"
git init --quiet "$repo"
git -C "$repo" symbolic-ref HEAD "refs/heads/$B"
git -C "$repo" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
mkdir -p "$repo/sub"

plain="$tmp/plain" # a directory that is not a git repository
mkdir -p "$plain"

payload() { # <cwd> <command>
  jq -nc --arg c "$2" --arg d "$1" \
    '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}'
}

# Empty output is the allow case: the hook prints nothing when it has no
# opinion. Its stderr is kept, because a hook that is silent on stdout and
# noisy on stderr is still noise before every command.
run_hook() { # <payload> -> allow|ask|deny
  local out
  out="$(printf '%s' "$1" | "$GATE_BASH" "$HOOK" 2>"$tmp/stderr" || echo "exit:$?")"
  [[ ! -s "$tmp/stderr" ]] || fail "the hook wrote to stderr: $(cat "$tmp/stderr")  [payload: $1]"
  if [[ -z "${out//[[:space:]]/}" ]]; then
    echo allow
    return
  fi
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision' 2>/dev/null || echo "unreadable:$out"
}

want() { # <expected> <description> <cwd> <command>
  local got
  got="$(run_hook "$(payload "$3" "$4")")"
  [[ "$got" == "$1" ]] || fail "$2: expected $1, got $got  [cmd: $4]"
}

grant() { # <value>...
  local v
  for v in "$@"; do
    git -C "$repo" config --add "branch.$B.llmctxGrant" "$v"
  done
}

no_grants() {
  git -C "$repo" config --unset-all "branch.$B.llmctxGrant" 2>/dev/null || true
}

# Literals are split so that an agent can edit this file, or run a command that
# quotes it, without a gate matching the test's own source.
P="git"" push"

# ============================ git push ============================
# The default policy is `ask`, from the built-in, with nothing configured.
no_grants
want ask "push, no grant" "$repo" "$P"
want ask "push with a remote and the branch, no grant" "$repo" "$P -u origin $B"

grant push
want allow "bare push, granted" "$repo" "$P"
want allow "push to a remote, granted" "$repo" "$P origin"
want allow "push naming the branch" "$repo" "$P origin $B"
want allow "push -u" "$repo" "$P -u origin $B"
want allow "push --set-upstream" "$repo" "$P --set-upstream origin $B"
want allow "push HEAD" "$repo" "$P origin HEAD"
want allow "push HEAD:branch" "$repo" "$P origin HEAD:$B"
want allow "push branch:branch" "$repo" "$P origin $B:$B"
want allow "push the full ref" "$repo" "$P origin refs/heads/$B"
want allow "push HEAD to the full ref" "$repo" "$P origin HEAD:refs/heads/$B"
want allow "push with quiet and verbose flags" "$repo" "$P -q --verbose origin $B"
want allow "push with a clustered -uq" "$repo" "$P -uq origin $B"
want allow "push with its output piped" "$repo" "$P -u origin $B 2>&1 | tail -5"
want allow "push with its output discarded" "$repo" "$P origin $B >/dev/null 2>&1"
want allow "push from a subdirectory" "$repo/sub" "$P origin $B"
want allow "push after a commit" "$repo" "git commit -m 'a message' && $P origin $B"
want allow "cd into the repository, then push" "$plain" "cd $repo && $P origin $B"
want allow "git -C names the repository" "$plain" "git -C $repo push origin $B"
want allow "a quoted branch" "$repo" "$P origin \"$B\""

# The grant is for this branch's own ref and nothing else.
want ask "another branch" "$repo" "$P origin main"
want ask "this branch onto another" "$repo" "$P origin $B:main"
want ask "HEAD onto another branch" "$repo" "$P origin HEAD:main"
want ask "another branch beside this one" "$repo" "$P origin $B main"
want ask "a tag" "$repo" "$P origin v1.0.0"
want ask "all branches" "$repo" "$P --all origin"
want ask "tags" "$repo" "$P --tags origin"
want ask "mirror" "$repo" "$P --mirror origin"
want ask "a delete" "$repo" "$P origin --delete $B"
want ask "a colon delete" "$repo" "$P origin :$B"
# A forced push is never covered by `push`; the irreversible-action gate has
# its own opinion of it, and this gate still wants an answer.
want ask "--force" "$repo" "$P --force origin $B"
want ask "-f" "$repo" "$P -f origin $B"
want ask "clustered -fu" "$repo" "$P -fu origin $B"
want ask "clustered -uf" "$repo" "$P -uf origin $B"
want ask "--force-with-lease" "$repo" "$P --force-with-lease origin $B"
want ask "+refspec" "$repo" "$P origin +$B"
want ask "+refspec with a destination" "$repo" "$P origin +HEAD:$B"
# An unparsed refspec asks: a variable, a substitution, a glob.
want ask "a variable refspec" "$repo" "$P origin \$BRANCH"
want ask "a quoted variable refspec" "$repo" "$P origin \"\$BRANCH\""
want ask "a substitution refspec" "$repo" "$P origin \$(git branch --show-current)"
want ask "a backtick refspec" "$repo" "$P origin \`git branch --show-current\`"
want ask "a glob refspec" "$repo" "$P origin 'refs/heads/*'"
want ask "an unquoted glob refspec" "$repo" "$P origin refs/heads/*"
want ask "a brace refspec" "$repo" "$P origin {$B,main}"
want ask "a variable holding the arguments" "$repo" "$P \$ARGS"
want ask "a flag the gate does not know" "$repo" "$P --push-option=ci.skip origin $B"
want ask "--repo names the remote another way" "$repo" "$P --repo=elsewhere $B"

# Spellings a shell allows in front of the verb, and git's own options: each
# is still a push, covered when it is this branch's and asked about when not.
want allow "sudo" "$repo" "sudo $P origin $B"
want ask "sudo, another branch" "$repo" "sudo $P origin main"
want ask "sudo -u root, another branch" "$repo" "sudo -u root $P origin main"
want ask "a leading path" "$repo" "/usr/bin/$P origin main"
want allow "a leading path, this branch" "$repo" "/usr/bin/$P origin $B"
want ask "env prefix" "$repo" "env GIT_TRACE=1 $P origin main"
want ask "assignment prefix" "$repo" "GIT_TRACE=1 $P origin main"
want allow "assignment prefix, this branch" "$repo" "GIT_TRACE=1 $P origin $B"
want ask "command prefix" "$repo" "command $P origin main"
want ask "timeout prefix" "$repo" "timeout 30 $P origin main"
want ask "--no-pager" "$repo" "git --no-pager push origin main"
want allow "--no-pager, this branch" "$repo" "git --no-pager push origin $B"
want ask "-C, another branch" "$plain" "git -C $repo push origin main"
want ask "quoted verb" "$repo" "\"git\" push origin main"
want ask "single-quoted subcommand" "$repo" "git 'push' origin main"
want ask "quotes inside the subcommand" "$repo" "git pu\"s\"h origin main"
want ask "escaped verb" "$repo" "\\git push origin main"
want ask "escaped letter in the subcommand" "$repo" "git pu\\sh origin main"
want ask "upper-case verb" "$repo" "GIT push origin main"
want ask "a continued line" "$repo" "git \\
  push \\
  origin main"
want allow "a continued line, this branch" "$repo" "git push \\
  -u origin \\
  $B"
want ask "after &&" "$repo" "git fetch && $P origin main"
want ask "after ;" "$repo" "echo hi; $P origin main"
want ask "after a newline" "$repo" "echo hi
$P origin main"
want ask "in a subshell" "$repo" "(cd . && $P origin main)"
want ask "in a brace group" "$repo" "{ $P origin main; }"
want ask "in \$( )" "$repo" "echo \"\$($P origin main)\""
want ask "in backticks" "$repo" "echo \`$P origin main\`"
want ask "if condition" "$repo" "if $P origin main; then echo ok; fi"
want ask "then branch" "$repo" "if true; then $P origin main; fi"
want ask "negated" "$repo" "! $P origin main"
want ask "backgrounded" "$repo" "$P origin main &"
# A -c option can change what a bare push pushes, so it is not read past.
want ask "-c before push" "$repo" "git -c push.default=upstream push"
want ask "config through the environment" "$repo" "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream $P"

# A bare push goes where git config sends it. Where that is not certainly this
# branch's own ref, the grant does not cover it.
git -C "$repo" config push.default upstream
want ask "bare push under push.default=upstream" "$repo" "$P"
want allow "an explicit refspec is not affected by push.default" "$repo" "$P origin $B"
git -C "$repo" config push.default matching
want ask "bare push under push.default=matching" "$repo" "$P origin"
git -C "$repo" config push.default current
want allow "bare push under push.default=current" "$repo" "$P"
git -C "$repo" config --unset push.default
git -C "$repo" config remote.origin.url https://example.invalid/r.git
git -C "$repo" config remote.origin.push 'refs/heads/*:refs/heads/*'
want ask "bare push with a push refspec on the remote" "$repo" "$P"
git -C "$repo" config --unset remote.origin.push
git -C "$repo" config remote.origin.mirror true
want ask "bare push to a mirror remote" "$repo" "$P"
git -C "$repo" config --unset remote.origin.mirror
want allow "bare push, config back to the default" "$repo" "$P"

# Which directory a push acts on is decided per statement.
other="$tmp/other"
git init --quiet "$other"
git -C "$other" symbolic-ref HEAD refs/heads/feature/y
git -C "$other" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
want ask "a repository whose branch holds no grant" "$other" "$P"
want ask "cd to another repository, then push" "$repo" "cd $other && $P"
want ask "git -C to another repository" "$repo" "git -C $other push"
want ask "another statement's -C does not lend its grant" "$other" "git -C $repo status && $P"
want ask "a later cd does not lend its grant" "$other" "$P; cd $repo"
want ask "a cd inside a subshell does not lend its grant" "$other" "(cd $repo && true); $P"
want allow "a variable assigned in the same command" "$plain" "WT=$repo; cd \"\$WT\" && $P origin $B"
want ask "a cd the gate cannot resolve" "$repo" "cd \"\$SOMEWHERE\" && $P origin $B"
want ask "pushd is not followed" "$repo" "pushd $other && $P"
want ask "outside any repository" "$plain" "$P"

# A detached HEAD has no branch, so no grant.
detached="$tmp/detached"
git init --quiet "$detached"
git -C "$detached" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
git -C "$detached" checkout -q --detach
git -C "$detached" config --add branch.HEAD.llmctxGrant push
want ask "detached HEAD" "$detached" "$P"

# ============================ the grant ============================
# A grant for another branch does not cover this one.
no_grants
git -C "$repo" config --add branch.feature/other.llmctxGrant push
want ask "a grant on another branch" "$repo" "$P origin $B"
git -C "$repo" config --unset-all branch.feature/other.llmctxGrant

# A grant in global config does not cover: the gate reads local config only.
git config --global --add "branch.$B.llmctxGrant" push
want ask "a grant in global config" "$repo" "$P origin $B"
git config --global --unset-all "branch.$B.llmctxGrant"

# ...and neither does one in a file local config includes.
git config --file "$tmp/included.gitconfig" --add "branch.$B.llmctxGrant" push
git -C "$repo" config include.path "$tmp/included.gitconfig"
want ask "a grant in an included file" "$repo" "$P origin $B"
git -C "$repo" config --unset include.path

# The key is multi-valued, and matched case-insensitively by git itself.
grant pr:new push issue:7
want allow "one of several values" "$repo" "$P origin $B"
no_grants
git -C "$repo" config --add "Branch.$B.LLMCTXGRANT" push
want allow "a grant written in another case" "$repo" "$P origin $B"
no_grants

# A malformed grant asks: a value outside the vocabulary means the key was not
# written the way the gate expects, so none of it is trusted.
grant "push pr:new"
want ask "two values in one" "$repo" "$P origin $B"
no_grants
grant all
want ask "a value outside the vocabulary" "$repo" "$P origin $B"
no_grants
grant push "pr:*"
want ask "a malformed value beside a good one" "$repo" "$P origin $B"
no_grants
grant PUSH
want ask "a value in the wrong case" "$repo" "$P origin $B"
no_grants

# An unreadable grant asks.
grant push
cp "$repo/.git/config" "$tmp/config.good"
printf '[branch "%s"\n\tllmctxGrant = push\n' "$B" >>"$repo/.git/config"
want ask "a config file git cannot parse" "$repo" "$P origin $B"
cp "$tmp/config.good" "$repo/.git/config"
chmod 000 "$repo/.git/config"
if [[ -r "$repo/.git/config" ]]; then
  echo "outward-gate test: skipped the unreadable-config case (running as a user who can read anything)" >&2
else
  want ask "a config file that cannot be read" "$repo" "$P origin $B"
fi
chmod 644 "$repo/.git/config"
want allow "the config file restored" "$repo" "$P origin $B"
no_grants

# ======================= MUST STAY SILENT =======================
# Not covered, whatever is or is not granted. Each of these asking is what
# would get the gate switched off.
want allow "status" "$repo" "git status"
want allow "commit" "$repo" "git commit -m 'push the button'"
want allow "a message naming a push" "$repo" "git commit -m 'then $P origin main'"
want allow "echoing a push" "$repo" "echo $P origin main"
want allow "grepping for a push" "$repo" "grep -rn '$P' docs"
want allow "stash push" "$repo" "git stash push -m wip"
want allow "a remote named in config" "$repo" "git config remote.pushDefault origin"
want allow "log with a pushed-looking path" "$repo" "git log -- docs/push-notes.md"
want allow "a comment naming a push" "$repo" "# $P origin main
ls"
want allow "a heredoc note naming a push" "$repo" "cat > notes.md <<'EOF'
$P origin main
EOF"
want allow "ls" "$repo" "ls -la"
want allow "handed to another shell is a stated limit" "$repo" "bash -c '$P origin main'"
want allow "eval is a stated limit" "$repo" "eval '$P origin main'"
want allow "a verb in a variable is a stated limit" "$repo" "g=git; \$g push origin main"

# ======================= both bash versions =======================
if [[ "$GATE_BASH" == bash && -x /bin/bash ]] &&
  [[ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" != "$(bash -c 'echo ${BASH_VERSINFO[0]}')" ]]; then
  GATE_BASH=/bin/bash bash "${BASH_SOURCE[0]}" >/dev/null
  echo "outward gate tests: passed under $(bash -c 'echo "bash $BASH_VERSION"') and /bin/bash $(/bin/bash -c 'echo "$BASH_VERSION"')"
else
  echo "outward gate tests: passed"
fi
