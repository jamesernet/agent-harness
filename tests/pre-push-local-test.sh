#!/usr/bin/env bash
set -euo pipefail

# bin/git-hooks/pre-push-local.agent-harness, the hook that runs the full suite
# once per push rather than on every commit (#500). It runs against a scratch
# repository whose tests/run.sh is a stub that records each run.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$SCRIPT_DIR/../bin/git-hooks/pre-push-local.agent-harness"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-pre-push-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: >"$GIT_CONFIG_GLOBAL"

fail() {
  echo "pre-push hook test failed: $*" >&2
  exit 1
}

repo="$tmp/repo"
mkdir -p "$repo/tests"
git -C "$repo" init -q
printf '#!/bin/sh\necho run >>"%s/runs"\nexit "${SUITE_EXIT:-0}"\n' "$tmp" >"$repo/tests/run.sh"
chmod +x "$repo/tests/run.sh"
git -C "$repo" add tests/run.sh
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q -m init
sha="$(git -C "$repo" rev-parse HEAD)"
zero=0000000000000000000000000000000000000000

# Stand-ins for ssh: asked for its effective configuration (-G <host>), each
# reports a keepalive interval and records the host it was asked about (#517).
printf '#!/bin/sh\nfor a; do h=$a; done; echo "$h" >"%s/ssh-host"\necho "serveraliveinterval 30"\n' "$tmp" >"$tmp/ssh-alive"
printf '#!/bin/sh\nfor a; do h=$a; done; echo "$h" >"%s/ssh-host"\necho "serveraliveinterval 0"\n' "$tmp" >"$tmp/ssh-idle"
printf '#!/bin/sh\nexit 255\n' >"$tmp/ssh-broken"
chmod +x "$tmp/ssh-alive" "$tmp/ssh-idle" "$tmp/ssh-broken"
unset GIT_SSH
export GIT_SSH_COMMAND="$tmp/ssh-alive"
url=git@example.invalid:r.git

push() { # push <stdin text>: runs the hook from the repository, as git does
  rm -f "$tmp/runs"
  (cd "$repo" && printf '%s' "$1" | "$HOOK" origin "$url") 2>"$tmp/err"
}
runs() { if [[ -f "$tmp/runs" ]]; then wc -l <"$tmp/runs" | tr -d ' '; else echo 0; fi; }

push "refs/heads/x $sha refs/heads/x $zero"$'\n' || fail "a push of a new branch failed with a passing suite"
[[ "$(runs)" == 1 ]] || fail "a push of a new branch ran the suite $(runs) times, not once"

push "refs/heads/x $sha refs/heads/x $sha"$'\n'"(delete) $zero refs/heads/y $sha"$'\n' ||
  fail "a push of a branch and a deletion failed with a passing suite"
[[ "$(runs)" == 1 ]] || fail "a push that sends a commit beside a deletion ran the suite $(runs) times"

push "(delete) $zero refs/heads/y $sha"$'\n' || fail "a deletion-only push failed"
[[ "$(runs)" == 0 ]] || fail "a push that only deletes a branch ran the suite"

push "" || fail "a push with nothing to send failed"
[[ "$(runs)" == 0 ]] || fail "a push with nothing to send ran the suite"

status=0
SUITE_EXIT=1 push "refs/heads/x $sha refs/heads/x $zero"$'\n' || status=$?
[[ "$status" -ne 0 ]] || fail "a failing suite did not stop the push"

# A push of a commit that is not HEAD would test the wrong tree, so it is refused.
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m second
second="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" branch other "$sha"
status=0
push "refs/heads/other $sha refs/heads/other $zero"$'\n' || status=$?
[[ "$status" -ne 0 ]] || fail "a push of a commit that is not HEAD was let through"
[[ "$(runs)" == 0 ]] || fail "a push of a commit that is not HEAD ran the suite"
grep -q 'not this checkout' "$tmp/err" || fail "a refused push did not say why: $(cat "$tmp/err")"
status=0
push "refs/heads/x $second refs/heads/x $zero"$'\n'"refs/heads/other $sha refs/heads/other $zero"$'\n' || status=$?
[[ "$status" -ne 0 ]] || fail "a push of HEAD beside another commit was let through"
# Only branches are judged. A tag on an older commit, which push.followTags
# adds to an ordinary branch push, is neither refused nor tested.
git -C "$repo" -c user.name=t -c user.email=t@example.invalid tag -a -m v v1 "$sha"
tag="$(git -C "$repo" rev-parse v1)"
push "refs/tags/v1 $tag refs/tags/v1 $zero"$'\n' || fail "a tag-only push failed: $(cat "$tmp/err")"
[[ "$(runs)" == 0 ]] || fail "a tag-only push ran the suite"
push "refs/heads/x $second refs/heads/x $zero"$'\n'"refs/tags/v1 $tag refs/tags/v1 $zero"$'\n' ||
  fail "a branch push with an older tag beside it failed: $(cat "$tmp/err")"
[[ "$(runs)" == 1 ]] || fail "a branch push with an older tag beside it ran the suite $(runs) times"
sha="$second"

echo changed >>"$repo/tests/run.sh"
push "refs/heads/x $sha refs/heads/x $zero"$'\n' || fail "a push from a changed tree failed with a passing suite"
grep -q 'uncommitted changes' "$tmp/err" || fail "a push from a changed tree gave no warning: $(cat "$tmp/err")"
git -C "$repo" checkout -q -- tests/run.sh
push "refs/heads/x $sha refs/heads/x $zero"$'\n' || fail "a push from a clean tree failed"
[[ ! -s "$tmp/err" ]] || fail "a push from a clean tree printed: $(cat "$tmp/err")"

# A push over SSH with no keepalive is warned about before the suite runs:
# GitHub can close the idle connection during it, and the push then fails
# after the suite passed (#517). The suite still runs.
new="refs/heads/x $sha refs/heads/x $zero"$'\n'
GIT_SSH_COMMAND="$tmp/ssh-idle" push "$new" || fail "a push over SSH with no keepalive failed"
grep -q 'keepalive' "$tmp/err" || fail "a push over SSH with no keepalive gave no warning: $(cat "$tmp/err")"
[[ "$(runs)" == 1 ]] || fail "a push over SSH with no keepalive ran the suite $(runs) times"
[[ "$(cat "$tmp/ssh-host")" == example.invalid ]] || fail "the scp-style URL's host was read as '$(cat "$tmp/ssh-host")'"
url=ssh://git@example.invalid:2222/r.git
GIT_SSH_COMMAND="$tmp/ssh-idle" push "$new" || fail "a push to an ssh:// URL failed"
grep -q 'keepalive' "$tmp/err" || fail "a push to an ssh:// URL with no keepalive gave no warning"
[[ "$(cat "$tmp/ssh-host")" == example.invalid ]] || fail "the ssh:// URL's host was read as '$(cat "$tmp/ssh-host")'"
for url in https://example.invalid/r.git /srv/r.git file:///srv/r.git ../r.git ./a:b.git /srv/a:b.git \
  '/srv/x@[a]:b.git'; do
  GIT_SSH_COMMAND="$tmp/ssh-idle" push "$new" || fail "a push to $url failed"
  [[ ! -s "$tmp/err" ]] || fail "a push to $url, which is not SSH, printed: $(cat "$tmp/err")"
done
url=git@example.invalid:r.git
GIT_SSH_COMMAND="$tmp/ssh-broken" push "$new" || fail "a push whose ssh cannot report its settings failed"
[[ ! -s "$tmp/err" ]] || fail "a push whose ssh cannot report its settings printed: $(cat "$tmp/err")"
for url in git+ssh://git@example.invalid/r.git ssh+git://example.invalid/r.git 'ssh://[example.invalid]:22/r.git' \
  'ssh://[git@example.invalid]:22/r.git' '[git@example.invalid]:r.git' 'git@[example.invalid]:r.git' \
  '[example.invalid:22]:r.git' '[git@example.invalid:22]:r.git' 'ssh://[example.invalid:22]/r.git'; do
  GIT_SSH_COMMAND="$tmp/ssh-idle" push "$new" || fail "a push to $url failed"
  grep -q 'keepalive' "$tmp/err" || fail "a push to $url with no keepalive gave no warning"
  [[ "$(cat "$tmp/ssh-host")" == example.invalid ]] || fail "the host of $url was read as '$(cat "$tmp/ssh-host")'"
done
# An IPv6 address keeps its colons: only digits alone after a colon are a port.
for url in 'ssh://[::1]/r.git' '[::1]:r.git' 'ssh://git@[::1]:22/r.git'; do
  GIT_SSH_COMMAND="$tmp/ssh-idle" push "$new" || fail "a push to $url failed"
  grep -q 'keepalive' "$tmp/err" || fail "a push to $url with no keepalive gave no warning"
  [[ "$(cat "$tmp/ssh-host")" == ::1 ]] || fail "the host of $url was read as '$(cat "$tmp/ssh-host")'"
done
url=git@example.invalid:r.git
# With no SSH command set, git runs ssh from PATH, and so does the check.
mkdir -p "$tmp/bin"
cp "$tmp/ssh-idle" "$tmp/bin/ssh"
(unset GIT_SSH_COMMAND && PATH="$tmp/bin:$PATH" push "$new") || fail "a push with the default ssh failed"
grep -q 'bootstrap' "$tmp/err" || fail "a push with the default ssh and no keepalive did not point at bootstrap: $(cat "$tmp/err")"
grep -q "set core.sshCommand to 'ssh -o ServerAliveInterval=30'" "$tmp/err" ||
  fail "a push with the default ssh did not say what to set: $(cat "$tmp/err")"
# GIT_SSH names a program that may not take -G, so it is not asked.
(unset GIT_SSH_COMMAND && GIT_SSH="$tmp/ssh-idle" PATH="$tmp/bin:$PATH" push "$new") || fail "a push with GIT_SSH failed"
[[ ! -s "$tmp/err" ]] || fail "a push with GIT_SSH printed: $(cat "$tmp/err")"
# The user's own SSH command with no keepalive: the advice is to add one to it,
# since bootstrap leaves a command the user set alone.
GIT_SSH_COMMAND="$tmp/ssh-idle" push "$new" || fail "a push with the user's own SSH command failed"
grep -q 'GIT_SSH_COMMAND.*set ServerAliveInterval=30 in it' "$tmp/err" ||
  fail "the user's own SSH command got the wrong advice: $(cat "$tmp/err")"
# The command can carry a secret, so the advice names where it is set, not what it says.
! grep -q "$tmp/ssh-idle" "$tmp/err" || fail "the advice printed the user's SSH command: $(cat "$tmp/err")"

# core.sshCommand is read when GIT_SSH_COMMAND is not set, as git reads it.
git -C "$repo" config core.sshCommand "$tmp/ssh-idle"
(unset GIT_SSH_COMMAND && push "$new") || fail "a push using core.sshCommand failed"
grep -q 'keepalive' "$tmp/err" || fail "core.sshCommand with no keepalive gave no warning"
grep -q 'core.sshCommand.*set ServerAliveInterval=30 in it' "$tmp/err" ||
  fail "core.sshCommand with no keepalive got the wrong advice: $(cat "$tmp/err")"
git -C "$repo" config core.sshCommand "$tmp/ssh-alive"
(unset GIT_SSH_COMMAND && push "$new") || fail "a push using a keepalive core.sshCommand failed"
[[ ! -s "$tmp/err" ]] || fail "core.sshCommand with a keepalive printed: $(cat "$tmp/err")"

echo "pre-push hook tests: passed"
