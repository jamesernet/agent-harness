#!/usr/bin/env bash
set -euo pipefail

# A standalone test must not rebuild accounts named by its caller (#222).
# The caller and both registered accounts here are disposable fixtures.
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/harness-adapters-isolation.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
caller="$tmp/caller"
accounts="$caller/accounts"
mkdir -p "$caller/home" "$caller/xdg/git" "$accounts/claude/hooks" "$accounts/codex"
printf '%s\n' 'caller-owned Claude adapter' >"$accounts/claude/CLAUDE.md"
printf '%s\n' '{"theme":"caller-owned"}' >"$accounts/claude/settings.json"
printf '%s\n' '# caller-owned hook' >"$accounts/claude/hooks/local.sh"
printf '%s\n' 'caller-owned Codex adapter' >"$accounts/codex/AGENTS.md"
git config --file "$caller/registry.conf" --add llmctx.claudeAccount "external=$accounts/claude"
git config --file "$caller/registry.conf" --add llmctx.codexAccount "external=$accounts/codex"
git config --file "$caller/xdg/git/config" include.path "$caller/registry.conf"
cp -R "$caller" "$tmp/before"

for registry in xdg explicit; do
  (
    # Nothing in this regression reads the real caller's registry. The child
    # test deliberately receives the synthetic one through its usual inputs.
    while IFS= read -r variable; do unset "$variable"; done < <(git rev-parse --local-env-vars)
    unset GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM
    export GIT_CONFIG_NOSYSTEM=1 HOME="$caller/home"
    export XDG_CONFIG_HOME="$caller/xdg" XDG_CACHE_HOME="$caller/cache"
    export XDG_DATA_HOME="$caller/data" XDG_STATE_HOME="$caller/state"
    if [[ "$registry" == explicit ]]; then export GIT_CONFIG_GLOBAL="$caller/registry.conf"; fi
    bash "$SRC/tests/build-adapters-test.sh" >"$tmp/standalone.log" 2>&1
  ) || {
    cat "$tmp/standalone.log" >&2
    echo "adapter isolation test failed: the standalone test did not pass ($registry)" >&2
    exit 1
  }
  if ! diff -r "$tmp/before" "$caller" >"$tmp/changes"; then
    echo "adapter isolation test failed: the standalone test changed its caller configuration or accounts ($registry)" >&2
    exit 1
  fi
done
echo 'standalone adapter test account isolation: passed'
