#!/usr/bin/env bash
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=fixtures/copy-source-tree.sh
source "$SRC/tests/fixtures/copy-source-tree.sh"
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME CODEX_HOME
scratch="$(mktemp -d "${TMPDIR:-/tmp}/harness-codex-upgrade.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch/home" GIT_CONFIG_GLOBAL="$scratch/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$scratch/source"
: >"$GIT_CONFIG_GLOBAL"
copy_source_tree "$SRC" "$scratch/source" bin rules standards claude
git init -q "$scratch/source"
builder="$scratch/source/bin/build-adapters.sh"
fail() {
  echo "codex upgrade test failed: $*" >&2
  exit 1
}
"$builder" >/dev/null
primary="$HOME/.codex"

if [[ "${1:-all}" != copies ]]; then
  # These three destinations did not belong to the pre-startup Codex install.
  # A registration on Stop must keep executing the owner's original program.
  for name in environment-notice.sh llmctx-context-policy.sh llmctx-context-session.sh; do
    cp "$primary/hooks/$name" "$scratch/managed"
    printf '#!/bin/sh\nprintf owner-program\n' >"$primary/hooks/$name"
    chmod +x "$primary/hooks/$name"
    cp "$primary/hooks/$name" "$scratch/owner"
    jq --arg c "$primary/hooks/$name" '.hooks.Stop=[{hooks:[{type:"command",command:$c}]}]' "$primary/hooks.json" >"$scratch/hooks"
    cp "$scratch/hooks" "$primary/hooks.json"
    cp "$HOME/.claude/CLAUDE.md" "$scratch/claude"
    printf '\nowner-sentinel\n' >>"$HOME/.claude/CLAUDE.md"
    cp "$HOME/.claude/CLAUDE.md" "$scratch/claude-before"
    "$builder" >"$scratch/out" 2>&1 && fail "overwrote unowned $name"
    cmp -s "$scratch/owner" "$primary/hooks/$name" || fail "owner bytes changed: $name"
    cmp -s "$scratch/hooks" "$primary/hooks.json" || fail 'owner registration changed'
    cmp -s "$scratch/claude-before" "$HOME/.claude/CLAUDE.md" || fail 'wrote another account before collision refusal'
    [[ "$("$primary/hooks/$name")" == owner-program ]] || fail 'owner behavior changed'
    "$builder" --check >"$scratch/out" 2>&1 && fail 'collision passed check'
    cp "$scratch/managed" "$primary/hooks/$name"
    cp "$scratch/claude" "$HOME/.claude/CLAUDE.md"
  done
fi

if [[ "${1:-all}" != collisions ]]; then
  for generation in original parent head; do
    "$builder" >/dev/null
    copy="$scratch/codex $generation"
    cp -R "$primary" "$copy"
    if [[ "$generation" != head ]]; then
      # Snapshot the pre-startup layout. Its four files hold the unmarked bytes
      # build-adapters.sh records a hash for, kept as fixtures: today's sources
      # without the ownership line stop matching those hashes once one changes.
      for name in codex-gate irreversible-gate llmctx-policy llmctx-target; do
        cat "$SRC/tests/fixtures/codex-hooks-unmarked/$name" >"$copy/hooks/$name.sh"
      done
      if [[ "$generation" == original ]]; then
        patch -s -p1 -d "$copy/hooks" <"$SRC/tests/fixtures/codex-pre-startup-c60be1c.patch"
      fi
      rm "$copy/hooks/environment-notice.sh" "$copy/hooks/llmctx-context-policy.sh" "$copy/hooks/llmctx-context-session.sh"
      jq 'del(.hooks.SessionStart)' "$copy/hooks.json" >"$scratch/legacy-json"
      cp "$scratch/legacy-json" "$copy/hooks.json"
    fi
    # Preserve peers, group metadata and handler indices during repointing.
    jq '.hooks.PreToolUse[0].hooks |= ([{type:"command",command:"/opt/team/before.sh"}] + . + [{type:"command",command:"/opt/team/after.sh"}])' "$copy/hooks.json" >"$scratch/mixed"
    cp "$scratch/mixed" "$copy/hooks.json"
    git config --global --add llmctx.codexAccount "copy=$copy"
    mv "$primary" "$scratch/source-away-$generation"
    "$builder" >/dev/null
    mv "$primary" "$scratch/recreated-$generation"
    mv "$scratch/source-away-$generation" "$primary"
    jq -e --arg c "$copy/hooks/codex-gate.sh" --arg old "$primary/hooks/codex-gate.sh" '
      [.hooks.PreToolUse[].hooks[].command] as $commands
      | ($commands | index($old) == null) and ($commands | length == 3)
      and .hooks.PreToolUse[0].hooks[1].command == ($c | @sh)
      and .hooks.PreToolUse[0].hooks[0].command == "/opt/team/before.sh"
      and .hooks.PreToolUse[0].hooks[2].command == "/opt/team/after.sh"' "$copy/hooks.json" >/dev/null || fail "$generation copied gate retained old wiring or moved peers"
    jq -e --arg p "$primary/" '[.hooks | (.PreToolUse[]?, .SessionStart[]?) | .hooks[]?.command | contains($p)] | any | not' "$copy/hooks.json" >/dev/null || fail "$generation retained original startup wiring"
    cp "$copy/hooks.json" "$scratch/repointed"
    "$builder" >/dev/null
    cmp -s "$scratch/repointed" "$copy/hooks.json" || fail "$generation reinstall changed registration identity"
    "$builder" --check >/dev/null || fail "$generation repaired installation failed check"
    for unsafe in unknown duplicate; do
      if [[ "$unsafe" == unknown ]]; then
        jq '.hooks.PreToolUse[0].hooks[1].command="/unknown/hooks/codex-gate.sh"' "$scratch/repointed" >"$scratch/unsafe"
      else
        jq --arg c "$primary/hooks/codex-gate.sh" '.hooks.PreToolUse[0].hooks += [(.hooks.PreToolUse[0].hooks[1] | .command=$c)]' "$scratch/repointed" >"$scratch/unsafe"
      fi
      cp "$scratch/unsafe" "$copy/hooks.json"
      "$builder" --check >"$scratch/out" 2>&1 && fail "$unsafe copied registration passed check"
      "$builder" >"$scratch/out" 2>&1 && fail "$unsafe copied registration was silently accepted"
      cmp -s "$scratch/unsafe" "$copy/hooks.json" || fail "$unsafe registration changed"
    done
    cp "$scratch/repointed" "$copy/hooks.json"
    # A configured source may be unavailable. Its identity and the copied
    # managed file still establish ownership; no source-home reads are needed.
    mv "$primary" "$scratch/unavailable"
    HOME="$HOME" "$builder" --check >/dev/null 2>&1 && fail 'missing default home passed check'
    jq -e --arg p "$primary/" '[.hooks | (.PreToolUse[]?, .SessionStart[]?) | .hooks[]?.command | contains($p)] | any | not' "$copy/hooks.json" >/dev/null || fail 'copied registration still depends on original home'
    "$copy/hooks/environment-notice.sh" <<<'{"cwd":"/"}' >/dev/null
    mv "$scratch/unavailable" "$primary"
    git config --global --unset-all llmctx.codexAccount
  done
fi
echo 'codex upgrade tests passed'
