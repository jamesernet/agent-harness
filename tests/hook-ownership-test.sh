#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/llmctx-hook-ownership.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
export GIT_TEMPLATE_DIR="$tmp/templates"
mkdir -p "$HOME" "$GIT_TEMPLATE_DIR"

fail() {
  echo "hook ownership test failed: $*" >&2
  exit 1
}
new_repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  printf '%s\n' '# Project instructions' >"$1/AGENTS.md"
  printf '%s\n' '{"schemaVersion":1,"profile":"personal","claudeImport":false,"briefs":"tracker"}' >"$1/.llmctx.json"
}
ownership() {
  jq --arg owner "$2" '.hooks = $owner' "$1/.llmctx.json" >"$tmp/policy.json"
  mv "$tmp/policy.json" "$1/.llmctx.json"
}

plain="$tmp/unmanaged"
new_repo "$plain"
if "$SRC/bin/agent-harness" repo diff "$plain" --json >"$tmp/default.json"; then
  fail "an undeclared missing backstop became compliant"
fi
jq -e 'any(.findings[]; .id == "git-hook" and .status == "MISSING")' "$tmp/default.json" >/dev/null ||
  fail "the default hook requirement changed"

ownership "$plain" unmanaged
"$SRC/bin/agent-harness" repo diff "$plain" --json >"$tmp/declined.json" ||
  fail "an explicitly unmanaged repository still requires a managed installation"
jq -e '.compliant and ([.findings[] | select(.id == "git-hook" or .id == "git-policy-library")] | length == 2 and all(.[]; .status == "OVERRIDE" and .source == "repo-policy"))' \
  "$tmp/declined.json" >/dev/null || fail "declined ownership was not explicit in the report"
jq -e '[.findings[] | select(.id == "policy-enforcement")] | length == 1 and .[0].status == "OVERRIDE" and (.[0].actual | contains("not checked"))' \
  "$tmp/declined.json" >/dev/null || fail "a declined repository with no branch check did not say enforcement was not checked"

# Explicit and registry-wide installs must leave all existing project hooks alone.
mkdir -p "$plain/.git/hooks"
printf '%s\n' '#!/bin/sh' 'echo foreign hook' >"$plain/.git/hooks/pre-commit"
printf '%s\n' '#!/bin/sh' 'echo local hook' >"$plain/.git/hooks/pre-commit.local"
cp "$plain/.git/hooks/pre-commit" "$tmp/foreign.before"
cp "$plain/.git/hooks/pre-commit.local" "$tmp/local.before"
out="$("$SRC/bin/install-git-hooks.sh" "$plain")"
[[ "$out" == *"skip:"*"hooks=unmanaged"* ]] || fail "explicit install ignored unmanaged ownership: $out"
cmp "$tmp/foreign.before" "$plain/.git/hooks/pre-commit" || fail "foreign hook changed"
cmp "$tmp/local.before" "$plain/.git/hooks/pre-commit.local" || fail "local hook changed"
[[ ! -e "$plain/.git/hooks/llmctx-policy.sh" ]] || fail "a declined policy library was installed"

managed="$tmp/managed"
new_repo "$managed"
ownership "$managed" managed
git config --global --add llmctx.repo "$plain"
git config --global --add llmctx.repo "$managed"
out="$("$SRC/bin/install-git-hooks.sh")"
[[ "$out" == *"skip: $plain (hooks=unmanaged"* ]] || fail "registry refresh adopted a declined repository: $out"
grep -q llmctx-hook "$managed/.git/hooks/pre-commit" || fail "registry refresh stopped installing opted-in hooks"
cmp "$tmp/foreign.before" "$plain/.git/hooks/pre-commit" || fail "registry refresh changed a foreign hook"
cmp "$tmp/local.before" "$plain/.git/hooks/pre-commit.local" || fail "registry refresh changed a local hook"

# An opt-out never hides an already-installed stale managed guard.
printf '%s\n' '# stale hook' >>"$managed/.git/hooks/pre-commit"
printf '%s\n' '# stale policy' >>"$managed/.git/hooks/llmctx-policy.sh"
ownership "$managed" unmanaged
if "$SRC/bin/agent-harness" repo diff "$managed" --json >"$tmp/stale.json"; then
  fail "unmanaged ownership hid an installed stale backstop"
fi
jq -e 'any(.findings[]; .id == "hooks-owner" and .status == "CONFLICT") and
  any(.findings[]; .id == "git-hook" and .status == "STALE") and
  any(.findings[]; .id == "git-policy-library" and .status == "STALE")' \
  "$tmp/stale.json" >/dev/null || fail "the ownership conflict lost the actual stale findings"
cp "$managed/.git/hooks/pre-commit" "$tmp/stale.before"
"$SRC/bin/install-git-hooks.sh" "$managed" >/dev/null
cmp "$tmp/stale.before" "$managed/.git/hooks/pre-commit" || fail "installer silently resolved an ownership conflict"

# Declining management makes no promise about a foreign framework's enforcement.
mkdir -p "$plain/.githooks"
printf '%s\n' '#!/bin/sh' 'echo project checks' >"$plain/.githooks/pre-commit"
git -C "$plain" config core.hooksPath .githooks
"$SRC/bin/agent-harness" repo diff "$plain" --json >"$tmp/framework.json" || fail "declined framework was forced to adopt the backstop"
jq -e '[.findings[] | select(.id == "policy-enforcement")] | length == 1 and .[0].status == "OVERRIDE" and (.[0].actual | contains("not checked"))' \
  "$tmp/framework.json" >/dev/null || fail "unmanaged framework received an enforcement certification"
cp "$SRC/bin/git-hooks/pre-commit" "$plain/.githooks/pre-commit"
if "$SRC/bin/agent-harness" repo diff "$plain" --json >"$tmp/framework-conflict.json"; then
  fail "an active managed framework was hidden by the declaration"
fi
jq -e 'any(.findings[]; .id == "hooks-owner" and .status == "CONFLICT")' "$tmp/framework-conflict.json" >/dev/null ||
  fail "active framework ownership disagreement was not reported"
if [[ "$(id -u)" -ne 0 ]]; then
  chmod 000 "$plain/.githooks"
  "$SRC/bin/agent-harness" repo diff "$plain" --json >"$tmp/unreadable.json" 2>/dev/null || true
  chmod 755 "$plain/.githooks"
  jq -e '.compliant == false and any(.findings[]; .id == "hooks-owner" and .status == "CONFLICT" and (.actual | contains("cannot be inspected")))' \
    "$tmp/unreadable.json" >/dev/null || fail "unreadable hooks were hidden by unmanaged ownership"
fi

# A managed backstop chained behind a foreign hook is still a managed backstop.
chained="$tmp/chained"
new_repo "$chained"
ownership "$chained" unmanaged
mkdir -p "$chained/.git/hooks"
# shellcheck disable=SC2016  # the hook body is literal; $0 expands when git runs it
printf '%s\n' '#!/bin/sh' 'exec "$(dirname "$0")/pre-commit.local" "$@"' >"$chained/.git/hooks/pre-commit"
for slot in pre-commit.local pre-commit.legacy; do
  rm -f "$chained/.git/hooks/pre-commit.local" "$chained/.git/hooks/pre-commit.legacy"
  cp "$SRC/bin/git-hooks/pre-commit" "$chained/.git/hooks/$slot"
  if "$SRC/bin/agent-harness" repo diff "$chained" --json >"$tmp/chained.json"; then
    fail "unmanaged ownership hid a managed backstop chained from $slot"
  fi
  jq -e --arg slot "$slot" 'any(.findings[]; .id == "hooks-owner" and .status == "CONFLICT" and (.actual | endswith("/" + $slot)))' \
    "$tmp/chained.json" >/dev/null || fail "the ownership conflict did not name the chained $slot"
done

# A fresh clone declaring repo-owned must not be silently adopted either.
owned="$tmp/repo-owned"
new_repo "$owned"
ownership "$owned" repo-owned
mkdir -p "$owned/subdir"
"$SRC/bin/install-git-hooks.sh" "$owned/subdir" >"$tmp/owned-install.txt"
[[ ! -e "$owned/.git/hooks/pre-commit" ]] || fail "installer adopted a repo-owned clone"

# Ownership is an audit/install choice, not a way to disable an existing guard.
git -C "$managed" config llmctx.branchPolicy deny
git -C "$managed" config user.name 'Hook test'
git -C "$managed" config user.email 'hook-test@example.invalid'
git -C "$managed" config commit.gpgsign false
git -C "$managed" add AGENTS.md
for owner in unmanaged repo-ownd; do
  ownership "$managed" "$owner"
  rc=0
  "$SRC/bin/install-git-hooks.sh" "$managed" >"$tmp/invalid-install.txt" 2>&1 || rc=$?
  expected_rc=0
  [[ "$owner" == unmanaged ]] || expected_rc=1
  [[ "$rc" -eq "$expected_rc" ]] ||
    fail "$owner ownership: installer exited $rc, expected $expected_rc: $(cat "$tmp/invalid-install.txt")"
  cmp "$tmp/stale.before" "$managed/.git/hooks/pre-commit" || fail "$owner ownership changed an installation"
  if git -C "$managed" commit -qm 'Must be refused' >"$tmp/commit.txt" 2>&1; then
    fail "$owner audit ownership disabled the installed branch guard"
  fi
  grep -q 'blocked: on protected branch' "$tmp/commit.txt" || fail "commit failed without exercising the branch guard: $(cat "$tmp/commit.txt")"
done
printf '{' >"$managed/.llmctx.json"
rc=0
out="$("$SRC/bin/install-git-hooks.sh" "$managed" 2>&1)" || rc=$?
[[ "$out" == *"cannot read hook ownership"* ]] || fail "invalid JSON did not stop adoption: $out"
[[ "$rc" -eq 1 ]] || fail "an unreadable-ownership skip exited $rc, so bootstrap would not report it: $out"
cmp "$tmp/stale.before" "$managed/.git/hooks/pre-commit" || fail "invalid JSON changed an installation"

# Without jq, a valid managed declaration cannot be read either, and the skip is
# just as loud: main installed here, so a quiet skip would be a silent stale guard.
printf '%s\n' '{"schemaVersion":1,"profile":"personal","claudeImport":false,"briefs":"tracker","hooks":"managed"}' >"$managed/.llmctx.json"
mkdir -p "$tmp/nojq"
printf '%s\n' '#!/bin/sh' 'echo "jq: command not found" >&2' 'exit 127' >"$tmp/nojq/jq"
chmod +x "$tmp/nojq/jq"
rc=0
out="$(PATH="$tmp/nojq:$PATH" "$SRC/bin/install-git-hooks.sh" "$managed" 2>&1)" || rc=$?
[[ "$out" == *"cannot read hook ownership"* && "$rc" -eq 1 ]] || fail "a machine without jq skipped quietly (exit $rc): $out"
cmp "$tmp/stale.before" "$managed/.git/hooks/pre-commit" || fail "a run without jq changed an installation"

echo "hook ownership decline, conflict, and installer preservation: passed"
