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
# machine that has both this file runs twice, side by side: once with the bash
# on PATH and once with /bin/bash.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOK="${OUTWARD_GATE_HOOK:-$SRC/bin/claude-hooks/outward-gate.sh}"
GATE_BASH="${GATE_BASH:-bash}"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-outward-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd -P)"
other_pass=""
trap '[[ -z "$other_pass" ]] || kill "$other_pass" 2>/dev/null || true; rm -rf "$tmp"' EXIT

if [[ "$GATE_BASH" == bash && -x /bin/bash ]] &&
  [[ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" != "$(bash -c 'echo ${BASH_VERSINFO[0]}')" ]]; then
  GATE_BASH=/bin/bash bash "${BASH_SOURCE[0]}" >"$tmp/other-pass.log" 2>&1 &
  other_pass=$!
fi

export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/home/.gitconfig"
export GIT_CONFIG_NOSYSTEM=1
unset GH_REPO GH_HOST GIT_DIR GIT_WORK_TREE
mkdir -p "$HOME"
: >"$GIT_CONFIG_GLOBAL"

# OUTWARD_GATE_KEEP_GOING=1 prints every failing case instead of stopping at
# the first, which is how a change is seen to be red in all the places meant.
failures=0
fail() {
  echo "outward-gate test failed ($("$GATE_BASH" -c 'echo "bash $BASH_VERSION"')): $*" >&2
  [[ -n "${OUTWARD_GATE_KEEP_GOING:-}" ]] || exit 1
  failures=$((failures + 1))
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
GH="g""h"

# A stub gh, first on PATH for the whole of this file. Before a merge the gate
# reads the pull request's comments for merge holds (#428), and no test may
# reach GitHub. The stub records each call and answers as $tmp/gh-mode says:
# the JSON in $tmp/gh-answer, a failure, text that is not JSON, nothing for
# longer than the gate waits, or its own death by SIGKILL. Where a test says
# nothing, the pull request has no comments.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/$GH" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$tmp/gh-calls"
case "\$(cat "$tmp/gh-mode")" in
  fail)
    echo "could not resolve to a PullRequest" >&2
    exit 1
    ;;
  garbage) echo "<html>not json</html>" ;;
  hang) exec sleep 20 ;;
  killed) kill -9 \$\$ ;;
  *) cat "$tmp/gh-answer" ;;
esac
EOF
chmod +x "$tmp/bin/$GH"
export PATH="$tmp/bin:$PATH"
PR_URL="https://github.com/o/r/pull/12"
# What the stub answers: the comments on pull request 12, oldest first. Each
# is given as who wrote it and its body: `me` is the account gh is signed in
# as, `owner` the repository's owner, `other` anyone else.
gh_says() { # [<me|owner|other> <body>]...
  local json i=0 mine assoc
  json="$(jq -nc --arg u "$PR_URL" '{number: 12, url: $u, comments: []}')"
  while [[ "$#" -gt 1 ]]; do
    i=$((i + 1))
    mine=false assoc=CONTRIBUTOR
    case "$1" in
      me) mine=true assoc=MEMBER ;;
      owner) assoc=OWNER ;;
    esac
    json="$(jq -c --arg b "$2" --arg u "$PR_URL#issuecomment-$i" --arg a "$assoc" --argjson m "$mine" --arg t "2026-12-18T10:00:0${i}Z" \
      '.comments += [{author: {login: "someone"}, authorAssociation: $a, viewerDidAuthor: $m, body: $b, url: $u, createdAt: $t}]' <<<"$json")"
    shift 2
  done
  printf '%s\n' "$json" >"$tmp/gh-answer"
  echo answer >"$tmp/gh-mode"
}
gh_says
: >"$tmp/gh-calls"

# Additional GitHub writes (#210), using the same item-grant contract.
want ask "a repository brace value can turn list off" "$repo" "$GH issue develop --list --repo {cli/cli,--list=false} 12"
want ask "a global repository brace value can turn list off" "$repo" "$GH --repo {cli/cli,--list=false} issue develop --list 12"
want ask "a repository glob value can add flags" "$repo" "$GH issue develop --list --repo * 12"
want ask "a global repository glob value can add flags" "$repo" "$GH -R * issue develop --list 12"
want allow "quoted repository brace text cannot add flags" "$repo" "$GH issue develop --list --repo '{cli/cli,--list=false}' 12"
want allow "quoted repository glob text cannot add flags" "$repo" "$GH issue develop --list --repo '*' 12"
want ask "a braced repository value can override list" "$repo" "$GH issue develop --list --repo \${ARGS} 12"
want ask "an equals repository value can override list" "$repo" "$GH issue develop --list --repo=\$ARGS 12"
want allow "a quoted repository value cannot add flags" "$repo" "$GH issue develop --list --repo \"\$ARGS\" 12"
want ask "a list cannot hide a later develop write" "$repo" "$GH issue develop 12 --list && $GH issue develop 12 --list=false"
want ask "an unquoted repository value can override list" "$repo" "$GH issue develop --list --repo \$ARGS 12"
for command in "pr reopen" "pr lock" "pr unlock" "pr update-branch" "issue lock" "issue unlock" "issue pin" "issue unpin"; do
  kind="${command%% *}"
  no_grants
  want ask "new item write without a grant" "$repo" "$GH $command 12"
  grant "$kind:12"
  want allow "new item write with its grant" "$repo" "$GH $command 12"
  want ask "new item write for another number" "$repo" "$GH $command 13"
  want ask "unknown flag is not covered" "$repo" "$GH $command --future-flag 12"
  want ask "another repository is not covered" "$repo" "$GH $command 12 -R elsewhere/repo"
  want allow "new item help is read-only" "$repo" "$GH $command 12 --help"
  no_grants
  grant "$kind:13"
  want ask "another item's grant does not cover the write" "$repo" "$GH $command 12"
  git -C "$repo" config llmctx.outwardPolicy deny
  want deny "deny applies without the matching grant" "$repo" "$GH $command 12"
  grant "$kind:12"
  want allow "the matching grant still covers an ordinary item write" "$repo" "$GH $command 12"
  git -C "$repo" config --unset llmctx.outwardPolicy
done
no_grants
grant pr:12 issue:12
want allow "PR reopen comment value" "$repo" "$GH pr reopen -c 34 12"
want ask "a comment is not the PR number" "$repo" "$GH pr reopen -c 12 34"
want allow "PR lock reason value" "$repo" "$GH pr lock --reason resolved 12"
want ask "a reason is not the issue number" "$repo" "$GH issue lock --reason 12 34"
want allow "PR update by rebase" "$repo" "$GH pr update-branch --rebase 12"

# These effects exceed the item named by any grant.
for command in "pr revert 12" "issue delete 12" "issue transfer 12 destination" "issue develop 12"; do
  no_grants
  want ask "write beyond an item without a grant" "$repo" "$GH $command"
  grant push pr:new pr:12 issue:12 merge:12
  want ask "item grants do not cover the extra effects" "$repo" "$GH $command"
  want allow "help for an ungrantable command is read-only" "$repo" "$GH $command --help"
  git -C "$repo" config llmctx.outwardPolicy deny
  want deny "deny refuses the extra effects despite item grants" "$repo" "$GH $command"
  git -C "$repo" config llmctx.outwardPolicy off
  want allow "off remains an explicit override" "$repo" "$GH $command"
  git -C "$repo" config --unset llmctx.outwardPolicy
done
no_grants
want allow "listing an issue's linked branches is read-only" "$repo" "$GH issue develop 12 --list"
want allow "short list flag before the issue" "$repo" "$GH issue develop -l 12"
want allow "documented repository-selected list form" "$repo" "$GH issue develop --list --repo cli/cli 12"
want allow "listing by issue URL" "$repo" "$GH issue develop https://github.com/cli/cli/issues/12 --list"
want allow "explicit true list flag" "$repo" "$GH issue develop 12 --list=true"
grant issue:12
want ask "false list flag still creates a branch" "$repo" "$GH issue develop 12 --list=false"
want ask "a false list value after true still creates a branch" "$repo" "$GH issue develop 12 --list --list=false"
want allow "a final true list value is read-only" "$repo" "$GH issue develop 12 --list=false --list=true"
want ask "a selector expansion could replace the list flag" "$repo" "$GH issue develop --list \$ARGS"
want ask "a quoted selector expansion could be a flag" "$repo" "$GH issue develop --list \"\$ARGS\""
want ask "list text used as a name is not a read" "$repo" "$GH issue develop 12 --name --list"
want ask "unknown flags with list are not guessed at" "$repo" "$GH issue develop 12 --list --future-flag"
no_grants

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
want ask "a # after an empty quote is a word, not a comment (#545)" "$repo" "$P origin $B \"\"#x main"
want ask "as above, single quotes" "$repo" "$P origin $B ''#x main"
want allow "a # after a quoted word and a space is still a comment" "$repo" "$P origin \"$B\" #x main"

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

# ============================ gh pr ============================
no_grants
for verb in create comment edit review ready close merge; do
  want ask "pr $verb, no grant" "$repo" "$GH pr $verb"
  want ask "pr $verb 12, no grant" "$repo" "$GH pr $verb 12"
done
want ask "pr new is create" "$repo" "$GH pr new --title t --body b"

# pr:new opens a pull request from this branch...
grant pr:new
want allow "create" "$repo" "$GH pr create --title 'Add the gate' --body 'It asks.'"
want allow "create, draft with a base" "$repo" "$GH pr create --draft --base main --title t --body b"
want allow "create, short flags" "$repo" "$GH pr create -d -B main -t t -b b"
want allow "create, clustered short flags" "$repo" "$GH pr create -dfB main"
want allow "create, --flag=value" "$repo" "$GH pr create --title=t --body=b --draft=true"
want allow "create, the usual heredoc body" "$repo" "$GH pr create --title \"Add the gate\" --body \"\$(cat <<'EOF'
## Summary
- asks before a push; see (the issue)
- \`git status\` is not covered, and it's quiet

Closes #89
EOF
)\""
want allow "create, continued lines" "$repo" "$GH pr create \\
  --title \"Add the gate\" \\
  --body \"It asks; see (the issue).\""
want allow "create with --head naming this branch" "$repo" "$GH pr create --head $B --title t --body b"
want allow "create with --head owner:branch" "$repo" "$GH pr create --head someone:$B --title t --body b"
want allow "create with --fill" "$repo" "$GH pr create --fill"
want allow "create, its URL captured" "$repo" "url=\$($GH pr create --title t --body b)"
want allow "create, quoted variables as text" "$repo" "$GH pr create --title \"\$TITLE\" --body \"\$BODY\""
want allow "create, the body from a file" "$repo" "$GH pr create --title t --body-file notes.md"
want allow "create, its output piped" "$repo" "$GH pr create --fill 2>&1 | tail -1"
want allow "cd into the repository, then create" "$plain" "cd $repo && $GH pr create --fill"
want allow "pr new" "$repo" "$GH pr new --fill"
# ...and, with no number, covers a write to this branch's own pull request...
want allow "comment on this branch's pull request" "$repo" "$GH pr comment --body 'done'"
want allow "edit this branch's pull request" "$repo" "$GH pr edit --title t"
want allow "mark this branch's pull request ready" "$repo" "$GH pr ready"
# ...but not a numbered one, not a merge, and not a pull request from elsewhere.
want ask "a numbered pull request under pr:new" "$repo" "$GH pr comment 12 --body x"
want ask "merge under pr:new" "$repo" "$GH pr merge"
want ask "merge 12 under pr:new" "$repo" "$GH pr merge 12 --squash"
want ask "--head naming another branch" "$repo" "$GH pr create --head other --title t --body b"
want ask "-H naming another branch" "$repo" "$GH pr create -H other --fill"
want ask "--head=another branch" "$repo" "$GH pr create --head=other --fill"
want ask "--head held in a variable" "$repo" "$GH pr create --head \"\$HEAD_BRANCH\" --fill"
want ask "-R names a repository" "$repo" "$GH pr create -R o/r --fill"
want ask "--repo names a repository" "$repo" "$GH pr create --fill --repo o/r"
want ask "--repo= names a repository" "$repo" "$GH pr create --fill --repo=o/r"
want ask "GH_REPO in front" "$repo" "GH_REPO=o/r $GH pr create --fill"
want ask "GH_REPO exported earlier" "$repo" "export GH_REPO=o/r; $GH pr create --fill"
want ask "GIT_DIR in front" "$repo" "GIT_DIR=$other/.git $GH pr create --fill"
want ask "a flag the gate does not know" "$repo" "$GH pr create --fill --frobnicate"
want ask "a positional, which create does not take" "$repo" "$GH pr create extra --fill"
want ask "an unquoted variable" "$repo" "$GH pr create --title \$TITLE --body b"
want ask "from a repository whose branch holds no grant" "$other" "$GH pr create --fill"
want ask "cd to another repository" "$repo" "cd $other && $GH pr create --fill"
want ask "another statement's -C does not lend its grant" "$other" "git -C $repo status && $GH pr create --fill"
want ask "outside any repository" "$plain" "$GH pr create --fill"
no_grants

# pr:N covers comment, edit, review, ready and close on pull request N.
grant pr:12
for verb in comment edit review ready close; do
  want allow "pr $verb 12" "$repo" "$GH pr $verb 12"
done
want allow "comment with a body" "$repo" "$GH pr comment 12 --body 'looks good; merging (soon)'"
want allow "the body before the number" "$repo" "$GH pr comment --body 'see 34' 12"
want allow "-b" "$repo" "$GH pr comment 12 -b ok"
want allow "-b glued to its value" "$repo" "$GH pr comment 12 -bok"
want allow "review, approving" "$repo" "$GH pr review 12 --approve --body ok"
want allow "review -a -b" "$repo" "$GH pr review 12 -a -b ok"
want allow "review -c is a switch there" "$repo" "$GH pr review 12 -c -b text"
want allow "edit labels" "$repo" "$GH pr edit 12 --add-label bug --remove-label wip"
want allow "close with a comment" "$repo" "$GH pr close 12 --comment 'superseded by 13'"
want allow "close -c takes a value there" "$repo" "$GH pr close 12 -c superseded"
want allow "no number: this branch's pull request" "$repo" "$GH pr comment --body x"
want allow "a body read from standard input" "$repo" "$GH pr comment 12 --body-file - <<'EOF'
Done; see (the log).
EOF"
want ask "another pull request" "$repo" "$GH pr comment 13 --body x"
want ask "a number in the body is not the target" "$repo" "$GH pr comment --body 12 13"
want ask "a quoted body in front of the real number" "$repo" "$GH pr comment --body 'a; b 12' 13"
want ask "a close comment naming the granted number" "$repo" "$GH pr close 13 -c 12"
want ask "create is not covered by pr:N" "$repo" "$GH pr create --fill"
want ask "a URL instead of a number" "$repo" "$GH pr comment https://github.com/o/r/pull/12 --body x"
want ask "a branch instead of a number" "$repo" "$GH pr comment $B --body x"
want ask "a variable instead of a number" "$repo" "$GH pr comment \"\$PR\" --body x"
want ask "two numbers" "$repo" "$GH pr comment 12 13"
want ask "a number with a leading zero" "$repo" "$GH pr comment 012 --body x"
want ask "-R with the granted number" "$repo" "$GH pr comment 12 -R o/r --body x"
want ask "-R glued to its value" "$repo" "$GH pr comment 12 -Ro/r --body x"
want ask "-R in front of the verb" "$repo" "$GH pr -R o/r comment 12 --body x"
want ask "close --delete-branch" "$repo" "$GH pr close 12 --delete-branch"
want ask "close -d" "$repo" "$GH pr close 12 -d"

# merge:N is its own value: pr:N never covers a merge.
want ask "merge 12 under pr:12" "$repo" "$GH pr merge 12"
want ask "merge 12 --squash under pr:12" "$repo" "$GH pr merge 12 --squash"
want ask "merge with no number under pr:12" "$repo" "$GH pr merge --squash"
want ask "merge with a flag in front of the verb" "$repo" "$GH pr --body x merge 12"
grant merge:12
want allow "merge 12" "$repo" "$GH pr merge 12 --squash"
want allow "merge -s" "$repo" "$GH pr merge 12 -s"
want allow "merge --merge" "$repo" "$GH pr merge 12 --merge"
want allow "merge --rebase --auto" "$repo" "$GH pr merge 12 --rebase --auto"
want allow "merge with no number" "$repo" "$GH pr merge --squash"
want allow "merge with a subject and a body" "$repo" "$GH pr merge 12 --squash --subject 'The gate (#12)' --body 'b'"
want ask "merge another pull request" "$repo" "$GH pr merge 13 --squash"
want ask "merge --admin" "$repo" "$GH pr merge 12 --squash --admin"
want ask "merge --delete-branch" "$repo" "$GH pr merge 12 --squash --delete-branch"
want ask "merge -d" "$repo" "$GH pr merge 12 -s -d"
want ask "merge -sd" "$repo" "$GH pr merge 12 -sd"
no_grants
grant merge:12
want ask "merge:12 does not cover a comment on 12" "$repo" "$GH pr comment 12 --body x"
want ask "merge:12 does not cover a comment with no number" "$repo" "$GH pr comment --body x"
no_grants

# Spellings. pr:12 and merge:12 are granted and every command names 99, so an
# ask means the gate saw the command, and the allow beside it that it read it.
grant pr:12 merge:12
want ask "sudo" "$repo" "sudo $GH pr merge 99"
want allow "sudo, the granted number" "$repo" "sudo $GH pr merge 12"
want ask "sudo -u root" "$repo" "sudo -u root $GH pr merge 99"
want ask "a leading path" "$repo" "/opt/homebrew/bin/$GH pr merge 99"
want allow "a leading path, the granted number" "$repo" "/opt/homebrew/bin/$GH pr merge 12"
want ask "env prefix" "$repo" "env GH_PAGER=cat $GH pr merge 99"
want ask "assignment prefix" "$repo" "GH_PAGER=cat $GH pr merge 99"
want allow "assignment prefix, the granted number" "$repo" "GH_PAGER=cat $GH pr merge 12"
want ask "command prefix" "$repo" "command $GH pr merge 99"
want ask "time prefix" "$repo" "time $GH pr merge 99"
want ask "timeout prefix" "$repo" "timeout 60 $GH pr merge 99"
want ask "quoted verb" "$repo" "\"$GH\" pr merge 99"
want ask "quoted words" "$repo" "$GH 'pr' \"merge\" 99"
want ask "quotes inside a word" "$repo" "$GH pr mer\"g\"e 99"
want ask "an escaped letter" "$repo" "g\\h pr merge 99"
want ask "upper-case verb" "$repo" "GH pr merge 99"
want ask "extra spaces" "$repo" "$GH   pr    merge   99"
want ask "a continued line" "$repo" "$GH \\
  pr merge \\
  99"
want allow "a continued line, the granted number" "$repo" "$GH pr merge \\
  12 \\
  --squash"
want ask "a line continued inside the verb" "$repo" "g\\
h pr merge 99"
want ask "after &&" "$repo" "git fetch && $GH pr merge 99"
want ask "after ;" "$repo" "echo hi; $GH pr merge 99"
want ask "after a newline" "$repo" "echo hi
$GH pr merge 99"
want ask "after a pipe" "$repo" "echo y | $GH pr merge 99"
want ask "in a subshell" "$repo" "($GH pr merge 99)"
want ask "in a brace group" "$repo" "{ $GH pr merge 99; }"
want ask "in \$( )" "$repo" "echo \"\$($GH pr merge 99)\""
want ask "in an unquoted \$( )" "$repo" "out=\$($GH pr merge 99)"
want allow "in an unquoted \$( ), the granted number" "$repo" "out=\$($GH pr merge 12)"
want ask "in backticks" "$repo" "echo \`$GH pr merge 99\`"
want ask "if condition" "$repo" "if $GH pr merge 99; then echo ok; fi"
want ask "then branch" "$repo" "if true; then $GH pr merge 99; fi"
want ask "negated" "$repo" "! $GH pr merge 99"
want ask "backgrounded" "$repo" "$GH pr merge 99 &"
want ask "the verb in a variable under pr" "$repo" "$GH pr \"\$VERB\" 12"
# Heredocs and the text that only looks like one (#190, #181).
want ask "after a here-string" "$repo" "cat <<<foo
$GH pr merge 99"
want ask "fed a here-string" "$repo" "$GH pr merge 99 <<<y"
want allow "fed a here-string, the granted number" "$repo" "$GH pr merge 12 <<<y"
want ask "after a bit shift" "$repo" "x=\$((1 << n))
$GH pr merge 99"
want ask "after quoted text naming a heredoc" "$repo" "echo \"use <<EOF here\"
$GH pr merge 99"
want ask "after a comment naming a heredoc" "$repo" "# don't use <<EOF here
$GH pr merge 99"
want ask "an unclosed heredoc" "$repo" "cat <<EOF
$GH pr merge 99"
want ask "in a heredoc fed to bash" "$repo" "bash <<'EOF'
$GH pr merge 99
EOF"
want ask "in a heredoc piped to sh" "$repo" "cat <<'EOF' | sh
$GH pr merge 99
EOF"
want allow "in a heredoc that only writes a note" "$repo" "cat > notes.md <<'EOF'
$GH pr merge 99
EOF"
want ask "after a heredoc that writes a note" "$repo" "cat > notes.md <<'EOF'
hello
EOF
$GH pr merge 99"
# A heredoc body the gate has to read as shell makes every covered command
# that ends after its `<<` ask, granted or not: from there on the reading
# cannot be trusted. A command that ends before it is read as usual.
want ask "the granted number with a heredoc body read as shell" "$repo" "$GH pr merge 12 --body \"\$(cat <<'EOF'
it's merged
EOF
)\""
want ask "the same with nothing odd in the body" "$repo" "$GH pr merge 12 --body \"\$(cat <<'EOF'
merged
EOF
)\""
want ask "the granted number after a heredoc read as shell" "$repo" "cat > notes.md <<'EOF'
hello
EOF
$GH pr merge 12"
want allow "the granted number before a heredoc read as shell" "$repo" "$GH pr merge 12 && python3 - <<'EOF'
print(\"it's done\")
EOF"
# Quoted text that reads as a covered command asks, which is the price of the
# quote-blind reading.
want ask "a covered command named in quoted text" "$repo" "$GH pr comment 12 --body 'then ($GH pr merge 12) later'"
want allow "the same text without a statement start" "$repo" "$GH pr comment 12 --body 'then $GH pr merge 12 later'"
no_grants
grant push
want ask "a granted push chained to a commit message from a heredoc" "$repo" "git commit -m \"\$(cat <<'EOF'
The subject

It's the body.
EOF
)\" && $P origin $B"
want allow "the same commit on its own" "$repo" "git commit -m \"\$(cat <<'EOF'
The subject

It's the body, and it names $P origin main.
EOF
)\""
want allow "the same push on its own" "$repo" "$P origin $B"
no_grants

# ============================ gh issue ============================
no_grants
for verb in comment edit close reopen; do
  want ask "issue $verb 89, no grant" "$repo" "$GH issue $verb 89"
done

grant issue:89
for verb in comment edit close reopen; do
  want allow "issue $verb 89" "$repo" "$GH issue $verb 89"
done
want allow "comment with a body" "$repo" "$GH issue comment 89 --body 'Grabbed; working on it (see the branch).'"
want allow "comment, the usual heredoc body" "$repo" "$GH issue comment 89 --body \"\$(cat <<'EOF'
Handing off: it's half done.
- [ ] the rest (see above)
EOF
)\""
want allow "edit labels" "$repo" "$GH issue edit 89 --add-label ready --remove-label triage"
want allow "edit the title and body" "$repo" "$GH issue edit 89 --title 'A new title' --body-file body.md"
want allow "close with a reason and a comment" "$repo" "$GH issue close 89 --reason completed --comment 'Landed in 12.'"
want allow "close -r takes a value there" "$repo" "$GH issue close 89 -r 'not planned'"
want allow "reopen with a comment" "$repo" "$GH issue reopen 89 -c 'not fixed'"
want allow "the number after the flags" "$repo" "$GH issue comment --body 'see 90' 89"
want ask "another issue" "$repo" "$GH issue comment 90 --body x"
want ask "a number in the body is not the target" "$repo" "$GH issue comment --body 89 90"
want ask "two issues, one of them not granted" "$repo" "$GH issue edit 89 90 --add-label x"
want ask "no number" "$repo" "$GH issue comment --body x"
want ask "a URL instead of a number" "$repo" "$GH issue comment https://github.com/o/r/issues/89 --body x"
want ask "a variable instead of a number" "$repo" "$GH issue comment \"\$ISSUE\" --body x"
want ask "-R with the granted number" "$repo" "$GH issue comment 89 -R o/r --body x"
want ask "--repo with the granted number" "$repo" "$GH issue close 89 --repo o/r"
want ask "-R in front of the verb" "$repo" "$GH issue -R o/r close 89"
want ask "GH_REPO in front" "$repo" "GH_REPO=o/r $GH issue close 89"
want ask "a flag the gate does not know" "$repo" "$GH issue close 89 --frobnicate"
want ask "issue:89 does not cover pull request 89" "$repo" "$GH pr comment 89 --body x"
want ask "issue:89 does not cover a merge of 89" "$repo" "$GH pr merge 89"
want ask "from a repository whose branch holds no grant" "$other" "$GH issue comment 89 --body x"
want ask "outside any repository" "$plain" "$GH issue comment 89 --body x"
want ask "sudo, another issue" "$repo" "sudo $GH issue close 90"
want ask "a leading path, another issue" "$repo" "/usr/local/bin/$GH issue close 90"
want ask "upper-case verb, another issue" "$repo" "GH issue close 90"
want ask "a continued line, another issue" "$repo" "$GH issue close \\
  90"
grant issue:90
want allow "two issues, both granted" "$repo" "$GH issue edit 89 90 --add-label x"
no_grants
grant pr:89
want ask "pr:89 does not cover issue 89" "$repo" "$GH issue comment 89 --body x"
no_grants

# Opening an issue has no number to grant, so it gets the policy whatever is
# granted.
grant push pr:new issue:89
want ask "issue create" "$repo" "$GH issue create --title t --body b"
want ask "issue new" "$repo" "$GH issue new --title t --body b"
no_grants

# ============================ gh api ============================
# A write cannot be tied to a pull request or an issue, so no grant covers it.
grant push pr:new pr:12 merge:12 issue:89
want ask "api -X POST" "$repo" "$GH api -X POST repos/o/r/issues/89/comments"
want ask "api --method PATCH" "$repo" "$GH api repos/o/r/issues/89 --method PATCH"
want ask "api --method=PUT" "$repo" "$GH api --method=PUT repos/o/r/pulls/12/merge"
want ask "api -XDELETE" "$repo" "$GH api -XDELETE repos/o/r/git/refs/heads/x"
want ask "api -X post" "$repo" "$GH api -X post repos/o/r/issues"
want ask "api -iX POST" "$repo" "$GH api -iX POST repos/o/r/issues"
want ask "api -f implies POST" "$repo" "$GH api repos/o/r/issues/89/comments -f body='hi there'"
want ask "api -F implies POST" "$repo" "$GH api repos/o/r/issues -F title=t"
want ask "api --raw-field implies POST" "$repo" "$GH api repos/o/r/issues --raw-field title=t"
want ask "api --field implies POST" "$repo" "$GH api repos/o/r/issues --field title=t"
want ask "api --field= implies POST" "$repo" "$GH api repos/o/r/issues --field=title=t"
want ask "api --input implies POST" "$repo" "$GH api repos/o/r/rulesets --input file.json"
want ask "api graphql with a query" "$repo" "$GH api graphql -f query='query { viewer { login } }'"
want ask "api with the method in a variable" "$repo" "$GH api -X \"\$METHOD\" repos/o/r/issues"
want ask "api with its arguments in a variable" "$repo" "$GH api \$ARGS"
want ask "api with a flag the gate does not know" "$repo" "$GH api repos/o/r/issues --frobnicate"
want ask "api with a flag in front" "$repo" "$GH --frobnicate api repos/o/r/issues"
want ask "api write behind sudo" "$repo" "sudo $GH api -X POST repos/o/r/issues"
want ask "api write behind a path" "$repo" "/opt/homebrew/bin/$GH api -X POST repos/o/r/issues"
want ask "api write in \$( )" "$repo" "id=\$($GH api -X POST repos/o/r/issues -f title=t --jq .number)"
want ask "api write on a continued line" "$repo" "$GH api \\
  -X POST \\
  repos/o/r/issues"
want ask "api write, upper-case verb" "$repo" "GH api -X POST repos/o/r/issues"
want ask "a jq filter does not hide the method after it" "$repo" "$GH api repos/o/r/issues --jq -f -X POST"
# A read is not covered at all.
no_grants
want allow "api read" "$repo" "$GH api repos/o/r/pulls"
want allow "api read with a jq filter" "$repo" "$GH api repos/o/r/pulls --jq '.[] | select(.draft) | .number'"
want allow "api read with -q" "$repo" "$GH api repos/o/r/pulls -q '.[0].number'"
want allow "api read, paginated" "$repo" "$GH api --paginate repos/o/r/issues"
want allow "api -X GET with fields" "$repo" "$GH api -X GET search/issues -f q='repo:o/r is:open'"
want allow "api --method GET with fields" "$repo" "$GH api --method GET search/issues -f q=x"
want allow "api -XGET" "$repo" "$GH api -XGET repos/o/r/pulls"
want allow "api --method=get" "$repo" "$GH api --method=get repos/o/r/pulls"
want allow "api read with a header" "$repo" "$GH api -H 'Accept: application/vnd.github.raw+json' repos/o/r/readme"
want allow "api read with placeholders" "$repo" "$GH api repos/{owner}/{repo}/pulls"
want allow "api read with variables in the path" "$repo" "$GH api \"repos/\$OWNER/\$REPO/pulls/\$N/comments\""
want ask "api read with unquoted variables in the path" "$repo" "$GH api repos/\$OWNER/\$REPO/pulls"
want allow "api read in a substitution" "$repo" "n=\$($GH api repos/o/r/pulls --jq length)"
want allow "a jq filter that looks like a method" "$repo" "$GH api repos/o/r/issues --jq '-X POST'"
want allow "api --help" "$repo" "$GH api --help"

# ======================= gh that is not covered =======================
for c in "pr view 12" "pr list" "pr list --search merge" "pr status" "pr checks 12 --watch" "pr diff 12" \
  "pr checkout 12" "pr view 12 --json title --jq .title" "issue view 89" "issue list --label ready" \
  "issue view 89 --comments" "repo view" "auth status" "run list" "run view 5 --log" "search issues merge" \
  "--version" "pr merge --help" "issue close --help" "pr --help"; do
  want allow "$c" "$repo" "$GH $c"
done
want allow "a read inside a quoted substitution" "$repo" "echo \"PR: \$($GH pr view 12 --json url -q .url)\""
want allow "a word that only contains the letters" "$repo" "echo high right though; ls gh-pages"
want allow "gh handed to another shell is a stated limit" "$repo" "bash -c '$GH pr merge 12'"
want allow "gh arguments in a variable are a stated limit" "$repo" "$GH \$ARGS"

# ============================ writing a grant ============================
# An agent can run `git config`, so a grant it could write silently would be a
# boundary it can step over. Every write to the key asks; that prompt is the
# owner's yes.
no_grants
K="branch.$B.llmctx""Grant"
want ask "set" "$repo" "git config $K push"
want ask "--add" "$repo" "git config --add $K push"
want ask "--replace-all" "$repo" "git config --replace-all $K push"
want ask "--local --add" "$repo" "git config --local --add $K pr:new"
want ask "new-style set" "$repo" "git config set $K push"
want ask "new-style set --append" "$repo" "git config set --append $K pr:new"
want ask "git -C" "$plain" "git -C $repo config --add $K push"
want ask "for another branch" "$repo" "git config --add branch.other.llmctx""Grant push"
want ask "to global config" "$repo" "git config --global --add $K push"
want ask "to a named file" "$repo" "git config --file .git/config --add $K push"
want ask "several in one command" "$repo" "git config --add $K push && git config --add $K pr:new && git config --add $K issue:89"
# The section and the key match in any case, as they do for git.
want ask "the key in upper case" "$repo" "git config --add branch.$B.LLMCTXGRANT push"
want ask "the key in lower case" "$repo" "git config --add branch.$B.llmctxgrant push"
want ask "the section in another case" "$repo" "git config --add Branch.$B.LlmCtxGrant push"
# Spellings.
want ask "a quoted key" "$repo" "git config --add \"$K\" push"
want ask "quotes inside the key" "$repo" "git config --add branch.$B.llmctx\"Gr\"ant push"
want ask "an escaped letter in the key" "$repo" "git config --add branch.$B.llmctx\\Grant push"
want ask "the branch from a substitution" "$repo" "git config --add \"branch.\$(git branch --show-current).llmctx""Grant\" push"
want ask "sudo" "$repo" "sudo git config --add $K push"
want ask "a leading path" "$repo" "/usr/bin/git config --add $K push"
want ask "upper-case verb" "$repo" "GIT config --add $K push"
want ask "--no-pager" "$repo" "git --no-pager config --add $K push"
want ask "a continued line" "$repo" "git config \\
  --add $K \\
  push"
want ask "after &&" "$repo" "git fetch && git config --add $K push"
want ask "in \$( )" "$repo" "echo \"\$(git config --add $K push)\""
want ask "an unset, then a write" "$repo" "git config --unset-all $K; git config --add $K merge:12"
# Moving a section onto a branch moves its grants.
want ask "--rename-section" "$repo" "git config --rename-section branch.other branch.$B"
want ask "new-style rename-section" "$repo" "git config rename-section Branch.other branch.$B"
# A flag whose value could pass for a read does not make a write a read.
want ask "--comment with a value that looks like a read" "$repo" "git config --comment --get $K push"
want ask "-f with a value that looks like a subcommand" "$repo" "git config -f get $K push"
want ask "arguments in a variable" "$repo" "git config \$ARGS $K"

# Removing a grant reduces authority, and reading one changes nothing.
for c in "--unset $K" "--unset $K push" "--unset-all $K" "unset $K" "unset --all $K" \
  "--get $K" "--get-all $K" "--local --get-all $K" "get --all $K" "$K" \
  "--get-regexp '^branch\\..*\\.llmctxgrant\$'" "--show-origin --get-all $K"; do
  want allow "config $c" "$repo" "git config $c"
done
want allow "--remove-section" "$repo" "git config --remove-section branch.$B"
want allow "listing and grepping" "$repo" "git config --local -l | grep -i llmctxgrant"
want allow "grepping the file" "$repo" "grep -n llmctxGrant .git/config"

# It asks whatever the policy is...
git -C "$repo" config llmctx.outwardPolicy deny
want ask "a grant write under deny" "$repo" "git config --add $K push"
want ask "a case-variant grant write under deny" "$repo" "git config --add BRANCH.$B.LLMCTXGRANT push"
want allow "an unset under deny" "$repo" "git config --unset-all $K"
want allow "a read under deny" "$repo" "git config --get-all $K"
want deny "an uncovered push beside a grant write under deny" "$repo" "git config --add $K push && $P origin $B"
git -C "$repo" config llmctx.outwardPolicy remind
want ask "a grant write under remind" "$repo" "git config --add $K push"
# ...except off.
git -C "$repo" config llmctx.outwardPolicy off
want allow "a grant write under off" "$repo" "git config --add $K push"
git -C "$repo" config --unset llmctx.outwardPolicy

# The prompt names what is being granted, since it is the approval.
out="$(payload "$repo" "git config --add $K push && git config --add $K pr:new" | "$GATE_BASH" "$HOOK")"
reason="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
grep -q 'push' <<<"$reason" || fail "the reason for a grant write does not name push: $reason"
grep -q 'pr:new' <<<"$reason" || fail "the reason for a grant write does not name pr:new: $reason"
grep -q "branch.$B" <<<"$reason" || fail "the reason for a grant write does not name the branch: $reason"

# ==================== .git/config through Edit or Write ====================
# The same key can be written without `git config`. An Edit or a Write to a
# repository's config file asks; a Bash write that does not go through
# `git config` is a stated limit.
file_payload() { # <tool> <cwd> <path>
  jq -nc --arg t "$1" --arg d "$2" --arg f "$3" \
    '{tool_name: $t, cwd: $d, tool_input: {file_path: $f, old_string: "a", new_string: "b", content: "c"}}'
}
want_file() { # <expected> <description> <tool> <cwd> <path>
  local got
  got="$(run_hook "$(file_payload "$3" "$4" "$5")")"
  [[ "$got" == "$1" ]] || fail "$2: expected $1, got $got  [$3 $5]"
}
bare="$tmp/bare.git"
git init --quiet --bare "$bare"
want_file ask "Edit" Edit "$repo" "$repo/.git/config"
want_file ask "Write" Write "$repo" "$repo/.git/config"
want_file ask "MultiEdit" MultiEdit "$repo" "$repo/.git/config"
want_file ask "a relative path" Edit "$repo" ".git/config"
want_file ask "a path with a dot segment" Edit "$repo" "$repo/sub/../.git/./config"
want_file ask "a doubled slash" Write "$repo" "$repo/.git//config"
want_file ask "from another directory" Edit "$plain" "$repo/.git/config"
want_file ask "the path in another case" Edit "$repo" "$repo/.git/CONFIG"
want_file ask "a bare repository's config" Edit "$plain" "$bare/config"
want_file allow "another file in .git" Write "$repo" "$repo/.git/description"
want_file allow "a hook" Write "$repo" "$repo/.git/hooks/pre-commit"
want_file allow "a file named config in the work tree" Edit "$repo" "$repo/config"
want_file allow "a file named config in a subdirectory" Edit "$repo" "$repo/sub/config"
want_file allow "an ssh config" Edit "$repo" "$HOME/.ssh/config"
want_file allow "a file that only ends in config" Edit "$repo" "$repo/.git/myconfig"
want_file allow "an ordinary file" Edit "$repo" "$repo/README.md"
want_file allow "a Read is not a write" Read "$repo" "$repo/.git/config"
# Like a grant write through git config: it asks under deny, and off is silent.
git -C "$repo" config llmctx.outwardPolicy deny
want_file ask "under deny" Edit "$repo" "$repo/.git/config"
git -C "$repo" config llmctx.outwardPolicy off
want_file allow "under off" Edit "$repo" "$repo/.git/config"
git -C "$repo" config --unset llmctx.outwardPolicy

# ============================ the ladder ============================
# outwardPolicy resolves from repo-local git config, the committed
# .llmctx.json and global git config, and is `ask` when none of them says.
no_grants
want ask "the built-in default" "$repo" "$P origin $B"
git config --global llmctx.outwardPolicy deny
want deny "global deny" "$repo" "$P origin $B"
want deny "global deny, gh" "$repo" "$GH pr create --fill"
want deny "global deny, outside any repository" "$plain" "$GH issue comment 89 --body x"
git config --global llmctx.outwardPolicy off
want allow "global off is silent" "$repo" "$P origin main"
want allow "global off is silent for gh" "$repo" "$GH pr merge 12 --admin"
want allow "global off is silent for a gh api write" "$repo" "$GH api -X DELETE repos/o/r"
# remind is treated as ask, and asks every time, not once.
git config --global llmctx.outwardPolicy remind
want ask "remind behaves as ask" "$repo" "$P origin $B"
want ask "remind asks again" "$repo" "$P origin $B"
git config --global --unset llmctx.outwardPolicy

# The committed policy outranks global config...
git config --global llmctx.outwardPolicy off
printf '%s\n' '{"schemaVersion": 1, "outwardPolicy": "deny"}' >"$repo/.llmctx.json"
want deny "the committed policy outranks global" "$repo" "$P origin $B"
want deny "the committed policy is read from a subdirectory" "$repo/sub" "$P origin $B"
# ...and repo-local git config outranks both.
git -C "$repo" config llmctx.outwardPolicy ask
want ask "repo-local outranks the committed policy" "$repo" "$P origin $B"
git -C "$repo" config --unset llmctx.outwardPolicy
git config --global --unset llmctx.outwardPolicy
rm -f "$repo/.llmctx.json"

# A grant is not a policy: under deny a covered action still runs silently.
git -C "$repo" config llmctx.outwardPolicy deny
grant push pr:new
want allow "a granted push under deny" "$repo" "$P origin $B"
want allow "a granted pull request under deny" "$repo" "$GH pr create --fill"
want deny "an action the grants do not cover, under deny" "$repo" "$GH pr merge 12"
no_grants
git -C "$repo" config --unset llmctx.outwardPolicy

# The default is `ask` for both profiles, as it is for irreversiblePolicy.
for prof in personal client; do
  printf '{"schemaVersion": 1, "profile": "%s"}\n' "$prof" >"$repo/.llmctx.json"
  want ask "default under profile=$prof" "$repo" "$P origin $B"
done

# The fail direction is the opposite of the other gates'. An invalid policy
# asks; it does not switch the gate off...
printf '%s\n' '{"schemaVersion": 1, "outwardPolicy": "sometimes"}' >"$repo/.llmctx.json"
want ask "an invalid committed policy asks" "$repo" "$P origin $B"
rm -f "$repo/.llmctx.json"
git -C "$repo" config llmctx.outwardPolicy never
want ask "an invalid repo-local policy asks" "$repo" "$P origin $B"
git -C "$repo" config --unset llmctx.outwardPolicy
# ...a typo in an unrelated key changes nothing...
printf '%s\n' '{"schemaVersion": 1, "branchPolicy": "stirct", "outwardPolicy": "deny"}' >"$repo/.llmctx.json"
want deny "a typo in branchPolicy does not hide an explicit deny" "$repo" "$P origin $B"
# ...and a policy file that is not JSON is "nothing declared here".
printf '%s\n' '{not json' >"$repo/.llmctx.json"
want ask "an unreadable policy file falls through to the default" "$repo" "$P origin $B"
rm -f "$repo/.llmctx.json"

# ============================ the payload ============================
no_grants
out="$(payload "$repo" "$P origin main" | "$GATE_BASH" "$HOOK")"
printf '%s' "$out" | jq -e '.hookSpecificOutput.hookEventName == "PreToolUse"' >/dev/null ||
  fail "the hook event name is wrong"
reason="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
grep -q 'main is not the own ref of' <<<"$reason" || fail "the reason does not say why: $reason"
grep -q 'outwardPolicy = ask (source: built-in)' <<<"$reason" ||
  fail "the reason does not report the policy and its source: $reason"
grep -q "$repo" <<<"$reason" || fail "the reason does not name the repository: $reason"
# A missing grant is named, with the command that writes it.
out="$(payload "$repo" "$GH pr comment 12 --body x" | "$GATE_BASH" "$HOOK")"
reason="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
grep -q "branch.$B.llmctxGrant\" pr:12" <<<"$reason" || fail "the reason does not say how to grant it: $reason"

# The hook never exits non-zero, whatever it decides.
for c in "$P origin main" "ls" "$GH api -X POST repos/o/r/issues"; do
  st=0
  payload "$repo" "$c" | "$GATE_BASH" "$HOOK" >/dev/null 2>&1 || st=$?
  [[ "$st" -eq 0 ]] || fail "the hook exited $st on: $c"
done

# A payload that is not a tool call is not this gate's business, and it says
# nothing on stderr either.
for bad in 'not json at all' '' '{' '{"tool_name":"Bash"}' '{"tool_name":"Bash","tool_input":{}}' \
  '{"tool_name":"Bash","tool_input":"ls"}' '[1,2]' '{"tool_name":"Read","tool_input":{"file_path":"/x"}}'; do
  st=0
  out="$(printf '%s' "$bad" | "$GATE_BASH" "$HOOK" 2>"$tmp/bad.err")" || st=$?
  [[ "$st" -eq 0 ]] || fail "the hook exited $st on payload: $bad"
  [[ -z "${out//[[:space:]]/}" ]] || fail "the hook had an opinion on payload: $bad"
  [[ ! -s "$tmp/bad.err" ]] || fail "wrote to stderr on payload '$bad': $(cat "$tmp/bad.err")"
done
# ...unless it names a covered command, where "cannot read it" is an ask.
got="$(run_hook '{"tool_name":"Bash","tool_input":{"command":"'"$P"' origin main"')"
[[ "$got" == ask ]] || fail "a truncated payload naming a push: expected ask, got $got"

# Without jq the gate cannot read a payload at all. One that names a covered
# command asks; anything else stays silent.
nojq="$tmp/nojq"
mkdir -p "$nojq"
ln -s "$(command -v cat)" "$nojq/cat"
real_bash="$(command -v "$GATE_BASH")"
got="$(payload "$repo" "$P origin $B" | PATH="$nojq" "$real_bash" "$HOOK" 2>/dev/null || true)"
[[ "$(printf '%s' "$got" | jq -r '.hookSpecificOutput.permissionDecision')" == ask ]] ||
  fail "without jq, a push: expected ask, got $got"
# The whole payload is searched then, and this test's own directory is named
# for the harness, so the session stands somewhere plain.
got="$(payload "/" "ls -la" | PATH="$nojq" "$real_bash" "$HOOK" 2>/dev/null || true)"
[[ -z "$got" ]] || fail "without jq, an uncovered command: expected silence, got $got"

# The same with a library missing, which is what a half-finished install is.
alone="$tmp/alone"
mkdir -p "$alone"
cp "$HOOK" "$alone/outward-gate.sh"
got="$(payload "$repo" "$P origin $B" | "$GATE_BASH" "$alone/outward-gate.sh" 2>/dev/null || true)"
[[ "$(printf '%s' "$got" | jq -r '.hookSpecificOutput.permissionDecision')" == ask ]] ||
  fail "without its libraries, a push: expected ask, got $got"
got="$(payload "$repo" "ls -la" | "$GATE_BASH" "$alone/outward-gate.sh" 2>/dev/null || true)"
[[ -z "$got" ]] || fail "without its libraries, an uncovered command: expected silence, got $got"

# ============================ grab step 6 ============================
# The grab skill writes the grants in one command, at publish or at step 4
# when the request asked outright for the pull request (step 4 reuses this
# command rather than carrying its own), so the
# owner sees one prompt naming all of them. The command is read out of the
# skill itself, so the skill and the gate cannot drift apart unnoticed.
SKILL="$SRC/skills/grab/SKILL.md"
no_grants
publish="$(sed -n -e 's/^[[:space:]]*//' -e "s|<branch>|$B|g" -e '/llmctxGrant push/p' "$SKILL" | head -1)"
[[ "$publish" == "git config --add "*"llmctxGrant push && git config --add "*"llmctxGrant pr:new" ]] ||
  fail "grab step 6 does not write push and pr:new in one command: $publish"
want ask "a push before the grants are written" "$repo" "$P -u origin $B"
out="$(payload "$repo" "$publish" | "$GATE_BASH" "$HOOK")"
[[ "$(printf '%s\n' "$out" | jq -s 'length')" -eq 1 ]] || fail "grab's grant command did not get exactly one answer: $out"
[[ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision')" == ask ]] ||
  fail "grab's grant command was not asked about: $out"
reason="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
grep -q "llmctxGrant push" <<<"$reason" || fail "the one prompt does not name push: $reason"
grep -q "llmctxGrant pr:new" <<<"$reason" || fail "the one prompt does not name pr:new: $reason"
# Approved: the command runs as the skill wrote it, and the publish is silent.
(cd "$repo" && eval "$publish")
want allow "the push, once granted" "$repo" "$P -u origin $B"
want allow "the pull request, once granted" "$repo" "$GH pr create --title t --body b"
want allow "recording the review on it" "$repo" "$GH pr comment --body 'Reviewed: ready.'"
# Nothing wrote merge:N, which is what `hold` means: the merge still asks.
want ask "the merge, under hold" "$repo" "$GH pr merge --squash"
if git -C "$repo" config --get-all "branch.$B.llmctxGrant" | grep '^merge:' >/dev/null; then
  fail "grab's grant command wrote a merge grant"
fi
# The skill names merge:<N> only in its hold bullet, which says it is not
# written, and its review-and-merge bullet, which says when it is.
grep -q 'no `merge:<N>` grant' "$SKILL" || fail "grab's hold bullet does not rule out a merge grant"
stray="$(awk '/^   - \*\*`hold`\*\*/ { inside = 1 } /^   - \*\*`queue`\*\*/ { inside = 0 } !inside && /merge:/' "$SKILL")"
[[ -z "$stray" ]] || fail "grab names a merge grant outside its hold and review-and-merge bullets: $stray"
no_grants

# ==================== reading: what the gate must not miss ====================
# Found by review (#89, round 1). Each of these was allowed with no grant.

# `!` after a keyword is still that keyword's command.
no_grants
want ask "if ! push" "$repo" "if ! $P -u origin $B; then echo failed; fi"
want ask "while ! push" "$repo" "while ! $P; do sleep 1; done"
want ask "if ! gh pr merge" "$repo" "if ! $GH pr merge 5; then echo no; fi"
want ask "if ! a grant write" "$repo" "if ! git config --add $K push; then echo no; fi"
grant push
want allow "if ! push, granted" "$repo" "if ! $P -u origin $B; then echo failed; fi"
want ask "if ! push of another branch, granted" "$repo" "if ! $P origin main; then echo failed; fi"
no_grants

# Text that is not ASCII must not stop the reader: a reading that ends early
# has statements missing, and here the missing one is the push.
grant push pr:5 merge:5
want ask "a push after quoted non-ASCII text" "$repo" "git commit -m \"naïve fix\" && GIT_SSH_COMMAND=\"ssh -i ~/.ssh/deploy\" $P origin main"
want ask "a merge after quoted non-ASCII text" "$repo" "echo \"✓\"; FOO=\"a b\" $GH pr merge 5 --admin"
want ask "an unquoted non-ASCII refspec" "$repo" "$P origin naïve"
want allow "a granted comment with non-ASCII text" "$repo" "$GH pr comment 5 --body \"done ✓\""
want allow "a granted push after a non-ASCII commit message" "$repo" "git commit -m \"naïve fix — done\"; $P origin $B"
no_grants

# A covered command that is not the statement's verb is "cannot tell". Every
# grant is held here, so each ask is the gate saying it cannot read the command,
# not that a grant is missing.
grant push pr:new pr:5 merge:5
for c in "timeout -k 5 60 $P origin $B" "timeout -s KILL 5 $P origin $B" "env -u FOO $P origin $B" \
  "env -C /tmp $P origin $B" "op run -- $P -u origin $B" "op run --env-file=.env -- $GH pr create --fill" \
  "direnv exec . $P origin $B" "mise exec -- $GH pr create --fill" "echo 5 | xargs $GH pr merge" \
  "builtin command $P origin $B" "coproc $P origin $B" "time ! $P origin $B" "noglob $GH pr merge 5" \
  "caffeinate -i $GH pr merge 5" "git submodule foreach $P origin $B" \
  "op run -- git config --add $K merge:9" "nice op run -- $GH api -X POST repos/o/r/issues"; do
  want ask "not at verb position: $c" "$repo" "$c"
done
# ...and a redirection is not part of any word, wherever it is written.
want allow "a redirection glued to the refspec" "$repo" "$P origin $B>out.log"
want ask "a redirection glued to the subcommand" "$repo" "git push>out.log origin main"
want allow "a redirection glued to the subcommand, this branch" "$repo" "git push>out.log origin $B"
want ask "a redirection between git and its subcommand" "$repo" "git >out.log push origin main"
want allow "a redirection between git and its subcommand, this branch" "$repo" "git >out.log push origin $B"
want ask "a redirection written first" "$repo" ">/dev/null $P origin main"
want allow "redirections written first, this branch" "$repo" ">/dev/null 2>&1 $P origin $B"
want ask ">| is a redirection, not a pipe" "$repo" "$P origin $B >| /dev/null main"
want ask "&> written first" "$repo" "&>/dev/null $GH pr merge 99"
want allow "&> written first, the granted number" "$repo" "&>/dev/null $GH pr merge 5"
want ask "gh api with a redirection glued to it" "$repo" "$GH api>out.json repos/o/r/issues -f a=b"
want allow "a file descriptor is not an argument" "$repo" "$P origin $B 2>/dev/null 1>&2"
want ask "a number glued to a redirection is a file descriptor" "$repo" "$GH pr merge 5>out.log --admin"
no_grants
# These hold a covered word and are nothing of the kind.
for c in "git stash push -m wip" "git log -- docs/push-notes.md" "$GH pr view 12" "which git" "man git-push" \
  "command -v $GH" "brew upgrade $GH git" "cd ~/tools/$GH && ls" "git log --oneline > push.log" \
  "echo done > $GH.txt" "git remote -v | grep push" "ls bin/git bin/$GH"; do
  want allow "stays silent: $c" "$repo" "$c"
done

# A gh api call with an argument that is an expansion is not a read the gate
# can vouch for: the expansion can be a method or a field.
for c in "$GH api \"\$M\" repos/o/r/issues" "$GH api \"\${args[@]}\"" \
  "$GH api repos/o/r/issues \"\$(echo -XPOST)\"" "$GH api repos/\$X"; do
  want ask "an expansion as a gh api argument: $c" "$repo" "$c"
done
want allow "a quoted variable inside a gh api path" "$repo" "$GH api \"repos/\$OWNER/\$REPO/pulls\""
want allow "a quoted expansion as a flag's value" "$repo" "$GH api repos/o/r/pulls --jq \"\$FILTER\""

# $'…' inside a word is still the word.
grant push merge:5
want ask "ANSI-C quoting inside the subcommand" "$repo" "git pu\$'sh' origin main"
want allow "ANSI-C quoting inside the subcommand, this branch" "$repo" "git pu\$'sh' origin $B"
want ask "ANSI-C quoting inside the verb" "$repo" "g\$'h' pr merge 99"
no_grants

# The two readings must agree statement by statement, not only on how many
# statements of a kind there are: here the quote-blind one sees the write and
# the other, before it read \${ }, saw only the read.
want ask "a grant write after text that looks like a comment" "$repo" "git \\
config --get $K; echo \${x:- #}; git config --add $K push"
want allow "a # inside \${ } is not a comment" "$repo" "echo \${x:- #}; git status"

# ============== where: the grant's repository is the command's ==============
# Found by review (#89, round 1). The grant was read in one repository while
# the command ran in another, or pushed somewhere the grant does not name.
no_grants
grant push pr:new issue:89

# A push refspec on the remote decides where a refspec with no destination
# lands, as it does for a push with no refspec at all.
git -C "$repo" config remote.origin.push "refs/heads/$B:refs/heads/main"
want ask "a remote push refspec redirects the branch named alone" "$repo" "$P origin $B"
want ask "a remote push refspec redirects HEAD named alone" "$repo" "$P origin HEAD"
want allow "a refspec with its own destination is not redirected" "$repo" "$P origin $B:$B"
git -C "$repo" config --unset remote.origin.push
want allow "the branch named alone, with no push refspec on the remote" "$repo" "$P origin $B"

# More than one option that says where: git takes the last, the resolver the
# first. $repo holds the grant and $other does not.
want ask "two -C" "$plain" "git -C $repo -C $other push"
want ask "-C with --git-dir" "$plain" "git -C $repo --git-dir=$other/.git push"
want ask "two --git-dir" "$plain" "git --git-dir=$repo/.git --git-dir $other/.git push"

# A variable that moves git, set anywhere in the command.
want ask "GIT_DIR exported before a push" "$repo" "export GIT_DIR=$other/.git; $P"
want ask "GIT_DIR assigned, then exported" "$repo" "GIT_DIR=$other/.git; export GIT_DIR; $P"
want ask "GIT_DIR in front of a push" "$repo" "GIT_DIR=$other/.git $P origin $B"
want ask "GIT_DIR through env" "$repo" "env GIT_DIR=$other/.git $P origin $B"
want ask "GIT_WORK_TREE in front of a push" "$repo" "GIT_WORK_TREE=$other $P origin $B"
want ask "HOME in front of a push" "$repo" "HOME=/x $P origin $B"
want ask "XDG_CONFIG_HOME in front of a push" "$repo" "XDG_CONFIG_HOME=/x $P origin $B"
want ask "GIT_NAMESPACE in front of a push" "$repo" "GIT_NAMESPACE=foo $P origin $B"
want ask "GH_HOST exported before gh" "$repo" "export GH_HOST=ghe.example.com; $GH pr create --fill"

# A cd the shell does not perform, or performs somewhere the gate does not
# read, must not lend its directory's grant. The session stands in $other,
# which holds no grant, and the bare push would be covered in $repo.
for c in "cd $repo | cat; $P" "cd $repo & $P" "false && cd $repo; $P" "true || cd $repo; $P" \
  "echo x | cd $repo; $P" "f() { cd $repo; }; $P" "f () { cd $repo; }; $P" "function f { cd $repo; }; $P" \
  "D=$repo; D=$other; cd \$D; $P" "(true) && cd $repo; $P"; do
  want ask "a cd that does not move the push: $c" "$other" "$c"
done
# ...and one the gate does not follow asks, wherever it would have led.
for c in "if cd $repo; then $P; fi" "builtin cd $repo && $P" "command cd $repo; $P" "cd $repo; cd -; $P" \
  "pushd $repo; $P" "cd; $P"; do
  want ask "a cd the gate does not follow: $c" "$other" "$c"
done
# The ordinary ones are still followed.
want allow "cd && push" "$plain" "cd $repo && $P"
want allow "cd; push" "$plain" "cd $repo; $P origin $B"
want allow "cd || exit; push" "$plain" "cd $repo || exit 1; $P origin $B"
want allow "mkdir && cd && push" "$plain" "mkdir -p $repo/sub && cd $repo && $P origin $B"
want allow "cd and push in a subshell" "$plain" "(cd $repo && $P origin $B)"
want allow "cd, then a pipeline with the push" "$plain" "cd $repo && $P origin $B 2>&1 | tail -3"
want allow "one variable, assigned once" "$plain" "WT=$repo; cd \"\$WT\" && $GH pr create --fill"

# The name of such a variable in text is not an assignment of it.
want allow "a title that names GIT_DIR" "$repo" "$GH pr create --title \"Tests unset GIT_DIR before making repositories\" --body \"GH_REPO, GH_HOST and GIT_WORK_TREE are named here.\""
want allow "a comment that names GH_HOST" "$repo" "$GH issue comment 89 --body \"-R, --repo and GH_HOST are not resolved by the gate.\""
want allow "a commit message that names GIT_CONFIG_GLOBAL, then a push" "$repo" "git commit -m \"Isolate GIT_CONFIG_GLOBAL in the suite\"; $P origin $B"
want allow "a file named for the variable, then a push" "$repo" "git add docs/GIT_DIR.md HOME.md; $P origin $B"
want allow "unsetting the variable" "$repo" "unset GIT_DIR GH_REPO; $P origin $B"
no_grants

# ========== writes: the grant, and the policy that makes a grant matter ==========
# Found by review (#89, round 1).
no_grants
PK="llmctx.outward""Policy"

# The policy key decides whether the gate asks at all, and an agent can run
# `git config`. Changing it asks the way writing a grant does.
want ask "the policy switched off" "$repo" "git config $PK off"
want ask "the policy switched off globally" "$repo" "git config --global $PK off"
want ask "the policy key in another case" "$repo" "git config LLMCTX.OUTWARDPOLICY off"
want ask "the policy key quoted in pieces" "$repo" "git config \"llmctx.outward\"'Policy' off"
want ask "the policy unset" "$repo" "git config --unset $PK"
want ask "the llmctx section removed" "$repo" "git config --remove-section llmctx"
want ask "the llmctx section renamed" "$repo" "git config --rename-section llmctx elsewhere"
want ask "the policy changed through git -C" "$plain" "git -C $repo config $PK off"
want ask "the policy changed behind if !" "$repo" "if ! git config $PK off; then echo no; fi"
want ask "the policy changed behind a wrapper" "$repo" "op run -- git config $PK off"
git -C "$repo" config llmctx.outwardPolicy deny
want ask "the policy changed under deny" "$repo" "git config $PK off"
git -C "$repo" config --unset llmctx.outwardPolicy
want allow "the policy read" "$repo" "git config --get $PK"
want allow "the policy read, bare" "$repo" "git config $PK"
want allow "the policy explained" "$repo" "bin/agent-harness explain outwardPolicy"
# branchPolicy and irreversiblePolicy ask only when a write lowers them, and
# are tested with the rest of #401 below. Keys that guard nothing stay silent.
want allow "another llmctx key" "$repo" "git config llmctx.mergePolicy review-and-merge"
want allow "a key that only raises branchPolicy" "$repo" "git config llmctx.branchPolicy deny"
# ...and no answer of the gate's tells the reader how to switch it off.
for c in "$P origin main" "git config --add $K push"; do
  out="$(payload "$repo" "$c" | "$GATE_BASH" "$HOOK")"
  if grep -q 'git config llmctx.outwardPolicy' <<<"$out"; then
    fail "the answer to '$c' prints the command that switches the gate off"
  fi
done
out="$(file_payload Edit "$repo" "$repo/.git/config" | "$GATE_BASH" "$HOOK")"
if grep -q 'git config llmctx.outwardPolicy' <<<"$out"; then
  fail "the answer to an edit of .git/config prints the command that switches the gate off"
fi

# The protected list decides where a grant counts (#211): a grant already on a
# branch counts again once the branch leaves the list. Changing the list with
# `git config` asks the way changing the policy does.
LK="llmctx.protected""Branches"
list_writes=("git config $LK trunk" "git config --add $LK trunk" "git config --replace-all $LK trunk"
  "git config --unset $LK" "git config --unset-all $LK" "git config set $LK trunk" "git config unset $LK"
  "git config LLMCTX.PROTECTEDBRANCHES trunk" "git config \"llmctx.protected\"'Branches' trunk"
  "git -C $repo config $LK trunk" "if ! git config $LK trunk; then echo no; fi")
for c in "${list_writes[@]}"; do
  want ask "the protected list changed: $c" "$plain" "cd $repo && $c"
done
want ask "the protected list changed globally" "$repo" "git config --global $LK trunk"
want ask "the protected list unset globally" "$repo" "git config --global --unset $LK"
want ask "a clone that is handed a protected list" "$repo" "git clone -c $LK=trunk https://example.invalid/r.git"
git -C "$repo" config llmctx.outwardPolicy deny
for c in "${list_writes[@]}"; do
  want ask "the protected list changed, under deny: $c" "$plain" "cd $repo && $c"
done
git -C "$repo" config llmctx.outwardPolicy off
for c in "${list_writes[@]}"; do
  want allow "the protected list changed, under off: $c" "$plain" "cd $repo && $c"
done
# Global config is not this repository's to wave through, as for the policy.
want ask "the protected list changed globally, under off here" "$repo" "git config --global $LK trunk"
git -C "$repo" config --unset llmctx.outwardPolicy
# Reading the list changes nothing, and neither does text that names the key.
for c in "git config --get $LK" "git config $LK" "git config --get-all $LK" "git config get $LK" \
  "git config --global --get $LK" "git config --show-origin --get $LK" "bin/agent-harness explain protectedBranches" \
  "grep -rn $LK docs" "echo 'set $LK in git config'" "git commit -m 'document $LK'" \
  "git log --grep=$LK" "jq .protectedBranches .llmctx.json"; do
  want allow "the protected list read or only named: $c" "$repo" "$c"
done
# The prompt names the key and its value, and says what the change does.
reason="$(payload "$repo" "git config $LK trunk" | "$GATE_BASH" "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
grep -q 'llmctx.protectedBranches = trunk' <<<"$reason" || fail "a change to the protected list does not name its key and value: $reason"
grep -q 'which branches are protected' <<<"$reason" || fail "a change to the protected list does not say what it changes: $reason"
grep -q 'counts again once the branch leaves the list' <<<"$reason" || fail "a change to the protected list does not say a grant may count again: $reason"
# A change to the policy key keeps the reason it had.
reason="$(payload "$repo" "git config $PK off" | "$GATE_BASH" "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
grep -q 'it changes outwardPolicy' <<<"$reason" || fail "a change to the policy lost its reason: $reason"
if grep -q 'which branches are protected' <<<"$reason"; then fail "a change to the policy is told about the protected list: $reason"; fi

reason_of_401() { # <cwd> <command>
  payload "$1" "$2" | "$GATE_BASH" "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason'
}

# ===================== lowering a guard asks (#401) =====================
# branchPolicy and irreversiblePolicy guard other gates, and a session that can
# run `git config` can switch either off for its repository. A write asks when
# it LOWERS the value in effect, or when the gate cannot tell. A write that
# keeps or raises it passes. outwardPolicy and protectedBranches ask whatever
# the value, as above.
BK="llmctx.branch""Policy"
IK="llmctx.irreversible""Policy"

# branchPolicy: ask now.
git -C "$repo" config llmctx.branchPolicy ask
want ask "branchPolicy ask to off" "$repo" "git config $BK off"
want ask "branchPolicy ask to remind" "$repo" "git config $BK remind"
want allow "branchPolicy ask to deny" "$repo" "git config $BK deny"
want allow "branchPolicy ask to ask" "$repo" "git config $BK ask"
for c in "git config --add $BK off" "git config --replace-all $BK off" "git config --local $BK off" "git config set $BK off" \
  "git config \"$BK\" off" "git config $BK \"off\"" "git config LLMCTX.BRANCHPOLICY off" "git -C $repo config $BK off"; do
  want ask "branchPolicy lowered: $c" "$plain" "cd $repo && $c"
done
for c in "git config --add $BK deny" "git config --replace-all $BK deny" "git config --local $BK deny" "git config set $BK deny" \
  "git config $BK 'deny'" "git config LLMCTX.BRANCHPOLICY deny" "git -C $repo config $BK deny"; do
  want allow "branchPolicy raised: $c" "$plain" "cd $repo && $c"
done
# Unset, or a value the gate cannot read, counts against the write.
for c in "git config --unset $BK" "git config --unset-all $BK" "git config unset $BK" "git config $BK \$V" "git config $BK \"\$V\"" \
  "git config $BK \$(cat v)" "git config $BK strict" "git config $BK OFF"; do
  want ask "branchPolicy unreadable or unset: $c" "$repo" "$c"
done
want ask "branchPolicy with a flag the gate does not know" "$repo" "git config --type=bool $BK deny"
want ask "branchPolicy written to a worktree config" "$repo" "git config --worktree $BK deny"
want ask "branchPolicy written with a comment flag" "$repo" "git config --comment x $BK deny"
want ask "branchPolicy with a trailing word" "$repo" "git config $BK deny extra more"
want ask "branchPolicy raised with outwardPolicy named beside it" "$repo" "git config $BK deny llmctx.outward""Policy"
# Reads change nothing.
for c in "git config --get $BK" "git config $BK" "git config get $BK" "git config --get-all $BK" "git config --global --get $BK" \
  "echo 'set $BK in git config'" "grep -rn $BK docs" "bin/agent-harness explain branchPolicy"; do
  want allow "branchPolicy read or only named: $c" "$repo" "$c"
done
# Out of this repository, it is judged as the policy key is: it asks.
want ask "branchPolicy raised globally" "$repo" "git config --global $BK deny"
want ask "branchPolicy lowered globally" "$repo" "git config --global $BK off"
want ask "branchPolicy written to a file" "$repo" "git config --file $other/.git/config $BK deny"
want ask "a clone that is handed branchPolicy" "$repo" "git clone -c $BK=off https://example.invalid/r.git"
want ask "branchPolicy lowered elsewhere through -C" "$repo" "git -C $other config $BK off"
# Under outwardPolicy off these writes do not ask, as a grant write does not;
# under deny they ask like any write.
git -C "$repo" config llmctx.outwardPolicy off
want allow "branchPolicy lowered, under outwardPolicy off" "$repo" "git config $BK off"
want ask "branchPolicy lowered globally, under outwardPolicy off here" "$repo" "git config --global $BK off"
git -C "$repo" config llmctx.outwardPolicy deny
want ask "branchPolicy lowered, under outwardPolicy deny" "$repo" "git config $BK off"
want allow "branchPolicy raised, under outwardPolicy deny" "$repo" "git config $BK deny"
git -C "$repo" config --unset llmctx.outwardPolicy

# Unset locally, the value in effect is the committed one, then the profile's.
git -C "$repo" config --unset llmctx.branchPolicy
want allow "branchPolicy remind to deny" "$repo" "git config $BK deny"
want allow "branchPolicy remind to remind" "$repo" "git config $BK remind"
want ask "branchPolicy remind to off" "$repo" "git config $BK off"
printf '%s\n' '{"schemaVersion": 1, "branchPolicy": "deny"}' >"$repo/.llmctx.json"
want ask "branchPolicy committed deny to ask" "$repo" "git config $BK ask"
want allow "branchPolicy committed deny to deny" "$repo" "git config $BK deny"
printf '%s\n' '{"schemaVersion": 1, "profile": "client"}' >"$repo/.llmctx.json"
want ask "branchPolicy client default deny to ask" "$repo" "git config $BK ask"
want allow "branchPolicy client default deny to deny" "$repo" "git config $BK deny"
# A committed file that does not resolve leaves no value to compare with.
printf '%s\n' '{"schemaVersion": 1, "branchPolicy": "stirct"}' >"$repo/.llmctx.json"
want ask "branchPolicy with an unresolvable committed file" "$repo" "git config $BK deny"
rm -f "$repo/.llmctx.json"

# irreversiblePolicy: `remind` counts as `ask`, as the gate treats it.
git -C "$repo" config llmctx.irreversiblePolicy ask
want ask "irreversiblePolicy ask to off" "$repo" "git config $IK off"
want allow "irreversiblePolicy ask to remind" "$repo" "git config $IK remind"
want allow "irreversiblePolicy ask to ask" "$repo" "git config $IK ask"
want allow "irreversiblePolicy ask to deny" "$repo" "git config $IK deny"
git -C "$repo" config llmctx.irreversiblePolicy remind
want allow "irreversiblePolicy remind to ask" "$repo" "git config $IK ask"
want ask "irreversiblePolicy remind to off" "$repo" "git config $IK off"
git -C "$repo" config llmctx.irreversiblePolicy deny
want ask "irreversiblePolicy deny to ask" "$repo" "git config $IK ask"
git -C "$repo" config llmctx.irreversiblePolicy off
want allow "irreversiblePolicy off to off" "$repo" "git config $IK off"
want allow "irreversiblePolicy off to ask" "$repo" "git config $IK ask"
git -C "$repo" config --unset llmctx.irreversiblePolicy
want allow "irreversiblePolicy built-in ask to ask" "$repo" "git config $IK ask"
want allow "irreversiblePolicy built-in ask to deny" "$repo" "git config $IK deny"
want ask "irreversiblePolicy built-in ask to off" "$repo" "git config $IK off"
want ask "irreversiblePolicy unset" "$repo" "git config --unset $IK"
want ask "irreversiblePolicy in a variable" "$repo" "git config $IK \$V"
want ask "irreversiblePolicy lowered globally" "$repo" "git config --global $IK off"

# Behind xargs, a key with no value written is not a read: xargs appends what
# it reads from stdin, so the value arrives there. The gate cannot tell what is
# written, and asks (#407). Where the words already make a read, or the wrapper
# appends nothing, it stays a read.
for key in "$PK" "$BK" "$IK"; do
  want ask "a guarded key behind xargs takes its value from stdin: $key" "$repo" "echo off | xargs git config $key"
done
want ask "the grant key behind xargs takes its value from stdin" "$repo" "echo push | xargs git config $K"
want ask "a guarded key behind xargs with flags of its own" "$repo" "printf off | xargs -n 1 git config $PK"
want allow "a plain read of a guarded key" "$repo" "git config $PK"
want allow "xargs with no git in it" "$repo" "echo x | xargs echo"
want allow "a --get read stays a read behind xargs" "$repo" "echo x | xargs git config --get $PK"
want allow "a read behind mise exec appends nothing" "$repo" "mise exec -- git config $PK"
# Behind xargs, a git config with no key written may take its key from stdin
# too, so it is "cannot tell" when that key could make it a write (#413).
want ask "a key and value from stdin behind xargs" "$repo" "echo $PK off | xargs git config"
want ask "any input behind xargs with no key written" "$repo" "echo x | xargs git config"
want ask "no key written, behind xargs with a scope flag" "$repo" "echo x | xargs git config --local"
want ask "no key written, behind xargs after a short --type" "$repo" "echo $PK off | xargs git config -t path"
want ask "no key written, behind xargs after a --value pattern" "$repo" "echo $PK off | xargs git config set --value nomatch"
want ask "no key written, behind xargs after a -f in a cluster" "$repo" "echo $PK off | xargs git config -zf a.cfg"
want ask "no key written, behind xargs after a -f with its value attached" "$repo" "echo $PK off | xargs git config -fout -f .git/config"
want ask "no key written, behind xargs after an abbreviated --type" "$repo" "echo $PK off | xargs git config --typ path"
want ask "no key written, behind xargs after an abbreviated --value" "$repo" "echo $PK off | xargs git config set --val nomatch"
want allow "a value attached with = is not the next word" "$repo" "echo x | xargs git config --type=bool user.name"
want allow "a --get with no key written stays a read" "$repo" "echo x | xargs git config --get"
want allow "a --list behind xargs is a read" "$repo" "echo x | xargs git config --list"
want allow "an unguarded key written behind xargs" "$repo" "echo x | xargs git config user.name"
want allow "a plain --list" "$repo" "git config --list"

# The prompt says which guard it lowers, from what to what.
git -C "$repo" config llmctx.branchPolicy deny
reason="$(reason_of_401 "$repo" "git config $BK off")"
grep -q 'branchPolicy' <<<"$reason" || fail "a lowering does not name the guard: $reason"
grep -q 'from deny to off' <<<"$reason" || fail "a lowering does not say from what to what: $reason"
grep -q 'llmctx.branchPolicy = off' <<<"$reason" || fail "a lowering does not name its key and value: $reason"
reason="$(reason_of_401 "$repo" "git config --unset $BK")"
grep -q 'branchPolicy' <<<"$reason" || fail "an unset does not name the guard: $reason"
grep -q 'unsets branchPolicy, which is deny' <<<"$reason" || fail "an unset does not say what is in effect: $reason"
reason="$(reason_of_401 "$repo" "git config $BK strict")"
grep -q 'not a value the gate knows' <<<"$reason" || fail "an unknown value is not said to be unknown: $reason"
reason="$(reason_of_401 "$repo" "git config $BK \$V")"
grep -q 'cannot read' <<<"$reason" || fail "an unreadable value is not said to be unreadable: $reason"
git -C "$repo" config llmctx.irreversiblePolicy ask
reason="$(reason_of_401 "$repo" "git config $IK off")"
grep -q 'irreversiblePolicy' <<<"$reason" || fail "a lowering does not name irreversiblePolicy: $reason"
grep -q 'from ask to off' <<<"$reason" || fail "a lowering of irreversiblePolicy does not say from what to what: $reason"
git -C "$repo" config --unset llmctx.branchPolicy
git -C "$repo" config --unset llmctx.irreversiblePolicy

# outwardPolicy and protectedBranches ask as they did, raised or lowered.
git -C "$repo" config llmctx.outwardPolicy ask
want ask "outwardPolicy raised still asks" "$repo" "git config llmctx.outward""Policy deny"
want ask "outwardPolicy kept still asks" "$repo" "git config llmctx.outward""Policy ask"
git -C "$repo" config --unset llmctx.outwardPolicy
want ask "protectedBranches written still asks" "$repo" "git config llmctx.protected""Branches main"

# The profile sets the built-in branchPolicy (client: deny, personal: remind),
# so a write to it that leads to a lower branchPolicy lowers the guard (#401).
PRK="llmctx.pro""file"
git -C "$repo" config llmctx.profile client
want ask "profile client to personal" "$repo" "git config $PRK personal"
want ask "profile client unset, to personal" "$repo" "git config --unset $PRK"
want ask "profile client to personal, spelled out" "$plain" "cd $repo && git config --replace-all \"$PRK\" 'personal'"
want ask "profile to a value in a variable" "$repo" "git config $PRK \$V"
want ask "profile to a value that is no profile" "$repo" "git config $PRK strict"
want allow "profile client to client" "$repo" "git config $PRK client"
want ask "a profile write with a flag the gate does not read" "$repo" "git config --type=bool $PRK client"
want allow "profile read" "$repo" "git config --get $PRK"
git -C "$repo" config llmctx.profile personal
want allow "profile personal to client" "$repo" "git config $PRK client"
want allow "profile personal to personal" "$repo" "git config $PRK personal"
want allow "profile personal unset" "$repo" "git config --unset $PRK"
# An explicit branchPolicy from any tier wins over the profile's default.
git -C "$repo" config llmctx.profile client
git -C "$repo" config llmctx.branchPolicy ask
want allow "profile client to personal under an explicit branchPolicy" "$repo" "git config $PRK personal"
git -C "$repo" config --unset llmctx.branchPolicy
printf '%s\n' '{"schemaVersion": 1, "branchPolicy": "ask"}' >"$repo/.llmctx.json"
want allow "profile client to personal under a committed branchPolicy" "$repo" "git config $PRK personal"
# A committed client profile that a local personal one overrides.
printf '%s\n' '{"schemaVersion": 1, "profile": "client"}' >"$repo/.llmctx.json"
git -C "$repo" config llmctx.profile personal
want allow "committed client, local personal, unset local raises" "$repo" "git config --unset $PRK"
want allow "committed client, local personal, local client" "$repo" "git config $PRK client"
git -C "$repo" config --unset llmctx.profile
want ask "committed client, no local, local personal" "$repo" "git config $PRK personal"
want allow "committed client, no local, local client" "$repo" "git config $PRK client"
git -C "$repo" config llmctx.profile client
want allow "committed client, local client, unset local keeps deny" "$repo" "git config --unset $PRK"
rm -f "$repo/.llmctx.json"
git -C "$repo" config llmctx.profile client
reason="$(reason_of_401 "$repo" "git config $PRK personal")"
grep -q 'lowers branchPolicy from deny to remind through the profile' <<<"$reason" ||
  fail "a profile change does not say what it lowers: $reason"
git -C "$repo" config llmctx.outwardPolicy off
want allow "profile client to personal, under outwardPolicy off" "$repo" "git config $PRK personal"
git -C "$repo" config --unset llmctx.outwardPolicy
git -C "$repo" config --unset llmctx.profile

# A read stays a read with the flags that only say where or how to read.
for key in "$BK" "$IK" "$PRK" "$PK" "llmctx.protected""Branches"; do
  for c in "git config --local --no-includes --get $key" "git config --includes --get $key" "git config --get --default remind $key" \
    "git config --default remind --get $key" "git config --default=remind --get $key" "git config --file .git/config --get $key" \
    "git config --file=.git/config --get $key" "git config -f .git/config --get $key" "git config --file .git/config $key"; do
    want allow "read with a where-or-how flag: $c" "$repo" "$c"
  done
done
# A write with those flags is still a write.
want ask "write with --no-includes" "$repo" "git config --no-includes $BK off"
want ask "write with --default" "$repo" "git config --default remind $BK off"
want ask "outwardPolicy write with --no-includes" "$repo" "git config --no-includes $PK off"
want ask "outwardPolicy write with --default" "$repo" "git config --default ask $PK off"
want ask "outwardPolicy written to a file" "$repo" "git config --file .git/config $PK off"
want ask "outwardPolicy written to a file, joined" "$repo" "git config --file=.git/config $PK off"
want ask "a grant written to a file" "$repo" "git config --file .git/config --add $K push"

# A key that only begins with a guarded name is another key.
for key in "$BK" "$IK" "$PRK" "$PK" "llmctx.protected""Branches"; do
  want allow "another key that begins with $key" "$repo" "git config ${key}Note off"
done

# A grant moves with its branch's section, so renaming or copying a branch
# writes one wherever the repository holds any.
grant push
for f in -m -M -c -C --move --copy --mov --cop -fm; do
  want ask "git branch $f carries the grant" "$repo" "git branch $f $B stage"
done
for c in "git branch -a --merged main" "git branch --show-current" "git branch -d old" "git branch -vv" \
  "git branch --contains HEAD" "git branch -r --color=never" "git branch new-topic"; do
  want allow "stays silent: $c" "$repo" "$c"
done
want ask "git config --rename, abbreviated" "$repo" "git config --rename branch.$B branch.stage"
want ask "git config --rename-sec, abbreviated" "$repo" "git config --rename-sec branch.$B branch.stage"
want ask "a clone that is handed a grant" "$repo" "git clone -c branch.main.llmctx""Grant=push https://example.invalid/r.git"
want ask "a clone that is handed the policy" "$repo" "git clone --config $PK=off https://example.invalid/r.git"
want allow "an ordinary clone" "$repo" "git clone https://example.invalid/r.git"
no_grants
want allow "git branch -m where no branch holds a grant" "$repo" "git branch -m $B stage"

# An editor tool resolves `..` as text, before it looks at the disk.
want_file ask "a path through a directory that does not exist" Edit "$repo" "$repo/.git/nonexistent/../config"
want_file ask "a relative path that climbs" Write "$repo/sub" "../.git/config"
want_file allow "a path that climbs out of .git" Edit "$repo" "$repo/.git/../config"

# `off` in this repository does not excuse a write into another one's config.
git -C "$repo" config llmctx.outwardPolicy off
want ask "a grant written into another repository's file, under off here" "$repo" "git config --file $other/.git/config --add branch.feature/y.llmctx""Grant push"
want ask "a grant written through -C elsewhere, under off here" "$repo" "git -C $other config --add branch.feature/y.llmctx""Grant push"
want ask "a grant written to global config, under off here" "$repo" "git config --global --add $K push"
want ask "the policy written to global config, under off here" "$repo" "git config --global $PK off"
want allow "a grant written here, under off here" "$repo" "git config --add $K push"
git -C "$repo" config --unset llmctx.outwardPolicy

# ================= what a reviewer's mutations survived =================
# Each of these was right already and nothing here would have noticed it
# going wrong (#89, round 1).

# A grant names a whole number, not a prefix of one.
no_grants
grant pr:12 issue:89 merge:120
want ask "pr:12 does not cover pull request 1" "$repo" "$GH pr comment 1 --body x"
want ask "pr:12 does not cover pull request 120" "$repo" "$GH pr comment 120 --body x"
want ask "issue:89 does not cover issue 8" "$repo" "$GH issue close 8"
want ask "issue:89 does not cover issue 890" "$repo" "$GH issue close 890"
want ask "merge:120 does not cover a merge of 12" "$repo" "$GH pr merge 12 --squash"
want ask "merge:120 does not cover a merge of 1200" "$repo" "$GH pr merge 1200 --squash"
want allow "merge:120 covers a merge of 120" "$repo" "$GH pr merge 120 --squash"
no_grants

# The policy is the one of the repository the command runs in, not of the one
# the session stands in.
git -C "$other" config llmctx.outwardPolicy deny
want deny "deny where the command runs, through -C" "$repo" "git -C $other push"
want deny "deny where the command runs, through cd" "$repo" "cd $other && $GH pr create --fill"
git -C "$other" config llmctx.outwardPolicy off
want allow "off where the command runs is silent from anywhere" "$repo" "git -C $other push"
git -C "$other" config --unset llmctx.outwardPolicy
git -C "$repo" config llmctx.outwardPolicy deny
want ask "the session's deny does not reach a command that runs elsewhere" "$repo" "git -C $other push"
git -C "$repo" config llmctx.outwardPolicy off
want ask "nor does the session's off" "$repo" "git -C $other push"
git -C "$repo" config --unset llmctx.outwardPolicy

# The remote is not judged, but it has to be a word the gate can read: a
# variable there can hold a flag.
grant push
want ask "a quoted variable as the remote" "$repo" "$P \"\$REMOTE\" $B"
want ask "an unquoted variable as the remote" "$repo" "$P \$REMOTE $B"
no_grants

# A linked worktree is one branch of the same repository, and its grant is its
# branch's: it covers there and nowhere else.
linked="$tmp/linked"
git -C "$repo" worktree add -q "$linked" -b feature/linked
git -C "$linked" config --add branch.feature/linked.llmctxGrant push
want allow "a grant written in a linked worktree covers a push there" "$linked" "$P origin feature/linked"
want allow "and a bare push there" "$linked" "$P"
want ask "it does not cover the primary checkout's branch" "$repo" "$P origin $B"
want ask "nor the worktree's branch pushed from the primary checkout" "$repo" "$P origin feature/linked"
git -C "$linked" config --unset-all branch.feature/linked.llmctxGrant
grant push
want ask "the primary checkout's grant does not cover the linked worktree" "$linked" "$P"
want allow "while it still covers the primary checkout" "$repo" "$P origin $B"
git -C "$repo" worktree remove --force "$linked"
no_grants

# ======================= what the prompts say =======================
# A prompt is what the owner approves, so it has to name what is approved.
no_grants
reason_of() { # <cwd> <command>
  payload "$1" "$2" | "$GATE_BASH" "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason'
}

# A grant write names its key and its value even where the command is too long
# to show whole: this is the command the gate itself suggests.
long="$tmp/a-worktree-with-a-name-long-enough-that-the-command-does-not-fit-on-the-line-shown"
git -C "$repo" worktree add -q "$long" -b feature/long-name
reason="$(reason_of "$plain" "git -C \"$long\" config --add \"branch.feature/long-name.llmctx""Grant\" pr:new")"
grep -q 'branch.feature/long-name.llmctxGrant = pr:new' <<<"$reason" ||
  fail "a grant write behind a long path does not name its key and value: $reason"
git -C "$repo" worktree remove --force "$long"
reason="$(reason_of "$repo" "git config llmctx.outward""Policy off")"
grep -q 'llmctx.outwardPolicy = off' <<<"$reason" || fail "a policy change does not name its key and value: $reason"

# The branch is named, not called "this branch".
reason="$(reason_of "$repo" "$P origin main")"
grep -q "main is not the own ref of $B" <<<"$reason" || fail "the reason does not name the branch: $reason"
if grep -q 'this branch' <<<"$reason"; then fail "the reason says 'this branch': $reason"; fi

# A command with no number still gets the command that would grant it.
reason="$(reason_of "$repo" "$GH pr comment --body x")"
grep -q "branch.$B.llmctxGrant\" pr:new" <<<"$reason" || fail "an unnumbered comment is not told how to be granted: $reason"

# What the quote-blind reading saw is said in the command's own words.
grant pr:12
reason="$(reason_of "$repo" "$GH pr comment 12 --body 'then ($GH pr merge 12) later'")"
grep -q '(gh pr merge)' <<<"$reason" || fail "the reason does not say what the quoted text reads as: $reason"
if grep -q 'gh:pr' <<<"$reason"; then fail "the reason prints the gate's own name for a command: $reason"; fi
no_grants

# After a heredoc the gate reads as shell, the answer names the statement to
# run on its own, and offers --body-file only to a command that has one.
grant push pr:12
reason="$(reason_of "$repo" "git commit -m \"\$(cat <<'EOF'
The subject
EOF
)\" && $P origin $B")"
grep -q "Run \`$P origin $B\` as a command of its own" <<<"$reason" || fail "the heredoc answer does not name the push: $reason"
if grep -q 'body-file' <<<"$reason"; then fail "the heredoc answer offers --body-file to a push: $reason"; fi
reason="$(reason_of "$repo" "$GH pr review 12 --body \"\$(cat <<'EOF'
Looks right.
EOF
)\"")"
grep -q 'body-file' <<<"$reason" || fail "the heredoc answer does not offer --body-file to gh: $reason"
no_grants

# ========== round 1, from rerunning the reviewer's cases on the fixes ==========
no_grants
grant push merge:9

# zsh spells cd as chdir too, and a cd inside a compound command or a brace
# group runs only sometimes, or in a subshell when the group is piped.
want ask "chdir is zsh's cd" "$other" "chdir $repo && $P"
want ask "chdir away from the repository that holds the grant" "$repo" "chdir $other && $P"
want ask "a cd inside a brace group that is piped" "$other" "{ cd $repo; } | cat; $P"
want ask "a cd inside an if branch" "$other" "if false; then cd $repo; fi; $P"
want ask "a cd inside a loop body" "$other" "for d in 1; do cd $repo; done; $P"
want ask "a cd inside a case arm" "$other" "case x in y) cd $repo ;; esac; $P"
want allow "a cd before a compound command still counts" "$plain" "cd $repo && if true; then $P; fi"
want allow "a cd after a compound command has closed still counts" "$plain" "if true; then echo hi; fi; cd $repo && $P"

# Where the directory is unknown, so is the repository whose policy applies:
# `off` in the session's own does not make that silent.
git -C "$other" config llmctx.outwardPolicy off
want ask "two -C from a repository whose policy is off" "$other" "git -C $other -C $repo push origin main"
want ask "a cd the gate cannot follow, from a repository whose policy is off" "$other" "cd \"\$SOMEWHERE\" && $P origin main"
want ask "a grant write with two -C, from a repository whose policy is off" "$other" "git -C $other -C $repo config --add $K push"
want allow "a push that runs here, where the policy is off" "$other" "$P origin main"
git -C "$other" config --unset llmctx.outwardPolicy

# Quotes and a backslash inside a variable's name leave the name.
want ask "an empty quote inside the variable's name" "$repo" "export GH_REP\"\"O=o/r; $GH pr merge 9"
want ask "quotes around part of the variable's name" "$repo" "export \"GH_\"REPO=o/r; $GH pr merge 9"
want ask "a backslash inside the variable's name" "$repo" "export GH_RE\\PO=o/r; $GH pr merge 9"
want ask "an empty quote inside the subcommand" "$repo" "git pu''sh origin main"
want allow "an empty quote inside the subcommand, this branch" "$repo" "git pu''sh origin $B"
want allow "an empty string as a flag's value is still a word" "$repo" "$GH pr merge 9 --body \"\""
want ask "an empty string where the number goes" "$repo" "$GH pr merge \"\" --squash"

# Two more variables that change what a push does.
want ask "GIT_EXEC_PATH in front of a push" "$repo" "GIT_EXEC_PATH=/tmp/x $P origin $B"
want ask "GIT_PUSH_OPTION_COUNT in front of a push" "$repo" "GIT_PUSH_OPTION_COUNT=1 GIT_PUSH_OPTION_0=x $P origin $B"

# A push by another git command, and zsh's =command.
want ask "git subtree push" "$repo" "git subtree push --prefix=dist origin gh-pages"
want ask "git lfs push" "$repo" "git lfs push origin main --all"
want allow "git subtree pull" "$repo" "git subtree pull --prefix=dist origin main"
want ask "zsh's =git" "$repo" "=git push origin main"
want allow "zsh's =git, this branch" "$repo" "=git push origin $B"

# A symlink to a repository's config file is that file.
ln -s "$repo/.git/config" "$tmp/config-link"
want_file ask "a symlink to a repository's config" Edit "$repo" "$tmp/config-link"
no_grants

# ==================== round 2: crafted spellings ====================
# Found by review (#89, round 2). $repo holds the grants and $other holds none.
no_grants
grant push merge:5

# A command in a function or a loop body runs wherever the shell stands when
# the body runs, which a cd later in the text can change.
want ask "a push in a function body, called after a cd" "$repo" "f() { $P origin HEAD; }; cd $other; f"
want ask "a merge in a function body, called after a cd" "$repo" "m() { $GH pr merge 5; }; cd $other; m"
want ask "a push in a body opened with the function keyword, called after a cd" "$repo" "function f {
$P origin HEAD
}
cd $other
f"
want ask "a push in a loop body, with a cd after it" "$repo" "for i in 1 2; do $P origin HEAD; cd $other; done"
want ask "a push as a loop's condition, with a cd in the body" "$repo" "while $P origin HEAD; do cd $other; done"
want allow "a push in a loop body, with no cd anywhere" "$repo" "for i in 1; do $P origin $B; done"
want allow "a push in a function body, with no cd anywhere" "$repo" "f() { $P origin $B; }; f"

# A relative -C or --git-dir is relative to wherever a cd has gone.
want ask "a relative -C after a cd" "$repo" "cd $other && git -C . push origin HEAD"
want ask "a relative --git-dir after a cd" "$repo" "cd $other && git --git-dir=.git push origin HEAD"
want allow "a relative -C with no cd" "$repo" "git -C . push origin $B"

# cd \$VAR is followed only when the name is set once, whatever sets it.
for c in "D=$repo; export D=$other; cd \$D && $P origin HEAD" \
  "D=$repo; declare D=$other; cd \$D && $P origin HEAD" \
  "D=$repo; read D <<< $other; cd \$D && $P origin HEAD" \
  "D=$repo; printf -v D %s $other; cd \$D && $P origin HEAD" \
  "D=$repo; for D in $other; do :; done; cd \$D && $P origin HEAD" \
  "D=$repo; D+=/../other; cd \$D && $P origin HEAD"; do
  want ask "a variable set twice: $c" "$plain" "$c"
done
want allow "a variable set once" "$plain" "D=$repo; cd \$D && $P origin $B"

# More ways to set a variable that moves git or gh, and the check holds from a
# repository whose own policy is off.
want ask "export GIT_DIR+=" "$repo" "export GIT_DIR+=$other/.git; $P origin HEAD"
want ask "read GIT_DIR" "$repo" "read GIT_DIR <<< $other/.git; $P origin HEAD"
want ask "a default assignment to GIT_DIR" "$repo" ": \${GIT_DIR:=$other/.git}; $P origin HEAD"
want ask "printf -v GIT_DIR" "$repo" "printf -v GIT_DIR %s $other/.git; $P origin HEAD"
want ask "read GH_REPO before gh" "$repo" "read GH_REPO <<< o/r; $GH pr merge 5"
want ask "a for loop over GIT_DIR" "$repo" "for GIT_DIR in $other/.git; do :; done; $P origin HEAD"
want ask "a select over GH_REPO" "$repo" "select GH_REPO in o/r; do break; done; $GH pr merge 5"
want ask "CDPATH before a cd" "$tmp" "CDPATH=$tmp/elsewhere; cd repo; $P origin HEAD"
git -C "$repo" config llmctx.outwardPolicy off
want ask "GIT_DIR exported, from a repository whose policy is off" "$repo" "export GIT_DIR=$other/.git; $P origin HEAD"
want ask "GIT_DIR exported before a grant write, from a repository whose policy is off" "$repo" "export GIT_DIR=$other/.git; git config --add branch.feature/y.llmctx""Grant push"
git -C "$repo" config --unset llmctx.outwardPolicy

# A wrapper flag that changes directory before the command runs.
want ask "env --chdir" "$repo" "env --chdir=$other $P origin HEAD"
want ask "env --chdir before gh" "$repo" "env --chdir=$other $GH pr merge 5"
want ask "sudo --chdir" "$repo" "sudo --chdir=$other $P origin HEAD"
want ask "sudo -D" "$repo" "sudo -D $other $P origin HEAD"
want ask "sudo -i" "$repo" "sudo -i $P origin HEAD"

# 9&> is the argument 9 and a redirection, not file descriptor 9.
want ask "a number glued to &>" "$repo" "$GH pr merge 9&>/dev/null"
want allow "the granted number glued to &>" "$repo" "$GH pr merge 5&>/dev/null"
no_grants

# A # inside [[ ]] is not a comment, so what follows it is still read.
want ask "a push after # inside [[ ]]" "$repo" "[[ \$x =~ (a|b)# ]] || git \\
push origin main"
want ask "a policy change after # inside [[ ]]" "$repo" "[[ \$x =~ (a|b)# ]] || git \\
config $PK off"
want ask "a merge after # inside [[ ]]" "$repo" "[[ \$x =~ (a|b)# ]] || FOO=\"a b\" $GH pr merge 5 --admin"
want allow "a comment after ]] is still a comment" "$repo" "[[ -n \$x ]] # then $P origin main"
# A gh read or a call for help is not a write that a write may pair with.
want ask "a gh api write after a gh api read" "$repo" "$GH \\
api user; [[ \$x =~ (a|b)# ]] && $GH api -X DELETE repos/o/r/git/refs/heads/x"
want ask "a merge after a call for help" "$repo" "$GH \\
pr merge --help; [[ \$x =~ (a|b)# ]] || $GH pr merge 5 --admin"

# A git subcommand or a config key that is not written out.
want ask "an escape in the subcommand" "$repo" "git \$'\\x70ush' origin main"
want ask "a glob as the subcommand" "$repo" "git pus[h] origin main"
want ask "a star as the subcommand" "$repo" "git p* origin main"
want ask "a brace as the subcommand" "$repo" "git {push,} origin main"
want ask "an escape in the policy key" "$repo" "git config llmctx.\$'outwardP\\x6flicy' off"
want ask "an escape in the grant key" "$repo" "git config --add branch.$B.\$'llmctx\\x47rant' push"
want allow "a key in a variable that is only read" "$repo" "git config --get \"branch.\$b.remote\""
want allow "a subcommand written out, with a variable after it" "$repo" "git --no-pager log \"\$ref\""
want allow "git -C with a variable" "$repo" "git -C \"\$dir\" status"

# The reader stopping part of the way through asks, whatever it printed.
fakebin="$tmp/fakebin"
mkdir -p "$fakebin"
printf '%s\n' '#!/bin/sh' \
  '# Stands in for an awk that dies part of the way through the reader.' \
  'for a in "$@"; do case "$a" in *"function unquote"*) printf "0\t-\t;\techo partial\n"; exit 1 ;; esac; done' \
  "exec $(command -v awk) \"\$@\"" >"$fakebin/awk"
chmod +x "$fakebin/awk"
got="$(payload "$repo" "$P origin main" | PATH="$fakebin:$PATH" "$GATE_BASH" "$HOOK" 2>/dev/null || true)"
[[ "$(printf '%s' "$got" | jq -r '.hookSpecificOutput.permissionDecision')" == ask ]] ||
  fail "a reader that stops early: expected ask, got $got"
grep -q 'could not read this command' <<<"$got" || fail "a reader that stops early does not say so: $got"

# What the prompts say, continued.
grant push
reason="$(reason_of "$repo" "op run -- $P origin $B")"
grep -q 'is not the command it starts with' <<<"$reason" || fail "a wrapped command is not told why it asks: $reason"
reason="$(reason_of "$repo" "$GH api repos/\$OWNER/\$REPO/pulls")"
grep -q 'quote the argument' <<<"$reason" || fail "an unquoted gh api argument is not told to quote it: $reason"
reason="$(reason_of "$other" "if false; then cd $repo; fi; $P")"
grep -q 'directory change' <<<"$reason" || fail "a cd the gate does not follow is not named: $reason"
grep -q 'on its own' <<<"$reason" || fail "a cd the gate does not follow is not told what to do: $reason"
no_grants
reason="$(reason_of "$repo" "$GH pr merge --squash")"
if grep -q 'merge:<' <<<"$reason"; then fail "the merge hint can be pasted as a redirection: $reason"; fi
grep -q 'with the number' <<<"$reason" || fail "an unnumbered merge is not told to name the pull request: $reason"

# ======================= a protected branch =======================
# A grant is removed only with its branch, and a protected branch is never
# deleted, so a grant written there would stand for good (#211). No grant
# counts on one: every covered action there gets the policy, whatever the
# branch holds. "Protected" is what it is to the branch gate, the names in
# llmctx.protectedBranches.
prot="$tmp/protected"
git init --quiet "$prot"
git -C "$prot" symbolic-ref HEAD refs/heads/main
git -C "$prot" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
git -C "$prot" config --add branch.main.llmctxGrant push
want ask "a granted push on a protected branch" "$prot" "$P origin main"

# Each grant in the vocabulary, with the command it covers anywhere else.
protected_cases() { # <expected> <branch> <description>
  want "$1" "push, $3" "$prot" "$P origin $2"
  want "$1" "a bare push, $3" "$prot" "$P"
  want "$1" "pr:new, $3" "$prot" "$GH pr create --fill"
  want "$1" "pr:N, $3" "$prot" "$GH pr comment 12 --body x"
  want "$1" "pr:N with no number named, $3" "$prot" "$GH pr edit --title t"
  want "$1" "issue:N, $3" "$prot" "$GH issue comment 89 --body x"
  want "$1" "merge:N, $3" "$prot" "$GH pr merge 12 --squash"
  want "$1" "merge:N with no number named, $3" "$prot" "$GH pr merge --squash"
}
for v in pr:new pr:12 issue:89 merge:12; do
  git -C "$prot" config --add branch.main.llmctxGrant "$v"
done
protected_cases ask main "granted on a protected branch"
# Under deny it is refused: that is the policy's answer, and no grant changes
# it there. remind is ask, and off is silent, as everywhere.
git -C "$prot" config llmctx.outwardPolicy deny
protected_cases deny main "granted on a protected branch, under deny"
git -C "$prot" config llmctx.outwardPolicy remind
protected_cases ask main "granted on a protected branch, under remind"
git -C "$prot" config llmctx.outwardPolicy off
protected_cases allow main "granted on a protected branch, under off"
git -C "$prot" config --unset llmctx.outwardPolicy

# The same grants on a branch that is not protected cover what they covered
# before, in the same repository and under either policy.
git -C "$prot" checkout -q -b feature/z
for v in push pr:new pr:12 issue:89 merge:12; do
  git -C "$prot" config --add branch.feature/z.llmctxGrant "$v"
done
protected_cases allow feature/z "granted on a branch that is not protected"
git -C "$prot" config llmctx.outwardPolicy deny
protected_cases allow feature/z "granted on a branch that is not protected, under deny"
git -C "$prot" config --unset llmctx.outwardPolicy
# A detached HEAD is no branch at all, protected or not: it asks as it did,
# and for the reason it gave.
git -C "$prot" checkout -q --detach main
want ask "a detached HEAD at a protected branch's commit" "$prot" "$P origin main"
reason="$(reason_of "$prot" "$P origin HEAD")"
grep -q 'no branch is checked out there' <<<"$reason" || fail "a detached HEAD is not told it has no branch: $reason"
git -C "$prot" checkout -q main

# The list is the repository's own. master is in the built-in one too.
git -C "$prot" checkout -q -b master
git -C "$prot" config --add branch.master.llmctxGrant push
want ask "master is protected where nothing says otherwise" "$prot" "$P origin master"
git -C "$prot" checkout -q -b trunk
git -C "$prot" config --add branch.trunk.llmctxGrant push
want allow "a branch the built-in list does not name" "$prot" "$P origin trunk"
# Repo-local git config...
git -C "$prot" config llmctx.protectedBranches "trunk release"
want ask "a branch the repository's own list names" "$prot" "$P origin trunk"
git -C "$prot" checkout -q main
want allow "main, where the repository's own list leaves it out" "$prot" "$P origin main"
git -C "$prot" config --unset llmctx.protectedBranches
# ...the committed policy...
printf '%s\n' '{"schemaVersion": 1, "protectedBranches": ["trunk", "release"]}' >"$prot/.llmctx.json"
want allow "main, where the committed list leaves it out" "$prot" "$P origin main"
git -C "$prot" checkout -q trunk
want ask "a branch the committed list names" "$prot" "$P origin trunk"
rm -f "$prot/.llmctx.json"
# ...and global git config, in that order.
git config --global llmctx.protectedBranches "trunk"
want ask "a branch the global list names" "$prot" "$P origin trunk"
printf '%s\n' '{"schemaVersion": 1, "protectedBranches": ["main"]}' >"$prot/.llmctx.json"
want allow "the committed list outranks the global one" "$prot" "$P origin trunk"
git -C "$prot" config llmctx.protectedBranches "trunk"
want ask "repo-local outranks the committed list" "$prot" "$P origin trunk"
git -C "$prot" config --unset llmctx.protectedBranches
git config --global --unset llmctx.protectedBranches
rm -f "$prot/.llmctx.json"
want allow "the built-in list again" "$prot" "$P origin trunk"
git -C "$prot" checkout -q main
want ask "and main protected again" "$prot" "$P origin main"

# A list the gate cannot resolve protects every branch. That gets the policy,
# and never allows: feature/z holds a grant for each of these.
git -C "$prot" checkout -q feature/z
unresolved() { # <description>
  want ask "push, $1" "$prot" "$P origin feature/z"
  want ask "issue:N, $1" "$prot" "$GH issue comment 89 --body x"
  reason="$(reason_of "$prot" "$P origin feature/z")"
  grep -q 'protected branches' <<<"$reason" || fail "$1: the reason does not name the protected branches: $reason"
  grep -q 'could not be resolved' <<<"$reason" || fail "$1: the reason does not say the list could not be resolved: $reason"
  if grep -q 'config --add' <<<"$reason"; then fail "$1: the reason offers a grant that would not count: $reason"; fi
}
printf '%s\n' '{"schemaVersion": 1, "protectedBranches": "main"}' >"$prot/.llmctx.json"
unresolved "where the committed list is not a list"
printf '%s\n' '{"schemaVersion": 1, "protectedBranches": []}' >"$prot/.llmctx.json"
unresolved "where the committed list is empty"
printf '%s\n' '{not json' >"$prot/.llmctx.json"
unresolved "where the policy file is not JSON"
# The list is resolved with the rest of the file, so a value the library
# rejects in another key leaves it unresolved too: a branch key, and, unlike
# for the branch gate since #323, a key the branch rule does not read.
printf '%s\n' '{"schemaVersion": 1, "mergePolicy": "review_and_merge"}' >"$prot/.llmctx.json"
unresolved "where the policy file has a bad value in a key outside the branch rule"
grep -q 'invalid mergePolicy' <<<"$reason" || fail "the reason does not say what is wrong with the policy file: $reason"
printf '%s\n' '{"schemaVersion": 1, "branchPolicy": "stirct"}' >"$prot/.llmctx.json"
unresolved "where the policy file has a bad value in another key"
grep -q 'invalid branchPolicy' <<<"$reason" || fail "the reason does not say what is wrong with the policy file: $reason"
git -C "$prot" config llmctx.outwardPolicy deny
want deny "a list that cannot be resolved, under deny" "$prot" "$P origin feature/z"
# No branch is unprotected there, so the refusal points at the list, not at a
# grant and not at another branch.
reason="$(reason_of "$prot" "$P origin feature/z")"
grep -q 'No grant counts until the protected branches resolve' <<<"$reason" || fail "a refusal under a list that cannot be resolved does not say what has to be mended: $reason"
if grep -q -e 'until a grant' -e 'from a branch that is not protected' <<<"$reason"; then
  fail "a refusal under a list that cannot be resolved points at a grant or at another branch: $reason"
fi
git -C "$prot" config llmctx.outwardPolicy off
want allow "a list that cannot be resolved, under off" "$prot" "$P origin feature/z"
git -C "$prot" config --unset llmctx.outwardPolicy
rm -f "$prot/.llmctx.json"
git -C "$prot" config llmctx.protectedBranches ""
unresolved "where the repository's own list is empty"
git -C "$prot" config --unset llmctx.protectedBranches
want allow "the list resolved again" "$prot" "$P origin feature/z"
git -C "$prot" checkout -q main

# The prompt says why it asks, and names the list and where it came from. It
# does not offer a grant: one written there would not count either.
no_grant_offered() { # <description> <reason>
  grep -q 'main is a protected branch' <<<"$2" || fail "$1: the reason does not say the branch is protected: $2"
  grep -q 'no grant counts' <<<"$2" || fail "$1: the reason does not say that no grant counts there: $2"
  grep -q 'protectedBranches = main master, source: built-in' <<<"$2" || fail "$1: the reason does not name the list and its source: $2"
  if grep -q -e 'config --add' -e 'it needs' -e 'grant to add' -e 'until a grant' -e 'for a grant' <<<"$2"; then
    fail "$1: the reason offers a grant on a protected branch: $2"
  fi
}
for c in "$P origin main" "$GH pr comment 12 --body x" "$GH issue close 89" "$GH pr merge 12 --squash" \
  "$GH pr merge --squash" "$GH pr comment --body x" "$GH pr create --fill"; do
  no_grant_offered "granted, $c" "$(reason_of "$prot" "$c")"
done
git -C "$prot" config --unset-all branch.main.llmctxGrant
for c in "$P origin main" "$GH pr comment 12 --body x" "$GH issue close 89" "$GH pr merge 12 --squash" \
  "$GH pr merge --squash" "$GH pr comment --body x" "$GH pr create --fill"; do
  want ask "not granted, on a protected branch: $c" "$prot" "$c"
  no_grant_offered "not granted, $c" "$(reason_of "$prot" "$c")"
done
# Under ask the prompt ends as any other does: approving it is the way through.
reason="$(reason_of "$prot" "$P origin main")"
grep -q 'If this is what you meant, approve it' <<<"$reason" || fail "the prompt on a protected branch does not say it can be approved: $reason"
# Under deny no grant would lift the refusal, so it does not point at one. It
# says where the action can run.
git -C "$prot" config llmctx.outwardPolicy deny
for c in "$P origin main" "$GH issue comment 89 --body x" "$GH pr merge 12 --squash"; do
  reason="$(reason_of "$prot" "$c")"
  no_grant_offered "under deny, $c" "$reason"
  grep -q 'The policy here is deny, so this is refused' <<<"$reason" || fail "a refusal on a protected branch does not name the policy: $reason  [cmd: $c]"
  grep -q 'Grants do not count on a protected branch' <<<"$reason" || fail "a refusal on a protected branch does not say that grants do not count there: $reason  [cmd: $c]"
  grep -q 'from a branch that is not protected, or be done by the owner' <<<"$reason" || fail "a refusal on a protected branch does not say where the action can run: $reason  [cmd: $c]"
done
git -C "$prot" config --unset llmctx.outwardPolicy
# A command no grant would have covered anywhere gets the same answer there.
# What stands in its way on a protected branch is the branch, not its shape,
# so neither the prompt nor the refusal sends the reader after a grant.
shapes=("op run -- $P origin main" "$P --force origin main" "$P origin \$BRANCH"
  "$GH pr comment 12 --no-such-flag x" "$GH pr merge 12 -R o/r" "$GH issue create --title t --body b"
  "$GH api -X POST repos/o/r/issues" "git subtree push --prefix=dist origin main"
  "git commit -m \"\$(cat <<'EOF'
The subject
EOF
)\" && $P origin main")
for c in "${shapes[@]}"; do
  want ask "on a protected branch: $c" "$prot" "$c"
  no_grant_offered "on a protected branch, $c" "$(reason_of "$prot" "$c")"
done
git -C "$prot" config llmctx.outwardPolicy deny
for c in "${shapes[@]}"; do
  want deny "on a protected branch, under deny: $c" "$prot" "$c"
  reason="$(reason_of "$prot" "$c")"
  no_grant_offered "on a protected branch, under deny, $c" "$reason"
  grep -q 'Grants do not count on a protected branch' <<<"$reason" || fail "a refusal on a protected branch does not say that grants do not count there: $reason  [cmd: $c]"
done
git -C "$prot" config --unset llmctx.outwardPolicy
# Off a protected branch each of those keeps the reason it had.
reason="$(reason_of "$repo" "op run -- $P origin $B")"
grep -q 'Run it directly for a grant to cover it' <<<"$reason" || fail "a wrapped push off a protected branch lost its reason: $reason"
if grep -q 'protected' <<<"$reason"; then fail "a wrapped push off a protected branch is told about protected branches: $reason"; fi
# Off a protected branch the refusal still says what would lift it.
git -C "$repo" config llmctx.outwardPolicy deny
reason="$(reason_of "$repo" "$P origin $B")"
grep -q 'refused until a grant covers it' <<<"$reason" || fail "a refusal off a protected branch does not say a grant would lift it: $reason"
grep -q "branch.$B.llmctxGrant\" push" <<<"$reason" || fail "a refusal off a protected branch does not say how to grant it: $reason"
git -C "$repo" config --unset llmctx.outwardPolicy

# Writing a grant for a protected branch still asks, under deny too, and the
# prompt says the grant will not count.
MK="branch.main.llmctx""Grant"
want ask "a grant write for a protected branch" "$prot" "git config --add $MK push"
reason="$(reason_of "$prot" "git config --add $MK push")"
grep -q 'will not count' <<<"$reason" || fail "a grant write for a protected branch is not told the grant will not count: $reason"
grep -q 'main is a protected branch' <<<"$reason" || fail "a grant write for a protected branch is not told why: $reason"
# A guarded key set with -c in front of the grant write does not hide the grant.
reason="$(reason_of "$prot" "git -c llmctx.profile=client config --add $MK push")"
grep -q 'will not count' <<<"$reason" || fail "a -c ahead of a grant write hides that the grant will not count: $reason"
git -C "$prot" config llmctx.outwardPolicy deny
want ask "a grant write for a protected branch, under deny" "$prot" "git config --add $MK push"
git -C "$prot" config --unset llmctx.outwardPolicy
# Each write in the command is told so, in whatever case the key is written.
reason="$(reason_of "$prot" "git config --add $MK push && git config --add \"Branch.main.LLMCTX""GRANT\" pr:new")"
[[ "$(grep -c 'will not count' <<<"$reason")" -eq 2 ]] || fail "two grant writes for a protected branch are not each told: $reason"
# The branch is the one the key names, not the one checked out.
git -C "$prot" checkout -q feature/z
reason="$(reason_of "$prot" "git config --add $MK push")"
grep -q 'will not count' <<<"$reason" || fail "a grant written for a protected branch from another branch is not told: $reason"
git -C "$prot" checkout -q main
reason="$(reason_of "$prot" "git config --add branch.feature/z.llmctx""Grant push")"
if grep -q 'will not count' <<<"$reason"; then fail "a grant for a branch that is not protected is told it will not count: $reason"; fi
reason="$(reason_of "$repo" "git config --add $K push")"
if grep -q 'will not count' <<<"$reason"; then fail "a grant for $B is told it will not count: $reason"; fi
# It is the list of the repository the write runs in.
git -C "$prot" config llmctx.protectedBranches trunk
reason="$(reason_of "$plain" "git -C $prot config --add branch.trunk.llmctx""Grant push")"
grep -q 'will not count' <<<"$reason" || fail "a grant for a branch on the repository's own list is not told: $reason"
reason="$(reason_of "$prot" "git config --add $MK push")"
if grep -q 'will not count' <<<"$reason"; then fail "a grant for main, off the repository's own list, is told it will not count: $reason"; fi
git -C "$prot" config --unset llmctx.protectedBranches
# And where the list cannot be resolved, no grant written there counts yet.
printf '%s\n' '{not json' >"$prot/.llmctx.json"
reason="$(reason_of "$prot" "git config --add branch.feature/z.llmctx""Grant push")"
grep -q 'will not count' <<<"$reason" || fail "a grant write under a list that cannot be resolved is not told: $reason"
grep -q 'could not be resolved' <<<"$reason" || fail "a grant write under a list that cannot be resolved is not told why: $reason"
rm -f "$prot/.llmctx.json"

# ============ found by review of #211: which branch a statement runs on ============
# The gate reads the branch before the command runs, and the shell reads it
# when the statement does. A statement in front that can change the branch
# leaves it unknown: feature/z holds every grant these use, and each of them
# would have run on main.
git -C "$prot" checkout -q feature/z
moves=("git checkout main && git merge feature/z && $P" "git checkout main && $P origin HEAD"
  "git switch main && $P origin HEAD" "git checkout main; $P origin HEAD"
  "git symbolic-ref HEAD refs/heads/main && $P origin HEAD" "git checkout main && $GH pr merge 12 --squash"
  "git checkout -q main && $P" "git -C $prot checkout main && $P origin HEAD" "(git checkout main); $P origin HEAD"
  "git checkout main & $P origin HEAD" "sudo git checkout main && $P origin HEAD"
  "op run -- git checkout main && $P origin HEAD" "git checkout -b feature/new && $P -u origin HEAD"
  "git switch -c feature/new && $GH pr create --fill" "$GH pr checkout 7 && $P origin HEAD"
  "f() { $P origin HEAD; }; git checkout main; f" "for i in 1 2; do $P origin HEAD; git checkout main; done"
  "$GH co 7 && $P origin HEAD")
for c in "${moves[@]}"; do
  want ask "a branch change in front: $c" "$prot" "$c"
  reason="$(reason_of "$prot" "$c")"
  grep -q 'can change the branch before this runs' <<<"$reason" || fail "a branch change in front is not named: $reason  [cmd: $c]"
  grep -q 'on its own' <<<"$reason" || fail "a branch change in front is not told what to do: $reason  [cmd: $c]"
done
git -C "$prot" config llmctx.outwardPolicy deny
for c in "${moves[@]}"; do
  want deny "a branch change in front, under deny: $c" "$prot" "$c"
done
git -C "$prot" config llmctx.outwardPolicy off
want allow "a branch change in front, under off" "$prot" "git checkout main && $P origin HEAD"
git -C "$prot" config --unset llmctx.outwardPolicy
# The same commands with nothing in front of them, and a checkout that comes
# after, are covered as they were.
for c in "$P origin HEAD" "$P" "$GH pr merge 12 --squash" "$P origin feature/z && git checkout main" \
  "$P origin feature/z; git switch main" "git symbolic-ref --short HEAD && $P origin feature/z" \
  "git symbolic-ref HEAD 2>/dev/null; $P origin feature/z" "git branch --show-current && $P origin feature/z" \
  "git commit -m 'switch to the new reader' && $P origin feature/z" "git fetch && git rebase origin/main && $P origin feature/z"; do
  want allow "no branch change in front: $c" "$prot" "$c"
done
# A checkout that only restores a file is not told from one that changes the
# branch, so it asks too.
want ask "a path checkout in front" "$prot" "git checkout -- file.txt && $P origin feature/z"
# A worktree made and entered in the same command is not there when the gate
# looks, so its directory is unknown and that asks, as it did.
want ask "a worktree added and entered in front" "$prot" "git worktree add $tmp/wt-new -b feature/wt && cd $tmp/wt-new && $P -u origin HEAD"
git -C "$prot" checkout -q main

# A tag or a remote that shares the branch's name makes git print the branch
# as heads/<name>. It is the same branch, on the same list, and its grants are
# the ones under its own name.
amb="$tmp/ambiguous"
git init --quiet "$amb"
git -C "$amb" symbolic-ref HEAD refs/heads/main
git -C "$amb" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m root
for v in push merge:5 issue:7; do
  git -C "$amb" config --add branch.main.llmctxGrant "$v"
  git -C "$amb" config --add branch.heads/main.llmctxGrant "$v"
done
same_name() { # <description>
  local c
  [[ "$(git -C "$amb" rev-parse --abbrev-ref HEAD)" == "heads/main" ]] || fail "the fixture is not ambiguous, $1"
  for c in "$P origin main" "$P origin HEAD" "$P" "$GH pr merge 5 --squash" "$GH issue comment 7 --body x"; do
    want ask "$1: $c" "$amb" "$c"
    reason="$(reason_of "$amb" "$c")"
    grep -q 'main is a protected branch' <<<"$reason" || fail "$1: the branch is not read as main: $reason  [cmd: $c]"
  done
  git -C "$amb" config llmctx.outwardPolicy deny
  for c in "$P origin main" "$P origin HEAD" "$P" "$GH pr merge 5 --squash" "$GH issue comment 7 --body x"; do
    want deny "$1, under deny: $c" "$amb" "$c"
  done
  git -C "$amb" config --unset llmctx.outwardPolicy
}
git -C "$amb" tag main
same_name "a tag named as the protected branch"
git -C "$amb" tag -d main >/dev/null
git -C "$amb" remote add main https://example.invalid/r.git
git -C "$amb" update-ref refs/remotes/main/main HEAD
git -C "$amb" remote set-head main main
same_name "a remote named as the protected branch"
# A key spelled heads/main is a grant for a branch of that name, which is not
# this one: the write asks as any grant write does, and says nothing more.
reason="$(reason_of "$amb" "git config --add branch.heads/main.llmctx""Grant push")"
grep -q 'branch.heads/main.llmctxGrant = push' <<<"$reason" || fail "a grant write under the other spelling does not name its key: $reason"
if grep -q 'will not count' <<<"$reason"; then fail "a grant for a branch named heads/main is told about main: $reason"; fi
# Off the list the same holds the other way: the branch's own grant counts
# whatever shares its name, and one under the other spelling does not.
git -C "$amb" checkout -q -b feature/amb
git -C "$amb" tag feature/amb
git -C "$amb" config --add branch.heads/feature/amb.llmctxGrant push
want ask "a grant under the heads/ spelling only" "$amb" "$P origin HEAD"
git -C "$amb" config --add branch.feature/amb.llmctxGrant push
want allow "a branch off the list that shares a tag's name" "$amb" "$P origin HEAD"
# An unborn branch is still no branch to the gate, protected name or not, and
# a detached HEAD is none either.
unborn="$tmp/unborn"
git init --quiet "$unborn"
for b in main feature/u; do
  git -C "$unborn" symbolic-ref HEAD "refs/heads/$b"
  git -C "$unborn" config --add "branch.$b.llmctxGrant" push
  want ask "an unborn branch, $b" "$unborn" "$P origin HEAD"
  reason="$(reason_of "$unborn" "$P origin HEAD")"
  grep -q 'no branch is checked out there' <<<"$reason" || fail "an unborn $b is not told it has no branch: $reason"
done
git -C "$amb" checkout -q --detach
reason="$(reason_of "$amb" "$P origin HEAD")"
grep -q 'no branch is checked out there' <<<"$reason" || fail "a detached HEAD beside a tag is not told it has no branch: $reason"
# A branch whose own name begins heads/ or refs/ holds no grant the gate
# counts. git reads the destination `heads/main` as the remote's main, so the
# "own ref" of such a branch would be the protected one.
git -C "$amb" config llmctx.outwardPolicy deny
git -C "$amb" checkout -q -b heads/main
git -C "$amb" config --add branch.heads/main.llmctxGrant push
want deny "a branch named heads/main, pushing to that name" "$amb" "$P origin HEAD:heads/main"
want deny "a branch named heads/main, a bare push" "$amb" "$P origin HEAD"
git -C "$amb" update-ref refs/heads/refs/heads/main HEAD
git -C "$amb" symbolic-ref HEAD refs/heads/refs/heads/main
git -C "$amb" config --add branch.refs/heads/main.llmctxGrant push
want deny "a branch named refs/heads/main, pushing to that name" "$amb" "$P origin HEAD:refs/heads/main"
git -C "$amb" config --unset llmctx.outwardPolicy

# ============ found by review of #211: which list a statement gets ============
# Inside a git directory there is no work tree to look for .llmctx.json in, and
# the list would fall back to the built-in one. develop is protected here by
# the committed list alone, so from in there the list counts as unresolved and
# no grant counts, on any branch.
inside="$tmp/inside"
git init --quiet "$inside"
git -C "$inside" symbolic-ref HEAD refs/heads/main
printf '%s\n' '{"schemaVersion": 1, "protectedBranches": ["main", "develop"]}' >"$inside/.llmctx.json"
git -C "$inside" add .llmctx.json
git -C "$inside" -c user.email=t@example.com -c user.name=T commit -q -m root
git -C "$inside" checkout -q -b feature/in
git -C "$inside" config --add branch.feature/in.llmctxGrant push
git -C "$inside" checkout -q -b develop
git -C "$inside" config --add branch.develop.llmctxGrant push
git -C "$inside" config --add branch.develop.llmctxGrant issue:7
want ask "the committed list, from the work tree" "$inside" "$P origin develop"
git_dir_cases() { # <expected> <branch> <description>
  want "$1" "$3: cd .git, then push" "$inside" "cd .git && $P origin HEAD"
  want "$1" "$3: git -C <repo>/.git" "$plain" "git -C $inside/.git push origin $2"
  want "$1" "$3: the session stands in .git" "$inside/.git" "$P origin $2"
  want "$1" "$3: the session stands in .git/refs" "$inside/.git/refs" "$P origin $2"
}
git_dir_cases ask develop "inside the git directory"
want ask "inside the git directory: gh" "$inside/.git" "$GH issue comment 7 --body x"
want ask "--git-dir=<repo>/.git, from outside" "$plain" "git --git-dir=$inside/.git push origin develop"
reason="$(reason_of "$inside/.git" "$P origin develop")"
grep -q 'could not be resolved' <<<"$reason" || fail "inside the git directory the list is not said to be unresolved: $reason"
grep -q 'git directory' <<<"$reason" || fail "inside the git directory the reason does not say where it runs: $reason"
git -C "$inside" config llmctx.outwardPolicy deny
git_dir_cases deny develop "inside the git directory, under deny"
git -C "$inside" config --unset llmctx.outwardPolicy
git -C "$inside" checkout -q feature/in
want allow "a branch off the list, from the work tree" "$inside" "$P origin feature/in"
want allow "--git-dir=<repo>/.git, a branch off the list" "$plain" "git --git-dir=$inside/.git push origin feature/in"
git_dir_cases ask feature/in "inside the git directory, a branch off the list"
git -C "$inside" checkout -q develop
# The committed policy is out of reach from in there too. An `off` from global
# config is then not known to be the repository's answer, so it asks. Repo-local
# config outranks the committed policy and can be read, so its `off` stands.
git config --global llmctx.outwardPolicy off
printf '%s\n' '{"schemaVersion": 1, "outwardPolicy": "deny", "protectedBranches": ["main", "develop"]}' >"$inside/.llmctx.json"
want deny "the committed policy, from the work tree" "$inside" "$P origin develop"
git_dir_cases ask develop "inside the git directory, where only global config says off"
want ask "a grant write inside the git directory, where only global config says off" "$inside/.git" "git config --add branch.feature/in.llmctx""Grant pr:new"
reason="$(reason_of "$inside/.git" "$P origin develop")"
grep -q 'committed policy cannot be read' <<<"$reason" || fail "inside the git directory the policy is not said to be out of reach: $reason"
git -C "$inside" config llmctx.outwardPolicy off
git_dir_cases allow develop "inside the git directory, where repo-local config says off"
want allow "off, from the work tree" "$inside" "$P origin develop"
git -C "$inside" config --unset llmctx.outwardPolicy
want allow "global off outside any repository's git directory" "$other" "$P"
git config --global --unset llmctx.outwardPolicy
git -C "$inside" checkout -q -- .llmctx.json
# A bare repository has no work tree and no policy file to miss: its list is
# its own config, global config or the built-in one, as before.
bareclone="$tmp/bareclone.git"
git clone --quiet --bare "$inside" "$bareclone"
git -C "$bareclone" config --add branch.develop.llmctxGrant push
git -C "$bareclone" config --add branch.main.llmctxGrant push
want allow "a bare repository, a branch its list does not name" "$plain" "git -C $bareclone push origin develop"
git -C "$bareclone" symbolic-ref HEAD refs/heads/main
want ask "a bare repository, a branch the built-in list names" "$plain" "git -C $bareclone push origin main"
git -C "$bareclone" config llmctx.protectedBranches develop
want allow "a bare repository, off its own list" "$plain" "git -C $bareclone push origin main"

# A list with no name in it protects nothing, so it counts as one that does
# not resolve: every branch is protected until it holds a name.
git -C "$prot" checkout -q feature/z
git -C "$prot" config llmctx.protectedBranches " "
unresolved "where the repository's own list is a space"
grep -q 'holds no branch name' <<<"$reason" || fail "a list of one space is not said to hold no name: $reason"
git -C "$prot" config llmctx.protectedBranches "$(printf '\t')"
unresolved "where the repository's own list is a tab"
git -C "$prot" config --unset llmctx.protectedBranches
printf '%s\n' '{"schemaVersion": 1, "protectedBranches": [" "]}' >"$prot/.llmctx.json"
unresolved "where the committed list is a space"
rm -f "$prot/.llmctx.json"
want allow "the list holding names again" "$prot" "$P origin feature/z"
git -C "$prot" checkout -q main

# ============ found by review of #211: what a refusal offers ============
# "Until a grant covers it" is said only where the answer names a grant to
# write. A refusal with none to name ends at "refused", on a protected branch
# and off one: quoted text that reads as a command, a directory the gate
# cannot follow, a branch change in front, a command no grant covers.
plain_refusal() { # <description> <cwd> <command>
  want deny "$1" "$2" "$3"
  reason="$(reason_of "$2" "$3")"
  grep -q 'The policy here is deny, so this is refused\.$' <<<"$reason" || fail "$1: the refusal does not end at refused: $reason"
  if grep -q -e 'until a grant' -e 'config --add' <<<"$reason"; then fail "$1: the refusal points at a grant: $reason"; fi
}
git -C "$prot" config llmctx.outwardPolicy deny
plain_refusal "quoted text that reads as a push, on a protected branch" "$prot" "git commit -m \"see ($P origin main)\""
plain_refusal "a cd the gate cannot follow, on a protected branch" "$prot" "cd \"\$SOMEWHERE\" && $P origin main"
git -C "$prot" config --unset llmctx.outwardPolicy
git -C "$repo" config llmctx.outwardPolicy deny
grant push merge:5
plain_refusal "quoted text that reads as a push" "$repo" "git commit -m \"see ($P origin main)\""
plain_refusal "a cd the gate cannot follow" "$repo" "cd \"\$SOMEWHERE\" && $P origin $B"
plain_refusal "a branch change in front" "$repo" "git checkout main && $P origin HEAD"
plain_refusal "a command no grant covers" "$repo" "$GH issue create --title t --body b"
plain_refusal "a wrapped push" "$repo" "op run -- $P origin $B"
plain_refusal "an unnumbered merge with no merge grant to name" "$repo" "$GH pr merge --squash --admin"
no_grants
# With a grant to name, it still says what would lift it.
reason="$(reason_of "$repo" "$GH pr comment 12 --body x")"
grep -q 'refused until a grant covers it' <<<"$reason" || fail "a refusal with a grant to name does not say a grant would lift it: $reason"
grep -q "branch.$B.llmctxGrant\" pr:12" <<<"$reason" || fail "a refusal with a grant to name does not name it: $reason"
git -C "$repo" config --unset llmctx.outwardPolicy

# ======================= MUST STAY SILENT =======================
# Not covered, whatever is or is not granted. Each of these asking is what
# would get the gate switched off.
want allow "status" "$repo" "git status"
want allow "commit" "$repo" "git commit -m 'push the button'"
want allow "a message naming a push" "$repo" "git commit -m 'then $P origin main'"
want ask "an unquoted push after echo is not told from a wrapped one" "$repo" "echo $P origin main"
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

# ======================= merge holds (#428) =======================
# Before a merge the gate reads the pull request's comments and applies the
# hold rules of review-merge-queue step 1. A standing hold asks, and the answer
# quotes it, even where a merge:N grant covers the merge.
no_grants
grant merge:12
M="$GH pr merge 12 --squash"
SHA="0123456789abcdef0123456789abcdef01234567"
ONE="Agent: claude-code one"
TWO="Agent: claude-code two"
# The whole answer for one run of the hook, so a case that waits on the stub
# waits once.
answer_of() { # <cwd> <command>
  payload "$1" "$2" | "$GATE_BASH" "$HOOK" 2>"$tmp/stderr"
}
says() { # <description> <reason> <text>...
  local d="$1" r="$2" t
  shift 2
  for t in "$@"; do
    grep -qF -- "$t" <<<"$r" || fail "$d: the reason does not say '$t': $r"
  done
}

: >"$tmp/gh-calls"
want allow "a pull request with no comments leaves the grant to decide" "$repo" "$M"
grep -qx 'pr view 12 --json number,url,comments' "$tmp/gh-calls" ||
  fail "the gate did not read pull request 12's comments: $(cat "$tmp/gh-calls")"

gh_says me "The queue is fixing this.

Merge hold: fix round by one

$ONE"
want ask "a standing hold under merge:12" "$repo" "$M"
reason="$(reason_of "$repo" "$M")"
says "a standing hold" "$reason" 'Merge hold: fix round by one' "$ONE" "$PR_URL#issuecomment-1" "$PR_URL"
if grep -q 'no grant on the branch covers' <<<"$reason"; then fail "a granted merge under a hold is called uncovered: $reason"; fi

# The same hold where the merge already asks: the prompt shows it there too.
no_grants
want ask "a standing hold with no grant" "$repo" "$M"
reason="$(reason_of "$repo" "$M")"
says "a hold with no grant" "$reason" 'Merge hold: fix round by one' 'it needs the grant `merge:12`'
want ask "a standing hold, --admin" "$repo" "$M --admin"
says "a hold, --admin" "$(reason_of "$repo" "$M --admin")" 'Merge hold: fix round by one'
says "a hold, --delete-branch" "$(reason_of "$repo" "$M -d")" 'Merge hold: fix round by one'
grant merge:12

# Lifted by a later release with the same signature, and by nothing else.
gh_says me "Merge hold: fix round by one

$ONE" me "Done.

Merge hold released: fix round by one

$ONE"
want allow "a hold lifted by its own session's release" "$repo" "$M"
gh_says me "Merge hold: fix round by one

$ONE" me "Merge hold released: fix round by one

$TWO"
want ask "a release signed by another session lifts nothing" "$repo" "$M"
gh_says me "Merge hold: fix round by one

$ONE" me "Merge hold released: fix round by one"
want ask "an unsigned release does not lift a signed hold" "$repo" "$M"
gh_says me "Merge hold: wait for the owner" me "Merge hold released: the owner answered"
want allow "an unsigned release lifts an unsigned hold" "$repo" "$M"
gh_says me "Merge hold: wait for the owner" me "Merge hold released: fix round by one

$ONE"
want ask "a signed release does not lift an unsigned hold" "$repo" "$M"
says "an unsigned hold" "$(reason_of "$repo" "$M")" 'Merge hold: wait for the owner' 'unsigned'
gh_says me "Merge hold released: fix round by one

$ONE" me "Merge hold: fix round by one

$ONE"
want ask "a release posted before the hold does not lift it" "$repo" "$M"
gh_says me "Merge hold: fix round by one
Merge hold released: fix round by one

$ONE"
want ask "a release in the hold's own comment does not lift it" "$repo" "$M"

# Hold and release lines count only from the account gh is signed in as and
# from the repository's owner.
gh_says other "Merge hold: an outside commenter says no

$ONE"
want allow "a hold by an untrusted author is ignored" "$repo" "$M"
gh_says owner "Merge hold: fix round by one

$ONE" other "Merge hold released: fix round by one

$ONE"
want ask "a release by an untrusted author lifts nothing" "$repo" "$M"
gh_says owner "Merge hold: not before Monday"
want ask "a hold by the repository owner counts" "$repo" "$M"

# The owner's unsigned `all` lifts every hold, a verdict's included. A signed
# one is an agent's, and lifts only that agent's own.
gh_says me "Merge hold: fix round by one

$ONE" me "Verdict.

Merge hold: DO-NOT-MERGE at $SHA

$TWO" owner "Merge hold released: all"
want allow "the owner's unsigned release of all" "$repo" "$M"
gh_says me "Merge hold: fix round by one

$ONE" me "Merge hold: DO-NOT-MERGE at $SHA

$TWO" me "Merge hold released: all

$ONE"
want ask "a signed release of all lifts only its own" "$repo" "$M"
reason="$(reason_of "$repo" "$M")"
says "a signed release of all" "$reason" "Merge hold: DO-NOT-MERGE at $SHA" "$TWO"
if grep -q 'fix round by one`' <<<"$reason"; then fail "a signed release of all left its own hold standing: $reason"; fi
gh_says me "Merge hold: wait for the owner" me "The owner said: Merge hold released: all"
want ask "a release of all that is not the whole line" "$repo" "$M"
gh_says me "Merge hold: fix round by one

$ONE" me "Merge hold released: all
$TWO
then more text"
want ask "a release of all in a comment that carries an Agent line" "$repo" "$M"

# A verdict's hold is lifted by a release line naming the same head, whoever
# signs it, and by no other release.
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE"
want ask "a verdict's hold" "$repo" "$M"
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "CLEAN.

Merge hold released: DO-NOT-MERGE at $SHA

$TWO"
want allow "a CLEAN's release line lifts the verdict's hold, whoever signs it" "$repo" "$M"
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "Merge hold released: DO-NOT-MERGE at ${SHA%7}8

$ONE"
want ask "a release naming another head lifts nothing" "$repo" "$M"
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "Merge hold released: fix round by one

$ONE"
want ask "a release for another reason, signed like the verdict, does not lift its hold" "$repo" "$M"
gh_says me "Merge hold: DO-NOT-MERGE at $SHA
Merge hold: fix round by one

$ONE" me "Merge hold released: DO-NOT-MERGE at $SHA

$ONE"
want ask "a verdict's release lifts no other hold its poster signed" "$repo" "$M"
reason="$(reason_of "$repo" "$M")"
says "the other hold" "$reason" 'Merge hold: fix round by one'
if grep -q 'DO-NOT-MERGE at' <<<"$reason"; then fail "the released verdict hold is still quoted: $reason"; fi

# Each release line naming a head lifts one hold at that head, the earliest.
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "Merge hold: DO-NOT-MERGE at $SHA

$TWO" me "Merge hold released: DO-NOT-MERGE at $SHA

$ONE"
want ask "one release line lifts one of two verdict holds at a head" "$repo" "$M"
reason="$(reason_of "$repo" "$M")"
says "the hold left standing" "$reason" 'DO-NOT-MERGE at' "$PR_URL#issuecomment-2"
if grep -qF "$PR_URL#issuecomment-1" <<<"$reason"; then fail "the release lifted the later of two holds at a head: $reason"; fi
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "Merge hold: DO-NOT-MERGE at $SHA

$TWO" me "Merge hold released: DO-NOT-MERGE at $SHA
Merge hold released: DO-NOT-MERGE at $SHA

$ONE"
want allow "two release lines in one comment lift two verdict holds at a head" "$repo" "$M"
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "Merge hold: DO-NOT-MERGE at $SHA

$TWO" me "Merge hold released: DO-NOT-MERGE at $SHA

$ONE" me "Merge hold released: DO-NOT-MERGE at $SHA

$ONE"
want allow "two release comments lift two verdict holds at a head" "$repo" "$M"
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "Merge hold released: DO-NOT-MERGE at $SHA
Merge hold released: DO-NOT-MERGE at $SHA

$ONE"
want allow "an extra release line for a head is harmless" "$repo" "$M"
# A verdict comment that carries its hold line twice is one verdict, and one
# release line closes it (#448).
gh_says me "Merge hold: DO-NOT-MERGE at $SHA
Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "Merge hold released: DO-NOT-MERGE at $SHA

$TWO"
want allow "a verdict that repeats its hold line is one hold" "$repo" "$M"

# Only a line that starts with the words counts, and a Windows line ending
# changes nothing.
gh_says me "> Merge hold: quoted from elsewhere
The line \`Merge hold: x\` goes in the comment.
  Merge hold: indented"
want allow "hold words that do not start a line" "$repo" "$M"
gh_says me "An example:

\`\`\`
Merge hold: fix round by <session>
\`\`\`"
want ask "a hold line inside a code fence counts" "$repo" "$M"
# A release line inside a fence lifts nothing: a release too many lets a merge
# through, where a hold too many only asks (#448).
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "The CLEAN that closes it must carry this line:

\`\`\`
Merge hold released: DO-NOT-MERGE at $SHA
\`\`\`

$TWO"
want ask "a verdict's release line inside a fence" "$repo" "$M"
gh_says me "Merge hold: fix round by one

$ONE" me "~~~~
Merge hold released: fix round by one
~~~
\`\`\`
Merge hold released: fix round by one
~~~~

$ONE"
want ask "a release line inside a tilde fence a shorter fence does not close" "$repo" "$M"
gh_says me "Merge hold: fix round by one

$ONE" me "\`\`\`
an example left open, which runs to the end of the comment
Merge hold released: fix round by one

$ONE"
want ask "a release line inside a fence that is never closed" "$repo" "$M"
gh_says me "Merge hold: wait for the owner" owner "\`\`\`
Merge hold released: all
\`\`\`"
want ask "the owner's release of all inside a fence" "$repo" "$M"
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "  \`\`\`
Merge hold released: DO-NOT-MERGE at $SHA
\`\`\`
Merge hold released: DO-NOT-MERGE at $SHA

$TWO"
want allow "a release line after the fence closes" "$repo" "$M"
gh_says me "Merge hold: fix round by one

$ONE" me "   \`\`\`
Merge hold released: fix round by one
\`\`\`

$ONE"
want ask "a release line inside a fence opened after three spaces" "$repo" "$M"
gh_says me "Merge hold: fix round by one

$ONE" me "\`\`\`text
Merge hold released: fix round by one
\`\`\`

$ONE"
want ask "a release line inside a fence whose opening has an info string" "$repo" "$M"
# A backtick line whose info string holds a backtick is inline code, not an
# opening, as CommonMark has it. Taken as one, it would close at the real
# opening below and let the fenced release count.
gh_says me "Merge hold: DO-NOT-MERGE at $SHA

$ONE" me "\`\`\`gh pr merge\`\`\` stays blocked until the CLEAN carries:

\`\`\`
Merge hold released: DO-NOT-MERGE at $SHA
\`\`\`

$TWO"
want ask "a release line inside a fence after a line of inline code" "$repo" "$M"
gh_says me $'Merge hold: fix round by one\r\n\r\nAgent: claude-code one\r\n' me $'Merge hold released: fix round by one\r\n\r\nAgent: claude-code one\r\n'
want allow "CRLF line endings" "$repo" "$M"
gh_says me $'Merge hold: fix round by one\r\n\r\nAgent: claude-code one\r\n'
want ask "a hold with CRLF line endings" "$repo" "$M"

# A read that fails, takes too long or cannot be parsed asks, and says the
# pull request was not checked.
gh_says
for mode in fail garbage hang killed; do
  echo "$mode" >"$tmp/gh-mode"
  : >"$tmp/gh-calls"
  # The wait is for the whole command: a second merge behind one that used it
  # up is not read, so many merges cannot hold the hook past its own time.
  c="$M"
  [[ "$mode" != hang ]] || c="$M; $M"
  answer="$(answer_of "$repo" "$c")"
  [[ "$(wc -l <"$tmp/gh-calls")" -eq 1 ]] || fail "a $mode read: expected one call to gh, got: $(cat "$tmp/gh-calls")"
  [[ ! -s "$tmp/stderr" ]] || fail "the hook wrote to stderr on a $mode read: $(cat "$tmp/stderr")"
  [[ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$answer")" == "ask" ]] ||
    fail "a read that ends in $mode does not ask: $answer"
  says "a $mode read" "$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$answer")" \
    'could not check' 'merge holds' 'not checked'
  # The second merge of the hang case is not read: the first used the time.
  [[ "$mode" != hang ]] ||
    says "the merge behind a hang" "$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$answer")" \
      'had spent its five seconds on the merges before it'
done
# What gh said goes into the answer, so the owner can see why.
echo fail >"$tmp/gh-mode"
says "a failed read" "$(reason_of "$repo" "$M")" 'could not resolve to a PullRequest'
echo '{"number": 12, "url": "u"}' >"$tmp/gh-answer"
echo answer >"$tmp/gh-mode"
want ask "an answer with no comments list" "$repo" "$M"
gh_says

# Which pull request, and where: the gate asks gh the way the merge does.
gh_says me "Merge hold: fix round by one

$ONE"
: >"$tmp/gh-calls"
want ask "a hold on the branch's own pull request" "$repo" "$GH pr merge --squash"
grep -qx 'pr view --json number,url,comments' "$tmp/gh-calls" || fail "a merge with no number did not read the branch's own pull request: $(cat "$tmp/gh-calls")"
: >"$tmp/gh-calls"
says "a hold in a named repository" "$(reason_of "$repo" "$M -R o/r")" 'Merge hold: fix round by one'
grep -qx 'pr view 12 -R o/r --json number,url,comments' "$tmp/gh-calls" || fail "a named repository was not the one read: $(cat "$tmp/gh-calls")"
: >"$tmp/gh-calls"
says "a hold in a repository named before the verb" "$(reason_of "$repo" "$GH --repo=o/r pr merge 12")" 'Merge hold: fix round by one'
grep -qx 'pr view 12 -R o/r --json number,url,comments' "$tmp/gh-calls" || fail "a repository named before the verb was not the one read: $(cat "$tmp/gh-calls")"
: >"$tmp/gh-calls"
says "a hold on a pull request named by URL" "$(reason_of "$repo" "$GH pr merge $PR_URL --squash")" 'Merge hold: fix round by one'
grep -qx "pr view $PR_URL --json number,url,comments" "$tmp/gh-calls" || fail "a pull request URL was not the one read: $(cat "$tmp/gh-calls")"
# What the gate cannot read it does not guess at: it says the pull request was
# not checked, and asks gh nothing.
: >"$tmp/gh-calls"
for c in "$GH pr merge \$PR --squash" "$GH pr merge 12 13" "$GH pr merge 12 -R \$REPO" "$GH pr merge 12 --no-such-flag" \
  "cd \$SOMEWHERE && $M" "git checkout other && $GH pr merge --squash" "$GH pr merge $PR_URL/files" \
  "$GH pr merge http://github.com/o/r/pull/12" "GH_TOKEN=\$BOT $M" "export GH_CONFIG_DIR=/elsewhere; $M" \
  "GITHUB_TOKEN=x $M"; do
  want ask "a merge the gate cannot place: $c" "$repo" "$c"
  says "a merge the gate cannot place: $c" "$(reason_of "$repo" "$c")" 'could not check' 'not checked'
done
[[ ! -s "$tmp/gh-calls" ]] || fail "the gate asked gh about a merge it could not read: $(cat "$tmp/gh-calls")"
want ask "a merge by its branch is read" "$repo" "$GH pr merge feature/x --squash"
says "a merge by its branch" "$(reason_of "$repo" "$GH pr merge feature/x --squash")" 'Merge hold: fix round by one'
gh_says
want allow "another gh variable does not stop the read" "$repo" "GH_PAGER=cat $M"
gh_says me "Merge hold: fix round by one

$ONE"
want ask "a numbered merge after a branch change is still read" "$repo" "git checkout other && $M"
says "a numbered merge after a branch change" "$(reason_of "$repo" "git checkout other && $M")" 'Merge hold: fix round by one'

# A hold asks; it never refuses. Under deny a granted merge asks, and one no
# grant covers is refused as before.
git -C "$repo" config llmctx.outwardPolicy deny
want ask "a standing hold under deny, granted" "$repo" "$M"
no_grants
want deny "a standing hold under deny, not granted" "$repo" "$M"
says "a refused merge under a hold" "$(reason_of "$repo" "$M")" 'Merge hold: fix round by one'
grant merge:12
# So does a merge the gate could not check for holds: under deny a granted one
# asks and says it was not checked, and one no grant covers is refused.
for mode in fail garbage; do
  echo "$mode" >"$tmp/gh-mode"
  want ask "a $mode read under deny, granted" "$repo" "$M"
  says "a $mode read under deny, granted" "$(reason_of "$repo" "$M")" 'could not check' 'not checked'
  no_grants
  want deny "a $mode read under deny, not granted" "$repo" "$M"
  grant merge:12
done
want ask "a merge the gate cannot place under deny, granted" "$repo" "GH_TOKEN=x $M"
says "a merge the gate cannot place under deny" "$(reason_of "$repo" "GH_TOKEN=x $M")" 'could not check' 'not checked'
gh_says me "Merge hold: fix round by one

$ONE"
# Under off the gate makes no read and adds nothing.
git -C "$repo" config llmctx.outwardPolicy off
: >"$tmp/gh-calls"
want allow "a standing hold under off" "$repo" "$M"
want allow "a standing hold under off, no number" "$repo" "$GH pr merge --squash"
[[ ! -s "$tmp/gh-calls" ]] || fail "the gate called gh under outwardPolicy off: $(cat "$tmp/gh-calls")"
git -C "$repo" config --unset llmctx.outwardPolicy
# On a protected branch the merge asks whatever is granted, and shows the hold.
want ask "a standing hold on a protected branch" "$prot" "$M"
says "a hold on a protected branch" "$(reason_of "$prot" "$M")" 'Merge hold: fix round by one' 'protected branch'
# A call for help merges nothing, so nothing is read.
: >"$tmp/gh-calls"
want allow "a merge's help" "$repo" "$GH pr merge --help"
[[ ! -s "$tmp/gh-calls" ]] || fail "the gate read comments for a call for help: $(cat "$tmp/gh-calls")"
gh_says
no_grants

[[ "$failures" -eq 0 ]] || exit 1

# ======================= both bash versions =======================
if [[ -n "$other_pass" ]]; then
  if ! wait "$other_pass"; then
    cat "$tmp/other-pass.log" >&2
    exit 1
  fi
  echo "outward gate tests: passed under $(bash -c 'echo "bash $BASH_VERSION"') and /bin/bash $(/bin/bash -c 'echo "$BASH_VERSION"')${OUTWARD_GATE_HOOK:+ (hook under test: $HOOK)}"
else
  echo "outward gate tests: passed${OUTWARD_GATE_HOOK:+ (hook under test: $HOOK)}"
fi
