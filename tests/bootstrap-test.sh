#!/usr/bin/env bash
set -euo pipefail

# bin/bootstrap.sh against a copy of this repository, for the one path that
# destroyed data while printing success: install-git-hooks.sh preserves a
# foreign pre-commit as pre-commit.local, and bootstrap then copied its own
# local-checks hook over the same path, unconditionally (#57). Both steps
# printed reassuring output.
#
# The shared source snapshot excludes generated output and Git metadata; git
# init then gives the fixture its own hooks, leaving the real repository alone.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-bootstrap-test.XXXXXX")"
tmp="$(cd "$tmp" && pwd)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/global.gitconfig"
: >"$GIT_CONFIG_GLOBAL"
# The caller's SSH command would change what bootstrap writes (#517).
unset GIT_SSH GIT_SSH_COMMAND

fail() {
  echo "bootstrap test failed: $*" >&2
  exit 1
}

fresh_copy() { # fresh_copy <name> -> path
  local copy="$tmp/$1"
  mkdir -p "$copy"
  copy_source_tree "$SRC" "$copy" || return
  git -C "$copy" init -q
  printf '%s' "$copy"
}

# 1. A clean checkout: bootstrap installs this repository's local checks.
copy="$(fresh_copy clean)"
home="$tmp/home-clean"
mkdir -p "$home"
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/clean.out" 2>&1 ||
  fail "bootstrap exited non-zero on a clean copy: $(tail -5 "$tmp/clean.out")"
hooks_dir="$copy/.git/hooks"
cmp -s "$SRC/bin/git-hooks/pre-commit" "$hooks_dir/pre-commit" ||
  fail "bootstrap did not install its own backstop with no registered repositories"
cmp -s "$SRC/bin/lib/policy.sh" "$hooks_dir/llmctx-policy.sh" ||
  fail "bootstrap did not install its own policy library with no registered repositories"
cmp -s "$SRC/bin/git-hooks/pre-commit-local.agent-harness" "$hooks_dir/pre-commit.local" ||
  fail "pre-commit.local is not this repository's local-checks hook after a clean bootstrap"
grep -q 'installed pre-commit.local' "$tmp/clean.out" || fail "clean bootstrap did not report the local hook"
cmp -s "$SRC/bin/git-hooks/pre-push-local.agent-harness" "$hooks_dir/pre-push" ||
  fail "pre-push is not this repository's push-checks hook after a clean bootstrap"
[[ -x "$hooks_dir/pre-push" ]] || fail "the installed pre-push is not executable"
grep -q 'installed pre-push' "$tmp/clean.out" || fail "clean bootstrap did not report the push hook"
# The pre-push suite outlasts GitHub's idle SSH timeout, so bootstrap keeps
# this repository's SSH connections alive when nothing else sets a command (#517).
[[ "$(git -C "$copy" config --local --get core.sshCommand)" == 'ssh -o ServerAliveInterval=30' ]] ||
  fail "a clean bootstrap did not set the SSH keepalive: '$(git -C "$copy" config --local --get core.sshCommand || true)'"
grep -q 'set core.sshCommand' "$tmp/clean.out" || fail "clean bootstrap did not report the SSH keepalive"

# 2. Run again: our own hook is refreshed, not refused — an upgrade must not
#    read a previous version of this same file as foreign.
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/again.out" 2>&1 ||
  fail "a second bootstrap exited non-zero: $(tail -5 "$tmp/again.out")"
grep -q 'installed pre-commit.local' "$tmp/again.out" || fail "a second bootstrap did not refresh the local hook"
grep -q 'installed pre-push' "$tmp/again.out" || fail "a second bootstrap did not refresh the push hook"

# 3. A checkout that already has a FOREIGN pre-commit. The installer preserves
#    it as pre-commit.local; bootstrap must then leave it there, say so, and
#    exit non-zero — not print "preserved:" and overwrite it.
copy="$(fresh_copy foreign)"
home="$tmp/home-foreign"
mkdir -p "$home" "$copy/.git/hooks"
printf '%s\n' '#!/bin/sh' '# husky' 'echo foreign hook ran' >"$copy/.git/hooks/pre-commit"
chmod +x "$copy/.git/hooks/pre-commit"
status=0
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/foreign.out" 2>&1 || status=$?
grep -q '^preserved: existing pre-commit' "$tmp/foreign.out" ||
  fail "test setup: the installer did not preserve the foreign hook: $(head -5 "$tmp/foreign.out")"
grep -q 'echo foreign hook ran' "$copy/.git/hooks/pre-commit.local" ||
  fail "the preserved foreign hook was overwritten: $(head -3 "$copy/.git/hooks/pre-commit.local")"
[[ "$status" -ne 0 ]] || fail "bootstrap exited 0 after refusing to install the local hook"
grep -q 'NOT overwriting' "$tmp/foreign.out" || fail "bootstrap did not say it left the foreign hook alone"
grep -q 'was NOT installed' "$tmp/foreign.out" || fail "the summary did not name what did not happen"
# The rest of bootstrap still ran: the branch backstop is in place and chains
# to the preserved hook, so the foreign checks keep running.
grep -q 'llmctx-hook' "$copy/.git/hooks/pre-commit" || fail "the branch backstop was not installed alongside the refusal"
[[ -d "$home/.claude/skills" ]] || fail "skills were not installed after the refusal"

# 4. A foreign hook that MENTIONS our phrases is still foreign. The first
#    version of the probe grepped the whole file and overwrote this one.
copy="$(fresh_copy mentions)"
home="$tmp/home-mentions"
mkdir -p "$home" "$copy/.git/hooks"
printf '%s\n' '#!/bin/sh' '# a husky hook, NOT agent-harness ITSELF; nothing to do with llmctx-local-checks' \
  'echo mentioning hook ran' >"$copy/.git/hooks/pre-commit"
chmod +x "$copy/.git/hooks/pre-commit"
status=0
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/mentions.out" 2>&1 || status=$?
grep -q 'echo mentioning hook ran' "$copy/.git/hooks/pre-commit.local" ||
  fail "a foreign hook that mentions our marker text was overwritten: $(head -3 "$copy/.git/hooks/pre-commit.local")"
[[ "$status" -ne 0 ]] || fail "bootstrap exited 0 after a foreign hook that mentions our marker text"

# 5. A skill directory with the wrong owner. skills-install.sh reports the
#    conflict and exits non-zero; bootstrap must still install the branch
#    backstop, the local checks, the agents and the adapters, name the
#    conflict in its summary, and exit non-zero (#104). It used to stop at
#    the skills step, on the day the git hook genuinely needed refreshing.
copy="$(fresh_copy conflict)"
home="$tmp/home-conflict"
mkdir -p "$home/.claude/skills/diagnose-bugs"
printf '%s\n' '# somebody else wrote this' >"$home/.claude/skills/diagnose-bugs/SKILL.md"
status=0
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/conflict.out" 2>&1 || status=$?
grep -q '^conflict: .*diagnose-bugs is not managed' "$tmp/conflict.out" ||
  fail "test setup: the skills installer did not report the unmanaged directory: $(grep -i conflict "$tmp/conflict.out" | head -2)"
[[ "$status" -ne 0 ]] || fail "bootstrap exited 0 with a skill conflict"
grep -q 'llmctx-hook' "$copy/.git/hooks/pre-commit" ||
  fail "a skill conflict stopped bootstrap before the branch backstop"
cmp -s "$SRC/bin/git-hooks/pre-commit-local.agent-harness" "$copy/.git/hooks/pre-commit.local" ||
  fail "a skill conflict stopped bootstrap before this repository's local checks"
[[ -f "$home/.claude/CLAUDE.md" ]] || fail "a skill conflict stopped bootstrap before the adapters"
grep -q 'skills-install.sh exited' "$tmp/conflict.out" || fail "the summary did not name the skills step"
grep -q 'step(s) failed' "$tmp/conflict.out" || fail "the summary did not say what did not happen"
grep -q '^# somebody else wrote this' "$home/.claude/skills/diagnose-bugs/SKILL.md" ||
  fail "the unmanaged skill directory was overwritten"

# 6. A checkout that already has a FOREIGN pre-push. Nothing else in the
#    harness writes that slot, so bootstrap keeps the hook, says so, and exits
#    non-zero, and still installs everything else (#500).
copy="$(fresh_copy foreign-push)"
home="$tmp/home-foreign-push"
mkdir -p "$home" "$copy/.git/hooks"
printf '%s\n' '#!/bin/sh' '# lefthook, mentioning llmctx-push-checks' 'echo foreign push hook ran' >"$copy/.git/hooks/pre-push"
chmod +x "$copy/.git/hooks/pre-push"
status=0
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/foreign-push.out" 2>&1 || status=$?
grep -q 'echo foreign push hook ran' "$copy/.git/hooks/pre-push" ||
  fail "a foreign pre-push was overwritten: $(head -3 "$copy/.git/hooks/pre-push")"
[[ "$status" -ne 0 ]] || fail "bootstrap exited 0 after refusing to install the push hook"
grep -q "NOT overwriting $copy/.git/hooks/pre-push" "$tmp/foreign-push.out" ||
  fail "bootstrap did not say it left the foreign push hook alone"
grep -q "pre-push was NOT installed" "$tmp/foreign-push.out" || fail "the summary did not name the push hook"
cmp -s "$SRC/bin/git-hooks/pre-commit-local.agent-harness" "$copy/.git/hooks/pre-commit.local" ||
  fail "a foreign pre-push stopped bootstrap before this repository's local checks"

# 7. An SSH command the user already set, in git config or as GIT_SSH, is
#    theirs: bootstrap writes none of its own and says why (#517). git lets
#    core.sshCommand override GIT_SSH, so writing ours would also break that.
copy="$(fresh_copy own-ssh)"
home="$tmp/home-own-ssh"
mkdir -p "$home"
git config --file "$GIT_CONFIG_GLOBAL" core.sshCommand 'ssh -i ~/.ssh/other'
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/own-ssh.out" 2>&1 ||
  fail "bootstrap exited non-zero with the user's own SSH command: $(tail -5 "$tmp/own-ssh.out")"
git config --file "$GIT_CONFIG_GLOBAL" --unset core.sshCommand
[[ -z "$(git -C "$copy" config --local --get core.sshCommand || true)" ]] ||
  fail "bootstrap wrote core.sshCommand over the user's own global one"
grep -q 'left core.sshCommand alone' "$tmp/own-ssh.out" || fail "bootstrap did not say it left the user's SSH command alone"
copy="$(fresh_copy git-ssh)"
GIT_SSH=/usr/bin/ssh HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/git-ssh.out" 2>&1 ||
  fail "bootstrap exited non-zero with GIT_SSH set: $(tail -5 "$tmp/git-ssh.out")"
[[ -z "$(git -C "$copy" config --local --get core.sshCommand || true)" ]] ||
  fail "bootstrap wrote core.sshCommand, which would override the user's GIT_SSH"
grep -q 'left core.sshCommand alone' "$tmp/git-ssh.out" || fail "bootstrap did not say it left GIT_SSH alone"

# 8. An onbranch: include can set an SSH command for only some branches, so
#    one may be in force where bootstrap does not see it. Bootstrap writes
#    none while any onbranch: include is configured.
copy="$(fresh_copy include-if)"
printf '[core]\n\tsshCommand = ssh -i ~/.ssh/feature\n' >"$tmp/feature.gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" 'includeIf.onbranch:feature/**.path' "$tmp/feature.gitconfig"
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/include-if.out" 2>&1 ||
  fail "bootstrap exited non-zero with a conditional include: $(tail -5 "$tmp/include-if.out")"
git config --file "$GIT_CONFIG_GLOBAL" --remove-section 'includeIf.onbranch:feature/**'
[[ -z "$(git -C "$copy" config --local --get core.sshCommand || true)" ]] ||
  fail "bootstrap wrote core.sshCommand beside a conditional include that may set one"
grep -q 'left core.sshCommand alone' "$tmp/include-if.out" || fail "bootstrap did not say it left a conditional include alone"
# Only an onbranch: include changes from push to push in one checkout. Git
# applies gitdir: and hasconfig: includes when bootstrap reads the config, so
# one that sets no SSH command does not stop the keepalive.
copy="$(fresh_copy include-gitdir)"
printf '[user]\n\temail = someone@example.invalid\n' >"$tmp/gitdir.gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" "includeIf.gitdir:$tmp/.path" "$tmp/gitdir.gitconfig"
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/include-gitdir.out" 2>&1 ||
  fail "bootstrap exited non-zero with a gitdir: include: $(tail -5 "$tmp/include-gitdir.out")"
git config --file "$GIT_CONFIG_GLOBAL" --remove-section "includeIf.gitdir:$tmp/"
[[ "$(git -C "$copy" config --local --get core.sshCommand || true)" == 'ssh -o ServerAliveInterval=30' ]] ||
  fail "a gitdir: include that sets no SSH command stopped the keepalive: $(cat "$tmp/include-gitdir.out")"

# 9. The keepalive written earlier shadows an SSH command the user set since,
#    so a re-run says so rather than "already keeps SSH pushes alive" alone.
copy="$(fresh_copy shadow)"
HOME="$home" "$copy/bin/bootstrap.sh" >/dev/null 2>&1 || fail "bootstrap failed before the shadow case"
git config --file "$GIT_CONFIG_GLOBAL" core.sshCommand 'ssh -i ~/.ssh/later'
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/shadow.out" 2>&1 ||
  fail "a re-run exited non-zero with a later global SSH command: $(tail -5 "$tmp/shadow.out")"
git config --file "$GIT_CONFIG_GLOBAL" --unset core.sshCommand
grep -q 'shadows' "$tmp/shadow.out" || fail "a re-run did not say the keepalive shadows the user's later SSH command"
# The command can carry a secret, so the note names where it is set, not what it says.
! grep -q 'ssh -i ~/.ssh/later' "$tmp/shadow.out" || fail "the shadow note printed the user's SSH command"
# git lets core.sshCommand override GIT_SSH too, so a GIT_SSH set since is noted.
GIT_SSH=/usr/bin/ssh HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/shadow-git-ssh.out" 2>&1 ||
  fail "a re-run exited non-zero with GIT_SSH set: $(tail -5 "$tmp/shadow-git-ssh.out")"
grep -q 'shadows.*GIT_SSH' "$tmp/shadow-git-ssh.out" || fail "a re-run did not say the keepalive shadows GIT_SSH: $(cat "$tmp/shadow-git-ssh.out")"

# 10. A config write that fails is reported, and the steps after it still run.
copy="$(fresh_copy locked)"
home="$tmp/home-locked"
mkdir -p "$home"
: >"$copy/.git/config.lock"
status=0
HOME="$home" "$copy/bin/bootstrap.sh" >"$tmp/locked.out" 2>&1 || status=$?
rm -f "$copy/.git/config.lock"
grep -q 'could not set core.sshCommand' "$tmp/locked.out" || fail "a failed keepalive write was not reported: $(tail -5 "$tmp/locked.out")"
[[ -f "$home/.claude/CLAUDE.md" ]] || fail "a failed keepalive write stopped bootstrap before the adapters"

echo "bootstrap tests: passed"
